# Role-dependent causal transfer across language models under disjoint calibration

**Author:** Sean Brennan (Regents Labs Research)  
**Pre-registered protocol:** Manifest SHA-256 `b3c8cda20e67938f09b256b4a8653d594ff59d3fc234dd2caac79da61e861dfc` (Stage 0-1, sealed `2026-12-02T16:09:59Z`); Stage 5 coverage seal SHA-256 `87748e2fcf8a1b6f415b8e06dabdfafefb527eca6404aada22ce151e296822bf` (sealed `2026-12-08T16:13:54Z`)  
**Compiled LaTeX PDF:** [main.pdf](/math/assets/role_dependent_causal_transfer.pdf) | **Reproducibility release:** [release.zip](/math/assets/role_dependent_causal_transfer_release.zip)

## Abstract

Closed-form linear maps can move intermediate activations between independently trained language models and change what the recipient generates (Cheng et al., 2026). We ask a narrow question about that operation: when the map is fit on calibration text that shares no entities, relations, or answer tokens with the test prompts, which kinds of internal state still transfer causally? In a pre-registered study of 30 directed pairs among six model families (1.7B to 7B parameters), we compare four token roles under one patching protocol and lineage-clustered inference. Subject-entity states ($R_1$) transfer: a role-matched map reaches `33.73%` counterfactual swap accuracy against `24.87%` for a pooled map at the same layers, and wins on 29 of 30 pairs (dyadic `p = 0.0036`). The pre-registered margin of `+15` points was not met. Final-token answer states ($R_2$, `3.53%`) and multi-hop bridge states ($R_4$, `2.67%`) do not beat the pooled map. In-context task vectors ($R_3$) transfer at the within-model ceiling on held-out operands of calibration tasks (`62.48%` against `61.73%` within-model), while on held-out task categories the within-model patch itself recovers only `7.79%` of items (native five-shot `78.78%`), leaving little room to measure translation. Donor identity accounts for `59.8%` of variance in $R_1$ transfer and recipient identity for `15.5%`; donor width alone accounts for `35.7%`, which is not significant under a node-permutation test (`p = 0.083`). Inter-model linear CKA shows no detectable association with transfer. We also correct the estimator analysis of an earlier draft, show that the implemented map discards every component of the donor state outside the calibration span, and test that mechanism directly in a second pre-registered 30-pair intervention. The intervention splits the negative endpoints into two mechanisms: unseen-category $R_3$ transfer follows span exclusion (adding held-out categories cuts the span residual by `40.5%` and raises accuracy to `12.1%` against `2.5%` for placebo tasks), whereas $R_2$ and $R_4$ falsify pure span exclusion (answer-coverage templates raise $R_2$ to `52.8%` and $R_4$ to `34.4%` without lowering the mean span residual, with matched disjoint-answer placebos supplying roughly half the gain). We release per-item outcomes for all pairs.

## 1. Introduction

Several recent results suggest that independently trained networks learn related representations (Huh et al., 2024), and that the relation is close enough to linear that a fitted map can carry an activation from one model into another and change the recipient's output (Cheng et al., 2026). This makes cross-model activation transfer a useful probe of representational correspondence: it asks not only whether two spaces look similar under a metric such as CKA (Kornblith et al., 2019; Gröger et al., 2026), but whether a state from one model does the same work inside another.

That probe has a known weakness. If the map is fit on prompts that already contain the test facts or their answers, a successful transfer may reflect fitting rather than correspondence. Our study removes that confound by construction. All Stage 1 maps are fit on 1,024 generic encyclopedic sentences with zero overlap in test subjects, relations, and answer tokens, and the test sets were sealed before any GPU work. Within that constraint we ask which internal roles transfer, using four roles drawn from within-model interpretability work: subject-entity enrichment and binding (Feng & Steinhardt, 2024; Nief et al., 2026; Dai et al., 2026), final-token factual readout (Meng et al., 2022), in-context task vectors (Hendel et al., 2023; Todd et al., 2024), and multi-hop bridge states (Zhong et al., 2023).

A transfer can succeed at one level and fail at the next. We separate five endpoints of increasing demand: (1) geometric similarity of the two spaces; (2) a behavioral effect when a donor state is substituted into the recipient; (3) correct answer generation from the substituted state; (4) durable weight edits that keep the information after the donor is removed; and (5) preservation of unrelated capabilities after such edits. This paper measures endpoints (1) to (3) and does not draw conclusions about weight editing.

## 2. Related work and comparison with Theta

**Pairwise activation alignment.** *Plato's Key* (Cheng et al., 2026) fits a centered orthogonal map with a scalar scale and swaps factual hidden states between independently pretrained models (median `41%` across 20 pairs against `55%` within-model). Huang et al. (2025) learn linear transformations between models to transfer concept steering vectors; their maps and objectives differ from the orthogonal maps studied here. Multi-way alignment (Achara et al., 2026) fits a shared reference space across many models, and Drift-Adapter (Vejendla, 2025) learns maps between embedding models to avoid re-indexing a vector database.

**Weight-space models.** Theta (Knyazev et al., 2026) is a pretrained transformer encoder-decoder over network parameters; its largest checkpoint has 3B parameters and was trained on 50,000 open-weight models. Its released evaluations cover reconstruction (ImageNet ResNet-50 at `60.4%` top-1 after decoding and `67.4%` after 10 refinement steps, against `76.3%` originally), latent refinement, and latent optimization on small tasks.

| Dimension | This paper | Theta (released experiments) |
|---|---|---|
| Represented object | Internal activations elicited by inputs | Network parameter tensors |
| How correspondence is learned | Pairwise linear map fit on calibration activations | Pretrained nonlinear weight encoder-decoder |
| Operation evaluated | Cross-model activation substitution | Reconstruction, refinement, latent optimization |
| Success criterion | Recipient output follows the transferred state | Decoded weights preserve function, or optimization reaches a target in fewer steps |

The released Theta experiments do not include a donor-to-recipient factual transfer benchmark between independently trained language models, so the two approaches have not been ranked on a shared task. A future comparison would first need to show that the recipient survives a Theta encode-decode round trip, so that a failed transfer is not reconstruction damage.

**Editing, memory, and intermediate readouts.** Locate-and-edit methods (Meng et al., 2022, 2023; Gupta, Sajnani, & Anumanchipalli, 2024; Fang et al., 2025; Zhang et al., 2026) edit weights within one model. MindBridge (Li et al., 2025) uses a separately pretrained memory modality attachable across models, which is distinct from gradient-free activation alignment. Closed-form weight imprinting (Vernij, 2026) motivates endpoint (4), left to separate work. Raw logit-lens readouts of intermediate layers are biased and brittle (Belrose et al., 2023), so we treat intermediate readouts as descriptive only.

## 3. The estimator and what follows from its form

**The implemented map.** For centered calibration activations $X_A \in \mathbb{R}^{n \times d_A}$ and $X_B \in \mathbb{R}^{n \times d_B}$ with thin SVDs truncated to rank $k = \min(n-1, d_A, d_B)$ ($X_A = U_A S_A V_A^\top$, $X_B = U_B S_B V_B^\top$), partial whitening weights $w_A = (s_A^2 + \gamma_A)^{-a/2}$ and $w_B = (s_B^2 + \gamma_B)^{-a/2}$ ($a = 0.45$, or $0.30$ for $R_3$; $\gamma = 0.02$ times mean squared singular value) give $n \times k$ whitened coordinates $\tilde{A} = X_A V_A \operatorname{diag}(w_A)$ and $\tilde{B} = X_B V_B \operatorname{diag}(w_B)$. The square core rotation is $R = \hat{U}\hat{V}^\top$ from $\tilde{A}^\top \tilde{B} = \hat{U}\hat{\Sigma}\hat{V}^\top$, and the implemented map is

$$T(h) = \mu_B + \alpha (h - \mu_A) M, \qquad M = V_A \operatorname{diag}(w_A) R \operatorname{diag}(w_B)^{-1} V_B^\top, \qquad \alpha = \frac{\|X_B\|_F}{\|X_A M\|_F}.$$

The scale $\alpha$ matches norms and is not the least-squares scale $\alpha_\star = \langle X_A M, X_B\rangle_F / \|X_A M\|_F^2$. With $n = 1{,}024$ calibration rows and $d \ge 2{,}048$ across all six models, $k = 1{,}023$ for every pair; map rank is therefore fixed by sample size rather than model width. Define the span residual of a donor state $h$ against $\mathcal{S}_{\mathrm{cal}} = \operatorname{row}(X_A)$ (orthogonal projector $P$) as

$$e(h) = \frac{\|(I - P)(h - \mu_A)\|_2}{\|h - \mu_A\|_2}.$$

**Proposition 1 (The map factors through the calibration span).** If $\operatorname{rank}(X_A) = k$, then $M = PM$ and $T(h) = T(\mu_A + P(h - \mu_A))$ for every $h$, so a fraction $e(h)^2$ of centered donor energy has no effect on $T(h)$. This is a property of the estimator; whether the discarded component causes task failure is an empirical question tested in Section 6.

**Proposition 2 (Noiseless identifiability of the square core).** If $\tilde{A} \in \mathbb{R}^{n \times k}$ has full column rank and $\tilde{B} = \tilde{A} R_\star$ with $R_\star$ orthogonal, then $R = \hat{U}\hat{V}^\top = R_\star$ by uniqueness of the polar decomposition of $\tilde{A}^\top \tilde{B} = (\tilde{A}^\top \tilde{A}) R_\star$.

**Remark 1 (Rectangular orthogonal maps).** For the unwhitened least-squares objective $\min_Q \|X_A Q - X_B\|_F^2$, expanding gives $\operatorname{tr}(Q^\top X_A^\top X_A Q) + \|X_B\|_F^2 - 2\operatorname{tr}(Q^\top X_A^\top X_B)$. When $d_A \le d_B$ and $QQ^\top = I_{d_A}$, the first term equals $\|X_A\|_F^2$ and the SVD factor minimizes the objective. When $d_A > d_B$ and $Q^\top Q = I_{d_B}$, the first term depends on $Q$ and the SVD factor is not a minimizer in general: for $X_A$ with rows $(1,0), (-1,0), (0,2), (0,-2)$ and $q_\star = (1,1)/\sqrt{2}$, the SVD factor $(1,4)/\sqrt{17}$ yields squared residual `0.9852` while $q_\star$ yields `0`. Because the implemented core is square ($k \times k$), it avoids this rectangular case.

**Proposition 3 (Single-matrix multi-role operator $M_\oplus = U G^{-1} C$).** For orthonormal role bases $U = [U_1, \dots, U_R]$ with full column rank, $G = U^\top U$, and $C = [U_1^\top Q_1; \dots; U_R^\top Q_R]$: (i) $x^\top M_\oplus = x^\top Q_r$ for $x \in \operatorname{col}(U_r)$; (ii) $\delta^\top M_\oplus = 0$ for every perturbation $\delta \perp \operatorname{col}(U)$ (orthogonal perturbations are annihilated, not amplified); and (iii) writing $\Delta = C - U^\top Q_0$ for any reference map $Q_0$, $M_\oplus = P_U Q_0 + U G^{-1} \Delta$, so $\|\delta^\top M_\oplus\|_2 \le \|P_U \delta\|_2 (\|Q_0\|_2 + \|\Delta\|_2 / \sigma_{\min}(G)^{1/2})$. Conditioning amplifies perturbations only through disagreement $\Delta$ across role maps.

## 4. Results across 30 pairs (Stage 1)

![Geometry and role-dependent transfer across 30 pairs](/math/assets/transfer_figures/fig1_geometry_and_role_matrix.png)

| Map or control | Eval $R_1$ | Eval $R_2$ | Eval $R_3$ (unseen-8) | Eval $R_4$ |
|---|---|---|---|---|
| $R_1$ map | **33.73%** `[28.5, 38.5]` | 0.57% `[0.0, 1.8]` | 0.00% | 0.03% `[0.0, 0.1]` |
| $R_2$ map | 4.93% `[2.0, 8.4]` | **3.53%** `[1.1, 6.9]` | 0.15% `[0.0, 0.4]` | 1.28% `[0.1, 3.3]` |
| $R_3$ map | 0.33% `[0.0, 0.9]` | 1.00% `[0.4, 1.7]` | **0.05%** `[0.0, 0.2]` | 0.00% |
| $R_4$ map | 3.70% `[1.3, 6.4]` | 5.40% `[1.2, 11.8]` | 0.06% `[0.0, 0.3]` | **2.67%** `[0.4, 6.1]` |
| Pooled map, depth-paired | 24.87% `[21.4, 28.6]` | 9.70% `[5.0, 15.9]` | 0.31% `[0.0, 0.9]` | 3.28% `[0.3, 8.3]` |
| Pooled map, CKA-paired | 23.37% `[20.1, 26.9]` | 8.07% `[4.3, 11.7]` | 0.12% `[0.0, 0.4]` | 2.42% `[0.1, 6.0]` |
| Role-matched, CKA-paired | 31.57% `[26.4, 36.3]` | 3.87% `[1.0, 8.0]` | 0.00% | 2.28% `[0.4, 4.9]` |
| One-matrix, 3 roles ($\kappa(G) = 45.91$) | 30.63% `[26.7, 34.9]` | 12.67% `[5.7, 21.9]` | 0.53% `[0.1, 1.3]` | 4.72% `[1.0, 10.4]` |
| One-matrix, 4 roles ($\kappa(G) = 249.27$) | 30.10% `[26.0, 34.2]` | 10.17% `[4.6, 17.8]` | 0.26% `[0.1, 0.5]` | 3.69% `[0.8, 8.8]` |
| Unsupervised router | 32.87% `[27.9, 37.8]` | n/a | 0.00% | 2.06% `[0.0, 5.5]` |
| Random subspace ($k = 32$) | 7.17% `[5.1, 9.0]` | 0.00% | 0.00% | 0.00% |
| Shuffled pairs | 1.37% `[0.6, 2.3]` | 0.00% | 0.00% | 0.00% |
| Within-model ceiling ($B \to B$) | 58.50% | 80.83% | 7.79% | 26.63% |

- **$R_1$:** Beats depth-paired pooled maps on **29 of 30 pairs** (`+8.87` points, dyadic `95%` CI `[+5.14, +11.79]`, `p = 0.0036`; falls short of the pre-registered `+15`-point margin). Single-matrix 3-role reaches `30.63%` (`90.8%` of solo $R_1$); adding collinear $R_2$ inflates $\kappa(G)$ from `45.91` to `249.27` with negligible $R_1$ change (`30.10%`), consistent with Proposition 3.
- **$R_2$ and $R_4$:** Role-matched maps trail pooled (`R2`: `3.53%` vs `9.70%`, `p = 0.048`; `R4`: `2.67%` vs `3.28%`, `p = 0.77`). $R_4$ is heterogeneous (`6` wins, `10` losses, `14` ties); the `Qwen -> OLMo` outlier (`25.0%` vs `0.0%` pooled) rests on only `7` distinct donor-known `MQuAKE` chains (`30` hits from two chains, while `OLMo` scores `0%` self-swap).
- **$R_3$ patching cost versus translation cost:** On unseen-8 categories, native 5-shot solves `78.78%` of items, within-model patching solves only `7.79%`, and cross-model patching solves `0.05%`. Most of the gap from native 5-shot is within-model patching cost. On held-out operands of the 16 calibration tasks, within-model patching solves `61.73%` and cross-model patching solves `62.48%` (`2.04%` zero-shot).

## 5. Donor identity, width, and CKA

![Donor identity and CKA structure of R1 transfer](/math/assets/transfer_figures/fig2_asymmetry_and_cka_dissociation.png)

- **Donor identity vs. width:** Additive models assign `59.8%` of $R_1$ variance to donor identity, `15.5%` to recipient identity, and `74.2%` jointly. Donor width correlates with $R_1$ at `r = +0.597` (`35.7%` variance, not `59.8%`), which is not significant under node permutation (`QAP p = 0.083`; donor-level `n = 6` `r = +0.773`, exact permutation `p = 0.083`).
- **CKA:** Mean best-layer linear CKA is `0.8425` (`[0.6383, 0.9527]`) and shows no detectable linear association with transfer (`R1`: `r = -0.052`, `QAP p = 0.77`; `R2`: `r = +0.222`, `p = 0.45`; `R4`: `r = -0.170`, `p = 0.45`). Holding role matching fixed, CKA layer selection changes pooled $R_1$ by `-1.50` points (`p = 0.30`) and role-matched $R_1$ by `-2.17` points (`p = 0.16`), whereas role matching helps at both depth-paired (`+8.87` points) and CKA-paired (`+8.20` points, `p = 0.003`) layers.

## 6. Matched calibration-coverage intervention (Stage 5)

![Stage 5 matched calibration coverage and span residual](/math/assets/transfer_figures/fig3_stage5_coverage.png)

Executed on one `NVIDIA A100-SXM4-40GB` (`12.58` own CU within the `16.0` CU cap, `0` active VMs afterward; [REPORT.md](/math/assets/role_dependent_causal_transfer_release.zip)). All five `C0` role means reproduced Stage 1 within `<= 1.40` points (`R1`: `32.33%` vs `33.73%`; `R2`: `3.33%` vs `3.53%`; `R4`: `2.14%` vs `2.67%`; `R3 unseen-8`: `0.05%` vs `0.05%`; `R3 seen-16`: `62.42%` vs `62.48%`), with `6/6` Hendel layers identical; `bf16` rounding between L4 and A100 shifted `1` to `5` borderline native items per model and thus the swap draws (`0/30` identical lists across runs), while all Stage 5 contrasts share identical items within one run.

| Arm (budget `n = 1,024`) | $R_1$ acc | $R_1$ $e(h)$ | $R_2$ acc | $R_2$ $e(h)$ | $R_4$ acc | $R_4$ $e(h)$ |
|---|---|---|---|---|---|---|
| `C0` (open-vocab prose) | 32.3% `[28.2, 35.4]` | 0.544 | 3.3% `[1.0, 6.3]` | 0.575 | 2.1% `[0.2, 5.1]` | 0.595 |
| `C2T25` (25% template placebo) | 30.9% `[26.4, 34.8]` | 0.555 | 28.1% `[19.3, 37.1]` | 0.582 | 13.3% `[4.6, 23.5]` | 0.590 |
| `C1T25` (25% answer coverage) | 30.6% `[26.1, 34.2]` | 0.555 | 46.9% `[39.4, 54.0]` | 0.577 | 26.4% `[12.2, 40.8]` | 0.587 |
| `C2T50` (50% template placebo) | 27.2% `[23.8, 30.6]` | 0.554 | 29.0% `[20.7, 38.4]` | 0.581 | 16.9% `[6.1, 29.9]` | 0.594 |
| `C1T50` (50% answer coverage) | 26.8% `[23.4, 30.4]` | 0.553 | **52.8%** `[45.4, 60.4]` | 0.576 | **34.4%** `[16.0, 52.8]` | 0.591 |
| `C1F50` (50% factual disjoint-rel) | **44.3%** `[39.5, 49.4]` | 0.526 | 13.1% `[6.1, 19.8]` | 0.588 | 16.7% `[7.8, 26.7]` | 0.619 |

| $R_3$ arm (budget `n = 289`) | Unseen-8 acc | Unseen-8 $e(h)$ | Seen-16 val acc | Seen-16 $e(h)$ |
|---|---|---|---|---|
| `R3_C0` (16 seen tasks) | 0.05% `[0.0, 0.2]` | 0.750 | 62.4% `[58.4, 66.4]` | 0.088 |
| `R3_P8` (8 placebo tasks) | 2.5% `[1.3, 3.8]` | 0.720 | 47.3% `[44.6, 50.4]` | 0.329 |
| `R3_K8` (8 unseen categories) | **12.1%** `[10.0, 14.0]` | **0.446** | 47.6% `[44.7, 50.6]` | 0.336 |

Pre-registered adjudication (all six Family P contrasts pass Holm at $\alpha = 0.05$):
1. **Unseen-category $R_3$: `COVERAGE CAUSAL (supported)`.** `R3_K8` cuts $e(h)$ by `-0.303` (`0.750 -> 0.446`, `-40.5%`, `p = 0.0002`; `-0.274` vs placebo `R3_P8`, `p = 0.00033`), raises unseen-8 accuracy by `+12.01` points (`p_holm = 0.0004`; `+9.58` over `R3_P8`, `p_holm = 0.0015`), tracks item-level $\Delta e_i$ (slope `-0.91`, `p = 0.0057`), preserves the 8 kept seen tasks (`77.1%` vs `75.9%`), and drops the 8 removed seen tasks (`44.4% -> 8.1%`).
2. **Late readout $R_2$ and bridge $R_4$: `ANOTHER MECHANISM` (span exclusion falsified).** `C1T50` boosts $R_2$ by `+49.43` points (`p_holm = 0.00024`) and $R_4$ by `+32.28` points (`p_holm = 0.0255`), beating matched placebo `C2T50` by `+23.80` points on $R_2$ (`p_holm = 0.00030`) and `+17.50` points on $R_4$ (`p_holm = 0.0312`), yet mean $e(h)$ stays flat (`+0.001` on $R_2$, `p = 0.78`; `-0.004` on $R_4$, `p = 0.24`). The disjoint-answer placebo `C2T50` supplies roughly half the gain (`+25.63` points on $R_2$, `+14.78` on $R_4$). Thus $R_2$ and $R_4$ failure separates into (i) readout prompt-format mismatch (`C2T50 - C0`) and (ii) inside-span orientation of target answer directions (`C1T50 - C2T50`), corroborated by covered-vs-uncovered item premiums in `C1T25` (`+46.0` vs `+17.1` points on $R_2$) and `C1F50`.
3. **Double dissociation on $R_1$ and conditional recovery:** Synthetic templates lower $R_1$ equally for `C1T50` (`-5.57` points) and `C2T50` (`-5.17` points), while disjoint-relation factual prose (`C1F50`) raises $R_1$ to `44.3%` (`+11.9` points, `p = 0.0015`) and lowers $R_1$ $e(h)$ by `-0.019`. Conditional on within-recipient self-swap success, cross-model recovery reaches `94.3%` on seen-16 $R_3$, `55.5%` on $R_1$ (`C0`), and jumps from `4.8%` to `76.3%` on $R_2$ (`3.6%` to `39.5%` on $R_4$) under `C1T50`.

## 7. Scope and descriptive appendix

Weight-editing, unlearning, and refusal-gating experiments from the broader campaign are omitted from the paper's claims because the weight-editing suite lacks two required controls: a recipient-native representation fed into the same editor, and a convergence-oriented direct LoRA upper bound. Appendix B of [main.pdf](/math/assets/role_dependent_causal_transfer.pdf) includes one descriptive raw logit-lens readout on `OLMo-2-1B -> Qwen2.5-7B-Instruct` (`70.25%` top-5 at donor layer 14; after mapping to Qwen layer 26, `68.36%` top-5 on calibration sentences vs `2.25%` on taught facts), explicitly noting the limitations of raw intermediate readouts (Belrose et al., 2023).

![Descriptive raw logit-lens readout](/math/assets/transfer_figures/figA1_raw_logit_lens.png)
