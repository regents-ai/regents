.DEFAULT_GOAL := help
.PHONY: help check check-platform platform-compile platform-precommit platform-precommit-fast platform-web platform-web-fast check-guards check-formal check-affected check-golden check-required-fixes check-alignment check-cli check-siwa-latest check-contracts check-concurrency check-links release deploy

help:
	@echo "make check runs every component gate side by side, each writing its output to"
	@echo "platform/_build/check/<gate>.log, then prints one line per gate and the log of"
	@echo "any that failed. A gate slower than its budget (CHECK_BUDGETS) gets a SLOW line;"
	@echo "that warns and never fails. Run check-platform, check-required-fixes, check-cli,"
	@echo "check-siwa-latest, check-contracts or check-concurrency for one component. make release checks,"
	@echo "then builds and smoke-checks the committed tree. make deploy does the same and"
	@echo "then puts the committed HEAD on regents.sh."
# Compile once up front so platform-precommit and platform-web never contend on
# Mix's dev build lock, then fan out every read-only check gate in parallel.
CHECK_GATES := check-guards check-formal platform-precommit-fast platform-web-fast check-required-fixes check-cli check-siwa-latest check-contracts
CHECK_LOGS := platform/_build/check
# Each gate's budget in seconds, about 40% over its time in make check on a 16-core
# Mac (Nov 2026), and 5 s for a gate that takes a second or two. A gate over its
# budget gets a SLOW line under its own; it never fails the check.
CHECK_BUDGETS := check-guards:5 check-formal:10 platform-precommit-fast:30 platform-web-fast:15 check-required-fixes:5 check-cli:5 \
  check-siwa-latest:5 check-contracts:30
check:
	@mkdir -p $(CHECK_LOGS)
	@start=$$(date +%s); \
	  $(MAKE) --no-print-directory platform-compile > $(CHECK_LOGS)/platform-compile.log 2>&1; \
	  code=$$?; seconds=$$(( $$(date +%s) - start )); \
	  if [ "$$code" = 0 ]; then echo "platform-compile: ok in $$seconds s"; \
	  else echo "platform-compile: FAILED after $$seconds s"; cat $(CHECK_LOGS)/platform-compile.log; exit $$code; fi
	@for gate in $(CHECK_GATES); do \
	  ( start=$$(date +%s); $(MAKE) --no-print-directory $$gate > $(CHECK_LOGS)/$$gate.log 2>&1; \
	    echo "$$? $$(( $$(date +%s) - start ))" > $(CHECK_LOGS)/$$gate.result ) & \
	done; wait
	@failed=; for gate in $(CHECK_GATES); do \
	  read code seconds < $(CHECK_LOGS)/$$gate.result; \
	  if [ "$$code" = 0 ]; then echo "$$gate: ok in $$seconds s"; \
	  else echo "$$gate: FAILED after $$seconds s"; failed="$$failed $$gate"; fi; \
	  budget=$$(printf '%s\n' $(CHECK_BUDGETS) | sed -n "s/^$$gate://p"); \
	  if [ "$$seconds" -gt "$$budget" ]; then echo "SLOW: $$gate took $$seconds s (budget $$budget s)"; fi; \
	done; \
	for gate in $$failed; do echo; echo "== $$gate ($(CHECK_LOGS)/$$gate.log)"; cat $(CHECK_LOGS)/$$gate.log; done; \
	test -z "$$failed"
check-platform: platform-precommit platform-web
platform-compile:
	cd platform && mix compile --warnings-as-errors
platform-precommit:
	cd platform && mix precommit
platform-precommit-fast:
	cd platform && mix regents.precommit --no-compile
platform-web:
	cd platform && node ../scripts/check-css-tokens.mjs . && mix assets.build && npm run typecheck
platform-web-fast:
	cd platform && node ../scripts/check-css-tokens.mjs . && mix assets.build.fast && npm run typecheck
# Unbypassable ADR-0004 lint/guard checks (disable comments, skipped tests, ast-grep, sobelow ratchet, formal drift).
check-guards:
	python3 scripts/check-guards.py
	python3 scripts/check-formal-drift.py
# Machine-checked TLA+ models + broken mutant configs + trace conformance across all 8 golden paths.
check-formal:
	sh formal/check.sh
# Path-scoped verification: fast no-op when touching no golden paths; scoped or full proofs otherwise.
check-affected:
	python3 scripts/run-affected-tests.py --base origin/main
# Full golden-path verification across all 8 paths (formal specs, seeded-DB E2E, fuzz, precommit).
check-golden:
	python3 scripts/run-affected-tests.py --all
# Checks the site's local security/required-fixes.json registry against the
# twelve packages copied into shared/ (at the commit shared/SOURCE.json names)
# and the remaining pinned shared libraries (siwa, regent_chain, regent_ui,
# ash_postgres). No longer reaches out to ash-template on GitHub.
check-required-fixes:
	cd platform && elixir ../scripts/check-required-fixes.exs "local security/required-fixes.json" ../shared/SOURCE.json < ../security/required-fixes.json
# Prints the cross-product one-site alignment matrix across patchbay, techtree,
# autolaunch, and keyfleet (docs/one-site-standard.md).
check-alignment:
	elixir scripts/check-one-site-alignment.exs
# The command description check is regents-cli's own checker at the commit pinned
# here, run by uv straight from GitHub. Move the pin in a commit.
REGENTS_CLI_REV := 9d3bd2b93e8def68242b67847392b54ee63ca3ab
check-cli:
	uv run --no-project --with "regents-cli[check] @ git+https://github.com/regents-ai/regents-cli@$(REGENTS_CLI_REV)" \
	  python -c "import glob, sys; from regents_cli.check_commands import main; \
	  checks = [ \
	    ['cli/regents/commands.json', 'platform/priv/public/openapi.json', 'platform/priv/static/api-contract.openapiv3.yaml'], \
	    ['cli/autolaunch/commands.json', *sorted(glob.glob('platform/priv/autolaunch/contracts/*.openapiv3.yaml'))], \
	    ['cli/keyfleet/commands.json', 'platform/priv/keyfleet/public/openapi.json', 'platform/priv/keyfleet/public/api-contract.openapiv3.yaml'], \
	    ['cli/patchbay/commands.json', 'platform/priv/patchbay/public/openapi.json'], \
	    ['cli/techtree/commands.json', 'platform/priv/techtree/openapi.json'], \
	  ]; \
	  sys.exit(max(main(args) for args in checks))"
# Every site is on the newest SIWA: the newest regents-cli release on PyPI (the pin
# above, the agent guide and the install lines) and the newest change to the SIWA
# library in elixir-utils. Needs `gh auth login`.
check-siwa-latest:
	scripts/check-siwa-latest.sh $(REGENTS_CLI_REV)
# The Solidity compiler takes every core it can, so it runs at a lower priority:
# beside the platform gates in make check, it gives way to them.
check-contracts:
	cd contracts && nice mise exec -- bin/gate.sh
# Runs real-commit PostgreSQL concurrency proofs against a fresh throwaway local database.
check-concurrency:
	scripts/check-concurrency.sh
# Walks internal links across templates, Docs.Pages, and published priv markdown.
check-links:
	cd platform && mix regents.check_links

# The release checks and builds exactly the committed tree, so every change must
# be committed first. A failing gate stops it before anything is built.
release:
	@test -z "$$(git status --porcelain)" || { echo "Commit every change first: the release checks and builds the committed tree." >&2; exit 1; }
	$(MAKE) check
	scripts/release.sh
# Deploys the committed HEAD to regents.sh, its image labelled with that commit.
# Every deploy runs the release first: the full check, then the image's own
# database commands practised on a throwaway database (scripts/release.sh).
deploy: release
	scripts/deploy.sh
