#!/usr/bin/env python3
"""Techtree 3-Rail Uplift Agent Client (Python 3.10+, Standard Library Only).

Supports both lanes (`--lane skills | environments`) and all payment rails:
  --rail probe           Validate inputs at $0 and print live HTTP 402 challenges
  --rail stripe-spt      Settle via MPP method="stripe" Shared Payment Token (STRIPE_SPT=spt_...)
  --rail tempo-mpp       Settle via MPP method="tempo" pull tx (TEMPO_RAW_TX=0x...)
  --rail base-x402       Settle via x402 v2 signature (X402_PAYMENT_SIGNATURE=<b64>)
  --rail stripe-checkout Create a hosted Stripe Checkout Session ($USD card / Apple Pay / Link)
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import sys
import urllib.error
import urllib.request
import uuid
from pathlib import Path
from typing import Any


def b64url_encode(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).decode("ascii").rstrip("=")


def sample_payload(lane: str) -> dict[str, Any]:
    if lane == "environments":
        return {
            "repo_url": os.environ.get("TECHTREE_REPO_URL", "https://github.com/regents-ai/techtree"),
            "target_harness": os.environ.get("TECHTREE_HARNESS", "harbor"),
            "expected_nop_reward": 0.0,
            "title": "Harbor Environment Uplift",
            "description_md": (
                "Synthesize deterministic Harbor tasks with oracle=1.0, nop=0.0, "
                "and zero-leakage soundness checks."
            ),
        }
    return {
        "skill_md": (
            "# Input Validation Skill\n\n"
            "Always validate JSON schemas, URLs, and numeric bounds before calling external tools.\n"
            "Refuse malformed payloads with an explicit field-level error message.\n"
        ),
        "synthesize_env": True,
        "preferred_model": os.environ.get("TECHTREE_PREFERRED_MODEL", "gemini-4-neon"),
        "target_effort": os.environ.get("TECHTREE_TARGET_EFFORT", "high"),
        "title": "Input Validation Skill Uplift",
    }


def http_json(
    url: str,
    *,
    method: str = "GET",
    headers: dict[str, str] | None = None,
    payload: dict[str, Any] | None = None,
) -> tuple[int, dict[str, str], Any]:
    req_headers = dict(headers or {})
    data: bytes | None = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        req_headers.setdefault("content-type", "application/json")
    req = urllib.request.Request(url, data=data, headers=req_headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            hdrs = {k.lower(): v for k, v in resp.headers.items()}
            return resp.status, hdrs, json.loads(raw.decode("utf-8")) if raw else {}
    except urllib.error.HTTPError as err:
        raw = err.read()
        hdrs = {k.lower(): v for k, v in err.headers.items()}
        parsed: Any
        try:
            parsed = json.loads(raw.decode("utf-8")) if raw else {}
        except json.JSONDecodeError:
            parsed = {"raw": raw.decode("utf-8", errors="replace")}
        return err.code, hdrs, parsed


def build_mpp_header(challenge: dict[str, Any], payload: dict[str, Any]) -> str:
    cred = {
        "challenge": {
            "id": challenge["id"],
            "method": challenge["method"],
            "intent": challenge["intent"],
            "expires": challenge["expires"],
            "request": challenge["request_base64url"],
        },
        "payload": payload,
    }
    encoded = b64url_encode(json.dumps(cred, separators=(",", ":")).encode("utf-8"))
    return f"Payment {encoded}"


def poll_and_download(status_url: str, status_token: str, out_path: str | None) -> None:
    headers = {"authorization": f"Bearer {status_token}"}
    code, _hdrs, body = http_json(status_url, headers=headers)
    print(f"Status HTTP {code}")
    print(
        json.dumps(
            {
                "state": body.get("state"),
                "progress_summary": body.get("progress_summary"),
                "payment": body.get("payment"),
                "delivery": body.get("delivery"),
            },
            indent=2,
        )
    )

    delivery = body.get("delivery") or {}
    download_url = delivery.get("package_download_url")
    if body.get("state") == "delivered" and download_url and out_path:
        req = urllib.request.Request(download_url, headers=headers)
        with urllib.request.urlopen(req, timeout=60) as resp:
            pkg_bytes = resp.read()
            expected_sha = (resp.headers.get("x-package-sha256") or "").strip().lower()
        actual_sha = hashlib.sha256(pkg_bytes).hexdigest()
        if expected_sha and expected_sha != actual_sha:
            raise RuntimeError(f"Package SHA-256 mismatch: expected {expected_sha}, got {actual_sha}")
        Path(out_path).write_bytes(pkg_bytes)
        print(f"Saved verified package ({len(pkg_bytes)} bytes, sha256={actual_sha}) -> {out_path}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Techtree 3-Rail Skill & Environment Uplift Agent Client")
    parser.add_argument("--lane", choices=["skills", "environments"], default="skills")
    parser.add_argument(
        "--rail",
        choices=["probe", "stripe-spt", "tempo-mpp", "base-x402", "stripe-checkout"],
        default="probe",
    )
    parser.add_argument(
        "--origin",
        default=os.environ.get("TECHTREE_ORIGIN", "https://regents.sh"),
        help="Base Techtree host origin (default: https://regents.sh)",
    )
    parser.add_argument("--poll-url", help="Poll an existing order status_url instead of submitting")
    parser.add_argument("--status-token", default=os.environ.get("TECHTREE_STATUS_TOKEN"))
    parser.add_argument("--out", help="Write verified delivered .tar.gz package to this path")
    args = parser.parse_args()

    if args.poll_url:
        if not args.status_token:
            print("Error: --status-token (or TECHTREE_STATUS_TOKEN) is required with --poll-url", file=sys.stderr)
            return 2
        poll_and_download(args.poll_url, args.status_token, args.out)
        return 0

    origin = args.origin.rstrip("/")
    base_url = f"{origin}/api/v1/techtree/{args.lane}/uplift"
    payload = sample_payload(args.lane)
    idempotency_key = str(uuid.uuid4())

    if args.rail == "stripe-checkout":
        code, _hdrs, body = http_json(
            f"{base_url}/stripe",
            method="POST",
            headers={"idempotency-key": idempotency_key},
            payload=payload,
        )
        print(f"HTTP {code} ({base_url}/stripe)")
        print(json.dumps(body, indent=2))
        return 0 if code in (200, 201) else 1

    target_url = (
        f"{base_url}/x402"
        if args.rail == "base-x402"
        else f"{base_url}/mpp"
        if args.rail in ("stripe-spt", "tempo-mpp")
        else base_url
    )

    code, probe_hdrs, probe_body = http_json(target_url, method="POST", payload=payload)
    print(f"Preflight HTTP {code} ({target_url})")

    if code != 402 or args.rail == "probe":
        print(
            json.dumps(
                {
                    "http_status": code,
                    "material_sha256": probe_body.get("material_sha256"),
                    "price_usdc": probe_body.get("price_usdc"),
                    "www_authenticate": probe_hdrs.get("www-authenticate"),
                    "payment_required_present": "payment-required" in probe_hdrs,
                    "mpp_challenges": probe_body.get("mpp_challenges"),
                    "rails": probe_body.get("rails"),
                    "preflight": probe_body.get("preflight"),
                },
                indent=2,
            )
        )
        return 0 if code == 402 else 1

    challenges: list[dict[str, Any]] = probe_body.get("mpp_challenges") or []
    headers: dict[str, str] = {"idempotency-key": idempotency_key}

    if args.rail == "stripe-spt":
        challenge = next((c for c in challenges if c.get("method") == "stripe"), None)
        if not challenge:
            print('Error: Host did not emit a method="stripe" MPP challenge.', file=sys.stderr)
            return 1
        spt = os.environ.get("STRIPE_SPT", "").strip()
        if not spt:
            net_id = (challenge.get("request") or {}).get("methodDetails", {}).get("networkId", "")
            cents = (challenge.get("request") or {}).get("amount", "")
            print(
                f"Error: Set STRIPE_SPT=spt_... (minted for networkId={net_id}, amount={cents} cents).",
                file=sys.stderr,
            )
            return 2
        headers["authorization"] = build_mpp_header(challenge, {"spt": spt})
    elif args.rail == "tempo-mpp":
        challenge = next((c for c in challenges if c.get("method") == "tempo"), None)
        if not challenge:
            print('Error: Host did not emit a method="tempo" MPP challenge.', file=sys.stderr)
            return 1
        raw_tx = os.environ.get("TEMPO_RAW_TX", "").strip()
        if not raw_tx:
            print("Error: Set TEMPO_RAW_TX=0x... (signed Tempo pull transaction) or use wevm/mppx.", file=sys.stderr)
            return 2
        headers["authorization"] = build_mpp_header(
            challenge, {"type": "transaction", "signature": raw_tx}
        )
    elif args.rail == "base-x402":
        sig = os.environ.get("X402_PAYMENT_SIGNATURE", "").strip()
        if not sig:
            print("Error: Set X402_PAYMENT_SIGNATURE=<base64-x402-v2-signature>.", file=sys.stderr)
            return 2
        headers["payment-signature"] = sig

    paid_code, paid_hdrs, paid_body = http_json(
        target_url, method="POST", headers=headers, payload=payload
    )
    print(f"Paid HTTP {paid_code}")
    print(
        json.dumps(
            {
                "payment_receipt": paid_hdrs.get("payment-receipt"),
                "payment_response": paid_hdrs.get("payment-response"),
                "body": paid_body,
            },
            indent=2,
        )
    )
    return 0 if paid_code == 201 else 1


if __name__ == "__main__":
    raise SystemExit(main())
