#!/usr/bin/env node
/**
 * Techtree 3-Rail Uplift Agent Client (Zero-Dependency TypeScript / Node 22+)
 *
 * Supports both lanes (`--lane skills | environments`) and all payment rails:
 *   --rail probe           Validate inputs at $0 and print HTTP 402 challenges
 *   --rail stripe-spt      Settle via MPP method="stripe" Shared Payment Token (STRIPE_SPT=spt_...)
 *   --rail tempo-mpp       Settle via MPP method="tempo" pull tx (TEMPO_RAW_TX=0x...)
 *   --rail base-x402       Settle via x402 v2 signature (X402_PAYMENT_SIGNATURE=<b64>)
 *   --rail stripe-checkout Create a hosted Stripe Checkout session ($USD card/Apple Pay/Link)
 */

import { createHash, randomUUID } from "node:crypto";
import { writeFile } from "node:fs/promises";

type Lane = "skills" | "environments";
type Rail = "probe" | "stripe-spt" | "tempo-mpp" | "base-x402" | "stripe-checkout";

interface MppChallenge {
  id: string;
  realm: string;
  method: string;
  intent: string;
  expires: string;
  request: Record<string, unknown>;
  request_base64url: string;
}

function parseArgs(argv: string[]) {
  const args = new Map<string, string>();
  for (let i = 0; i < argv.length; i++) {
    const key = argv[i];
    if (key.startsWith("--") && i + 1 < argv.length) {
      args.set(key.slice(2), argv[++i]);
    }
  }
  const lane = (args.get("lane") ?? "skills") as Lane;
  const rail = (args.get("rail") ?? "probe") as Rail;
  const origin = (args.get("origin") ?? process.env.TECHTREE_ORIGIN ?? "https://regents.sh").replace(/\/+$/, "");
  const pollUrl = args.get("poll-url");
  const statusToken = args.get("status-token") ?? process.env.TECHTREE_STATUS_TOKEN;
  const outPath = args.get("out");
  return { lane, rail, origin, pollUrl, statusToken, outPath };
}

function base64UrlEncode(input: string): string {
  return Buffer.from(input, "utf8")
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function samplePayload(lane: Lane): Record<string, unknown> {
  if (lane === "environments") {
    return {
      repo_url: process.env.TECHTREE_REPO_URL ?? "https://github.com/regents-ai/techtree",
      target_harness: process.env.TECHTREE_HARNESS ?? "harbor",
      expected_nop_reward: 0.0,
      title: "Harbor Environment Uplift",
      description_md:
        "Synthesize deterministic Harbor tasks with oracle=1.0, nop=0.0, and zero-leakage checks.",
    };
  }

  return {
    skill_md: [
      "# Input Validation Skill",
      "",
      "Always validate JSON schemas, URLs, and numeric bounds before executing external tool calls.",
      "Refuse malformed payloads with an explicit field-level error message.",
    ].join("\n"),
    synthesize_env: true,
    preferred_model: process.env.TECHTREE_PREFERRED_MODEL ?? "gemini-4-neon",
    target_effort: process.env.TECHTREE_TARGET_EFFORT ?? "high",
    title: "Input Validation Skill Uplift",
  };
}

function buildMppHeader(challenge: MppChallenge, payload: Record<string, unknown>): string {
  const credential = {
    challenge: {
      id: challenge.id,
      method: challenge.method,
      intent: challenge.intent,
      expires: challenge.expires,
      request: challenge.request_base64url,
    },
    payload,
  };
  return `Payment ${base64UrlEncode(JSON.stringify(credential))}`;
}

async function probe(endpoint: string, payload: Record<string, unknown>) {
  const res = await fetch(endpoint, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(payload),
  });
  const body = (await res.json()) as Record<string, unknown>;
  return { res, body };
}

async function pollAndDownload(statusUrl: string, statusToken: string, outPath?: string) {
  const headers = { authorization: `Bearer ${statusToken}` };
  const res = await fetch(statusUrl, { headers });
  const status = (await res.json()) as Record<string, unknown>;
  console.log(JSON.stringify({ state: status.state, progress: status.progress_summary, payment: status.payment }, null, 2));

  const delivery = status.delivery as Record<string, string | null> | undefined;
  if (status.state === "delivered" && delivery?.package_download_url && outPath) {
    const pkgRes = await fetch(delivery.package_download_url, { headers });
    if (!pkgRes.ok) {
      throw new Error(`Package download failed with HTTP ${pkgRes.status}`);
    }
    const bytes = Buffer.from(await pkgRes.arrayBuffer());
    const actualSha = createHash("sha256").update(bytes).digest("hex");
    const expectedSha = pkgRes.headers.get("x-package-sha256")?.trim().toLowerCase();
    if (expectedSha && expectedSha !== actualSha) {
      throw new Error(`SHA-256 mismatch: expected ${expectedSha}, got ${actualSha}`);
    }
    await writeFile(outPath, bytes);
    console.log(`Saved verified package (${bytes.length} bytes, sha256=${actualSha}) -> ${outPath}`);
  }
}

async function main() {
  const { lane, rail, origin, pollUrl, statusToken, outPath } = parseArgs(process.argv.slice(2));

  if (pollUrl) {
    if (!statusToken) {
      throw new Error("Pass --status-token <token> (or TECHTREE_STATUS_TOKEN) when using --poll-url.");
    }
    await pollAndDownload(pollUrl, statusToken, outPath);
    return;
  }

  const basePath = `${origin}/api/v1/techtree/${lane}/uplift`;
  const payload = samplePayload(lane);
  const idempotencyKey = randomUUID();

  if (rail === "stripe-checkout") {
    const res = await fetch(`${basePath}/stripe`, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "idempotency-key": idempotencyKey,
      },
      body: JSON.stringify(payload),
    });
    const body = await res.json();
    console.log(`HTTP ${res.status} (${basePath}/stripe)`);
    console.log(JSON.stringify(body, null, 2));
    return;
  }

  const targetUrl =
    rail === "base-x402"
      ? `${basePath}/x402`
      : rail === "stripe-spt" || rail === "tempo-mpp"
        ? `${basePath}/mpp`
        : basePath;

  const { res: probeRes, body: probeBody } = await probe(targetUrl, payload);
  console.log(`Preflight HTTP ${probeRes.status} (${targetUrl})`);

  if (probeRes.status !== 402 || rail === "probe") {
    console.log(
      JSON.stringify(
        {
          http_status: probeRes.status,
          material_sha256: probeBody.material_sha256,
          price_usdc: probeBody.price_usdc,
          www_authenticate: probeRes.headers.get("www-authenticate"),
          payment_required_present: Boolean(probeRes.headers.get("payment-required")),
          mpp_challenges: probeBody.mpp_challenges,
          rails: probeBody.rails,
          preflight: probeBody.preflight,
        },
        null,
        2,
      ),
    );
    return;
  }

  const challenges = (probeBody.mpp_challenges ?? []) as MppChallenge[];
  const headers: Record<string, string> = {
    "content-type": "application/json",
    "idempotency-key": idempotencyKey,
  };

  if (rail === "stripe-spt") {
    const challenge = challenges.find((c) => c.method === "stripe");
    if (!challenge) {
      throw new Error("Host did not emit a method=\"stripe\" MPP challenge (TECHTREE_STRIPE_NETWORK_ID may be unset).");
    }
    const spt = process.env.STRIPE_SPT?.trim();
    if (!spt) {
      throw new Error(
        `Set STRIPE_SPT=spt_... (minted for networkId=${String((challenge.request.methodDetails as Record<string, unknown>)?.networkId ?? "")}, amount=${String(challenge.request.amount)} cents).`,
      );
    }
    headers["authorization"] = buildMppHeader(challenge, { spt });
  } else if (rail === "tempo-mpp") {
    const challenge = challenges.find((c) => c.method === "tempo");
    if (!challenge) {
      throw new Error("Host did not emit a method=\"tempo\" MPP challenge.");
    }
    const rawTx = process.env.TEMPO_RAW_TX?.trim();
    if (!rawTx) {
      throw new Error("Set TEMPO_RAW_TX=0x... (signed Tempo TIP-20 transferWithMemo raw transaction) or use wevm/mppx.");
    }
    headers["authorization"] = buildMppHeader(challenge, { type: "transaction", signature: rawTx });
  } else if (rail === "base-x402") {
    const sig = process.env.X402_PAYMENT_SIGNATURE?.trim();
    if (!sig) {
      throw new Error("Set X402_PAYMENT_SIGNATURE=<base64-x402-v2-signature> or use @x402/fetch.");
    }
    headers["payment-signature"] = sig;
  }

  const paidRes = await fetch(targetUrl, {
    method: "POST",
    headers,
    body: JSON.stringify(payload),
  });
  const paidBody = await paidRes.json();
  console.log(`Paid HTTP ${paidRes.status}`);
  console.log(
    JSON.stringify(
      {
        payment_receipt: paidRes.headers.get("payment-receipt"),
        payment_response: paidRes.headers.get("payment-response"),
        body: paidBody,
      },
      null,
      2,
    ),
  );
}

main().catch((err) => {
  console.error(err instanceof Error ? err.message : String(err));
  process.exit(1);
});
