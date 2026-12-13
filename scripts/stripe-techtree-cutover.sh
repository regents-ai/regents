#!/usr/bin/env bash
#
# Interactive Stripe cutover wizard for Techtree Skill & Environment Uplift
# (modeled 1:1 on siwa-server/scripts/stripe-live-cutover.sh, parameterized for
# staging test-mode and production live-mode).
#
# NEVER reads or writes Stripe secrets to .env; keeps keys strictly in memory
# with EXIT trap cleanup and pipes straight into `fly secrets import --stage`.

set -euo pipefail

MODE="${1:-staging}"
case "$MODE" in
  staging|test)
    STRIPE_MODE="test"
    APP_NAME="${REGENTS_FLY_APP:-regents-sh-staging}"
    SITE_ORIGIN="${TECHTREE_SITE_ORIGIN:-https://staging.regents.sh}"
    KEY_REGEX='^(rk|rkcs|sk)_test_[A-Za-z0-9_]+$'
    ;;
  live|prod|production)
    STRIPE_MODE="live"
    APP_NAME="${REGENTS_FLY_APP:-regents-sh-web}"
    SITE_ORIGIN="${TECHTREE_SITE_ORIGIN:-https://regents.sh}"
    KEY_REGEX='^(rk|sk)_live_[A-Za-z0-9_]+$'
    ;;
  *)
    echo "Usage: $0 [staging|live]" >&2
    exit 1
    ;;
esac

if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && [[ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]]; then
  BOLD=$(tput bold); DIM=$(tput dim); RESET=$(tput sgr0)
  BLUE=$(tput setaf 4); GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3)
else
  BOLD=""; DIM=""; RESET=""; BLUE=""; GREEN=""; YELLOW=""
fi

ENV_FILE="/dev/null"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WEBHOOK_URL="${SITE_ORIGIN%/}/api/v1/techtree/stripe/webhook"
STRIPE_API_VERSION="2026-10-28.endive"

TECHTREE_STRIPE_SECRET_KEY=""
TECHTREE_STRIPE_WEBHOOK_SECRET=""
TECHTREE_STRIPE_SKILLS_PRICE_ID=""
TECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID=""

cleanup_secrets() {
  unset TECHTREE_STRIPE_SECRET_KEY TECHTREE_STRIPE_WEBHOOK_SECRET
}
trap cleanup_secrets EXIT

say()  { printf '  %s\n' "$1"; }
step() { printf '  %s•%s %s\n' "$BLUE" "$RESET" "$1"; }
note() { printf '  %s%s%s\n' "$DIM" "$1" "$RESET"; }
warn() { printf '  %s⚠ %s%s\n' "$YELLOW" "$1" "$RESET"; }

ask_secret() {
  local key="$1" prompt="$2" input=""
  printf '  %s%s%s ' "$BOLD" "$prompt" "$RESET"
  read -rs input || true
  printf '\n'
  printf -v "$key" '%s' "$input"
}

confirm() {
  local reply=""
  printf '  %s? %s [y/N] ' "$YELLOW" "$1"
  read -r reply || true
  [[ "$reply" =~ ^[Yy] ]]
}

printf '\n%s%s  Techtree 3-Rail Payments · Stripe %s cutover (%s)%s\n\n' \
  "$BOLD" "$BLUE" "$STRIPE_MODE" "$APP_NAME" "$RESET"
say "Webhook URL:  $WEBHOOK_URL"
say "API Version:  $STRIPE_API_VERSION"
say "Auto-release: TECHTREE_AUTO_RELEASE_OFFERS stays default-closed (\"\") until explicitly opt-in."
note ""

# Stage 1: Restricted Stripe API Key (memory only)
step "Stage 1/4: Paste Techtree Stripe ${STRIPE_MODE}-mode API key (isolated from siwa-server)."
note "  Minimum restricted key permissions:"
note "    • Checkout Sessions: Write"
note "    • PaymentIntents:    Read"
note "    • Charges & Refunds: Write"
note "    • Disputes:          Read"
note "    • Products & Prices: Write (initial setup; Read afterwards)"
while true; do
  ask_secret TECHTREE_STRIPE_SECRET_KEY "Paste TECHTREE_STRIPE_SECRET_KEY (${STRIPE_MODE}, hidden):"
  if [[ "$TECHTREE_STRIPE_SECRET_KEY" =~ $KEY_REGEX ]]; then
    printf '  %s✓%s accepted %s key (%s...)\n' "$GREEN" "$RESET" "$STRIPE_MODE" "${TECHTREE_STRIPE_SECRET_KEY:0:8}"
    break
  else
    warn "Key prefix does not match ${STRIPE_MODE} mode (${KEY_REGEX}). Try again."
  fi
done

# Stage 2: Idempotent Price provisioning
step "Stage 2/4: Provisioning idempotent Techtree Stripe Prices via mix regents.techtree.stripe_setup"
if command -v mise >/dev/null 2>&1; then
  MIX_CMD=(mise exec -- mix)
else
  MIX_CMD=(mix)
fi

SETUP_OUTPUT=""
if SETUP_OUTPUT=$(cd "$REPO_ROOT/platform" && TECHTREE_STRIPE_SECRET_KEY="$TECHTREE_STRIPE_SECRET_KEY" "${MIX_CMD[@]}" regents.techtree.stripe_setup); then
  printf '%s\n' "$SETUP_OUTPUT" | sed 's/^/  /'
  TECHTREE_STRIPE_SKILLS_PRICE_ID=$(printf '%s\n' "$SETUP_OUTPUT" | awk -F= '/^TECHTREE_STRIPE_SKILLS_PRICE_ID=/{print $2; exit}' | tr -d '[:space:]')
  TECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID=$(printf '%s\n' "$SETUP_OUTPUT" | awk -F= '/^TECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID=/{print $2; exit}' | tr -d '[:space:]')
else
  warn "mix regents.techtree.stripe_setup failed. Check restricted key permissions and retry."
  exit 1
fi

# Stage 3: Webhook signing secret
step "Stage 3/4: Configure Stripe ${STRIPE_MODE}-mode Webhook endpoint:"
note "  Endpoint URL: $WEBHOOK_URL"
note "  API Version:  $STRIPE_API_VERSION"
note "  Events:"
note "    • checkout.session.completed"
note "    • checkout.session.async_payment_succeeded"
note "    • checkout.session.async_payment_failed"
note "    • checkout.session.expired"
note "    • charge.refunded"
note "    • charge.refund.updated"
note "    • charge.dispute.created"
note "    • charge.dispute.closed"
while true; do
  ask_secret TECHTREE_STRIPE_WEBHOOK_SECRET "Paste TECHTREE_STRIPE_WEBHOOK_SECRET (whsec_..., hidden):"
  if [[ "$TECHTREE_STRIPE_WEBHOOK_SECRET" =~ ^whsec_[A-Za-z0-9_]+$ ]]; then
    printf '  %s✓%s accepted webhook signing secret (whsec_...)\n' "$GREEN" "$RESET"
    break
  else
    warn "Expected a signing secret starting with whsec_. Try again."
  fi
done

# Stage 4: Stage Fly secrets (never printed, never written to disk)
step "Stage 4/4: Stage Fly secrets on '$APP_NAME'"
if command -v fly >/dev/null 2>&1 && confirm "Stage Techtree Stripe secrets on Fly app '$APP_NAME' now (--stage)?"; then
  printf 'TECHTREE_STRIPE_SECRET_KEY=%s\nTECHTREE_STRIPE_WEBHOOK_SECRET=%s\nTECHTREE_STRIPE_SKILLS_PRICE_ID=%s\nTECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID=%s\nTECHTREE_STRIPE_RETURN_ORIGINS=%s\n' \
    "$TECHTREE_STRIPE_SECRET_KEY" \
    "$TECHTREE_STRIPE_WEBHOOK_SECRET" \
    "$TECHTREE_STRIPE_SKILLS_PRICE_ID" \
    "$TECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID" \
    "$SITE_ORIGIN" \
    | fly secrets import -a "$APP_NAME" --stage
  printf '  %s✓%s staged Techtree Stripe secrets on %s (ENV_FILE=%s)\n' "$GREEN" "$RESET" "$APP_NAME" "$ENV_FILE"
else
  warn "Skipped Fly secret staging. Set TECHTREE_STRIPE_SECRET_KEY, TECHTREE_STRIPE_WEBHOOK_SECRET, TECHTREE_STRIPE_SKILLS_PRICE_ID, TECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID, and TECHTREE_STRIPE_RETURN_ORIGINS on $APP_NAME."
fi

note ""
say "Post-deploy smoke check:"
note "  curl -i -X POST \"$WEBHOOK_URL\" -H 'content-type: application/json' -d '{}'  # expect HTTP 400 stripe_signature_invalid"
