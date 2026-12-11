#!/usr/bin/env python3
"""Independently verify exact McNemar, exact 2^6 sign-flip permutation, bootstrap CI, and SHA-256."""
import hashlib, itertools, json, math, pathlib, random

here = pathlib.Path(__file__).resolve().parent
rep = json.loads((here / "stage3_arena_report.json").read_text())
ff = rep["skills"][0]["frozen_final"]
orig = ff["original"]["per_case_rubric"]
opt = ff["nominated"]["per_case_rubric"]
ns = ff["no_skill"]["per_case_rubric"]
deltas = [b - a for a, b in zip(orig, opt)]
n = len(deltas)

# Exact two-sided McNemar on binary outcomes
wins = sum(1 for a, b in zip(ff["original"]["per_case_bin"], ff["nominated"]["per_case_bin"]) if b > a)
losses = sum(1 for a, b in zip(ff["original"]["per_case_bin"], ff["nominated"]["per_case_bin"]) if b < a)
k = wins + losses
p_mcnemar_orig = min(1.0, 2.0 * sum(math.comb(k, i) for i in range(min(wins, losses) + 1)) / (2**k)) if k else 1.0

ns_wins = sum(1 for a, b in zip(ff["no_skill"]["per_case_bin"], ff["nominated"]["per_case_bin"]) if b > a)
p_mcnemar_ns = min(1.0, 2.0 * (1 / (2**ns_wins))) if ns_wins else 1.0

# Exact 2^n paired sign-flip permutation test (exhaustive 64 assignments for n=6)
obs = sum(deltas) / n
all_means = [sum(s * d for s, d in zip(signs, deltas)) / n for signs in itertools.product((-1, 1), repeat=n)]
p_perm_exact_two = sum(1 for m in all_means if abs(m) >= abs(obs) - 1e-12) / len(all_means)
p_perm_exact_one = sum(1 for m in all_means if m >= obs - 1e-12) / len(all_means)

# Paired percentile bootstrap 95% CI (2000 resamples, seed 42)
rng = random.Random(42)
boots = sorted(sum(deltas[rng.randrange(n)] for _ in range(n)) / n for _ in range(2000))
ci_lo, ci_hi = boots[int(0.025 * len(boots))], boots[int(0.975 * len(boots))]

# Recompute deterministic frozen_final tree SHA-256
ff_dir = here.parent / "coupled_env" / "final" / "frozen_final"
h = hashlib.sha256()
for p in sorted(ff_dir.rglob("*")):
    if p.is_file():
        rel = p.relative_to(ff_dir).as_posix().encode()
        data = p.read_bytes()
        h.update(rel + b"\0" + str(len(data)).encode() + b"\0" + data + b"\n")
sha_actual = h.hexdigest()
sha_expected = rep["skills"][0]["env_snapshots"]["final"]["frozen_final_sha256"]

print(json.dumps({
    "n": n,
    "strict_passes": {"no_skill": ff["no_skill"]["passed"], "original": ff["original"]["passed"], "optimized": ff["nominated"]["passed"]},
    "mean_rubric_pct": {"no_skill": round(sum(ns)/n*100, 2), "original": round(sum(orig)/n*100, 2), "optimized": round(sum(opt)/n*100, 2)},
    "per_case_rubric_deltas_pp": [round(d * 100, 2) for d in deltas],
    "mean_delta_pp": round(obs * 100, 2),
    "orig_vs_opt_exact_mcnemar_p": p_mcnemar_orig,
    "orig_vs_opt_exact_signflip_p_two_sided": p_perm_exact_two,
    "orig_vs_opt_exact_signflip_p_one_sided": p_perm_exact_one,
    "orig_vs_opt_percentile_bootstrap_ci95_pp": [round(ci_lo * 100, 2), round(ci_hi * 100, 2)],
    "noskill_vs_opt_exact_mcnemar_p": p_mcnemar_ns,
    "frozen_final_sha256_match": sha_actual == sha_expected,
    "frozen_final_sha256": sha_actual,
}, indent=2))
assert sha_actual == sha_expected
