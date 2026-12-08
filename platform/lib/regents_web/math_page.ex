defmodule RegentsWeb.MathPage do
  @moduledoc """
  Regents Labs Math Results page at `/math`.

  Combines published research papers (cryptanalysis, big-key obfuscation, and
  cross-model representation alignment), offline reproducibility artifacts, and
  the live client-side verification workbench inside the standard Regents Labs
  header and design-token system.
  """

  use Phoenix.Component

  @papers [
    %{
      label: "Alignment",
      title: "Role-Dependent Causal Transfer Across Language Models Under Disjoint Calibration",
      summary:
        "Pre-registered 6-family, 30-pair activation-transfer study and Stage 5 matched calibration-coverage intervention: role-matched R1 entity alignment beats pooled maps on 29/30 pairs (33.73% vs 24.87%, p = 0.0036), while Stage 5 splits negative endpoints into span exclusion for unseen R3 tasks (-40.5% residual, 12.1% vs 2.5% placebo) versus readout prompt-format shift plus inside-span alignment for R2 (52.8%) and R4 (34.4%).",
      pages: "15 pages",
      size: "586 KB",
      pdf: "/math/assets/role_dependent_causal_transfer.pdf",
      markdown: "/math/assets/role_dependent_causal_transfer.md",
      bundle: "/math/assets/role_dependent_causal_transfer_release.zip",
      bundle_label: "Release (3.5 MB)"
    },
    %{
      label: "Paper A",
      title:
        "Exposed-Cut Subspace Extraction and Controlled Gate-Mix Auditing of Reversible-Circuit Local Mixing",
      summary:
        "Separates SCP, iO, UCSD, and WB-KR; 5D subspace matching extracts all five 32-bit subkeys from the blinded 3,886-gate SPN challenge while 4n nonlinear masking leaves 0 exposed cuts, backed by a 2×2 upstream Rust ablation (embedded-masking 32w & three-mask 144w), ratio-matched padding (AUC 0.500), and head-to-head SI-WBKA vs. LDA/HO-LDA/WBLPN benchmarks.",
      pages: "19 pages",
      size: "748 KB",
      pdf: "/math/assets/paper_a.pdf",
      view: "si-wbka",
      lab_label: "Key recovery"
    },
    %{
      label: "Paper B",
      title:
        "Finite-Parameter BK-VGB ⇔ BK-SIO Duality, Active-Wire Reversible Self-Feeding, and Conditional Non-Lattice Application Templates",
      summary:
        "Quantitative 1 GiB self-feeding costs against the 2^132 bit-ops ceiling, explicit-address b_gate(W) active-wire capacity past B = 1,024, finite BK-VGB ⇔ BK-SIO duality, and the repaired Sahai–Waters selective SNARG verifier.",
      pages: "14 pages",
      size: "618 KB",
      pdf: "/math/assets/paper_b.pdf",
      view: "budget",
      lab_label: "Security budget"
    },
    %{
      label: "Paper C",
      title:
        "Global Tangent-Bundle Cryptanalysis of Orthogonal Tensor-Product Obfuscation (GJK18)",
      summary:
        "Specification-faithful polynomial-time break of the Feb 21, 2019 GJK18 CO_k / SO_3 tensor-product scheme: L = 34 dummy-expanded k = 3 break (0 / 2,394 residuals), dense 81×1,225×1,225 internal+root Theorem 5 break (0 / 1,800 residuals), and end-to-end k = 4 split-spinor break (84/84 CSO_4 audits).",
      pages: "15 pages",
      size: "677 KB",
      pdf: "/math/assets/paper_c.pdf",
      view: "so3",
      lab_label: "SO3 tangent lab"
    },
    %{
      label: "Master ledger",
      title:
        "Time-Bounded Full-Access Big-Key Obfuscation: Impossibility Thresholds, Conditional Applications, and Candidate Cryptanalysis",
      summary:
        "Unified technical report and 12-attack bit-normalized 1 GiB (N = 2^33 bits, N^4 = 2^132 bit-ops) verification ledger across circuits, tensors, groups, and self-feeding.",
      pages: "27 pages",
      size: "874 KB",
      pdf: "/math/assets/paper.pdf",
      view: "ledger",
      lab_label: "Ledger"
    }
  ]

  @views [
    %{id: "si-wbka", label: "Key recovery"},
    %{id: "barak", label: "Self-feeding"},
    %{id: "budget", label: "Security budget"},
    %{id: "so3", label: "SO3 tangent lab"},
    %{id: "ledger", label: "Ledger"}
  ]

  def page(assigns) do
    assigns = assign(assigns, papers: @papers, views: @views)

    ~H"""
    <main id="math-results" class="math-page" aria-labelledby="math-title">
      <header class="math-page__header">
        <div class="math-page__header-line">
          <nav aria-label="Breadcrumb">
            <ol class="math-page__crumbs">
              <li><a href="/about">Company</a></li>
              <li>
                <Regent.Icons.icon name="chevron-right" />
                <span aria-current="page">Math Results</span>
              </li>
            </ol>
          </nav>

          <div class="math-page__header-actions">
            <a href="#math-papers" class="math-header-link">
              <Regent.Icons.icon name="file-text" />
              <span>5 Papers</span>
            </a>
            <a
              href="/math/assets/bigkey_artifacts.tar.gz"
              download
              class="math-header-link math-header-link--mono"
            >
              <Regent.Icons.icon name="download" />
              <span>Artifacts (.tar.gz)</span>
            </a>
          </div>
        </div>

        <h1 id="math-title">Math Results</h1>
        <p class="math-page__lede">
          Cross-model representation alignment, cryptanalysis, finite-parameter impossibility bounds,
          and live browser verifiers from Regents Labs — peer-reviewed PDFs, offline reproducibility
          bundles, and interactive solvers that execute directly in your browser.
        </p>
      </header>

      <section id="math-papers" class="math-papers" aria-labelledby="math-papers-title">
        <header class="math-papers__head">
          <div>
            <h2 id="math-papers-title">Research papers</h2>
            <p class="math-papers__sub">
              December 2026 · Revised audit edition · Standalone PDFs, reproducibility bundles, and
              live verification labs.
            </p>
          </div>
          <a
            href="/math/assets/bigkey_artifacts.tar.gz"
            download
            class="rg-button rg-button--secondary math-artifacts-btn"
          >
            <Regent.Icons.icon name="download" />
            <span>Download artifacts (441 KB)</span>
          </a>
        </header>

        <ol class="math-papers__list">
          <li :for={paper <- @papers} class="math-paper-row">
            <div class="math-paper-row__id">
              <span class="math-paper-row__code">{paper.label}</span>
              <span class="math-paper-row__meta">{paper.pages} · {paper.size}</span>
            </div>
            <div class="math-paper-row__body">
              <h3 class="math-paper-row__title">
                <a href={paper.pdf} target="_blank" rel="noopener noreferrer">
                  {paper.title}
                </a>
              </h3>
              <p class="math-paper-row__summary">{paper.summary}</p>
            </div>
            <div class="math-paper-row__actions">
              <a
                :if={paper[:view]}
                href={"##{paper.view}"}
                data-paper-lab={paper.view}
                class="math-paper-action"
              >
                <span>Open lab</span>
              </a>
              <a
                :if={paper[:markdown]}
                href={paper.markdown}
                target="_blank"
                rel="noopener noreferrer"
                class="math-paper-action"
              >
                <span>Markdown</span>
              </a>
              <a
                :if={paper[:bundle]}
                href={paper.bundle}
                download
                class="math-paper-action"
              >
                <span>{paper[:bundle_label] || "Release (.zip)"}</span>
              </a>
              <a
                href={paper.pdf}
                target="_blank"
                rel="noopener noreferrer"
                class="math-paper-action math-paper-action--pdf"
              >
                <span>PDF</span>
                <Regent.Icons.icon name="arrow-up-right" />
              </a>
            </div>
          </li>
        </ol>

        <footer class="math-papers__foot">
          <p>
            <strong>Offline reproducibility bundles</strong>
            — BigKey Rust/Python verifiers and JSON certificates in
            <code>bigkey_artifacts.tar.gz</code>
            (441 KB), and the 30-pair Stage 1 + Stage 5 alignment protocol, per-item CSV (204,660
            rows), and raw outputs in <code>role_dependent_causal_transfer_release.zip</code>
            (3.5 MB).
          </p>
          <div class="math-paper-row__actions">
            <a
              href="/math/assets/role_dependent_causal_transfer_release.zip"
              download
              class="math-papers__foot-link"
            >
              Download alignment .zip
            </a>
            <a href="/math/assets/bigkey_artifacts.tar.gz" download class="math-papers__foot-link">
              Download BigKey .tar.gz
            </a>
          </div>
        </footer>
      </section>

      <section id="math-workbench" class="math-workbench" aria-labelledby="math-workbench-title">
        <div class="math-workbench__bar">
          <div class="math-workbench__bar-copy">
            <h2 id="math-workbench-title">Interactive verification workbench</h2>
            <span class="math-workbench__scope">1&nbsp;GiB · N = 2^33 bits · client-side JS</span>
          </div>
          <nav class="math-tabs" aria-label="Workbench views">
            <a
              :for={{view, idx} <- Enum.with_index(@views)}
              href={"##{view.id}"}
              data-view-link={view.id}
              aria-current={if idx == 0, do: "page"}
            >
              {view.label}
            </a>
          </nav>
        </div>

        <div class="title-row">
          <div>
            <h3 id="page-h1">Subspace-intersection key recovery (SI-WBKA)</h3>
            <p class="finding" id="page-finding">
              Iterative 5D subspace matching extracts all five 32-bit subkeys (0x60e5e5fe to
              0xb35ae659) from the blinded 3,886-gate SPN challenge in browser JS, while 4n
              nonlinear masking leaves 0 exposed cuts.
            </p>
          </div>
          <div class="title-actions">
            <button type="button" class="btn primary" id="wb-run-btn">
              Peel all 5 round keys
            </button>
            <button type="button" class="btn primary" id="barak-run-btn" hidden>
              Run 5-mode self-feeding
            </button>
            <button type="button" class="btn primary" id="budget-reset-btn" hidden>
              Reset 1 GiB defaults
            </button>
            <button type="button" class="btn primary" id="so3-run-btn" hidden>
              Run F_65537 tangent lab
            </button>
            <button type="button" class="btn primary" id="ledger-verify-btn" hidden>
              Verify SHA-256 openings
            </button>
          </div>
        </div>

        <%!-- VIEW 1: SI-WBKA White-Box Key Recovery & Reversible Circuit X-Ray --%>
        <section id="view-si-wbka" class="view-pane stack" aria-labelledby="page-h1">
          <div class="kpis">
            <div class="kpi">
              <div class="kpi-label">Recovered Round-1 key</div>
              <div class="kpi-value" id="kpi-wb-k1"><code>0x60e5e5fe</code></div>
              <div class="delta" id="kpi-wb-k1-delta">Matches SHA-256 opening 60e5e5fe</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">Exposed S-box subspace</div>
              <div class="kpi-value" id="kpi-wb-margin">5<small>/ 5 dim (+6 margin)</small></div>
              <div class="delta">PRESENT off-diagonal cap: dim &le; 3</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">Trajectory evaluations</div>
              <div class="kpi-value" id="kpi-wb-evals">1,024<small>evals</small></div>
              <div class="delta">24 uint16 words vs 16,384 BB diff</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">In-browser solve time</div>
              <div class="kpi-value" id="kpi-wb-time">14.0<small>ms</small></div>
              <div class="delta">1 GiB B200 floor: 0.51 ms</div>
            </div>
          </div>

          <section class="panel">
            <header>
              <div>
                <h4>Exposed-cut subspace X-ray: dim(U_t &cap; V_k) across candidate nibble keys</h4>
                <p class="panel-sub">
                  Theorem 5.2 (conditional exposed-cut uniqueness): every PRESENT key nibble spans a
                  5D subspace V_k &sub; F_2^16 with pairwise intersections in &#123;1, 2, 3&#125;,
                  invariant under affine maps within T (0 exposed cuts found in sampled 4n-masked
                  Rust searches).
                </p>
              </div>
              <span class="pill pos" id="wb-equiv-badge">
                0 / 64 live JS + 0 / 2^32 Rust verified
              </span>
            </header>

            <div class="control-bar">
              <div class="control-group">
                <label for="wb-mode">Target circuit</label>
                <select id="wb-mode" class="input-compact">
                  <option value="blinded">32-bit 4-Round SPN Challenge (3,886 gates, 32w)</option>
                  <option value="custom_agl">Synthesize custom key + AGL CNOT gauge (32w)</option>
                  <option value="custom_masked4n">
                    Synthesize custom key + 4n nonlinear shares (8&rarr;32w)
                  </option>
                </select>
              </div>
              <div class="control-group math-custom-key-wrap" id="wb-custom-key-wrap">
                <label for="wb-custom-key">Secret hex K_1</label>
                <input
                  id="wb-custom-key"
                  type="text"
                  class="input-compact input-hex"
                  value="cafe1234"
                  maxlength="8"
                />
              </div>
              <div class="range-wrap">
                <label for="wb-cut-slider">Cut position</label>
                <input id="wb-cut-slider" type="range" min="0" max="1943" value="16" />
                <span class="stamp num" id="wb-cut-readout">Gate 32 of 3,886</span>
              </div>
            </div>

            <div class="chip-row" id="wb-cut-chips" aria-label="Detected S-box completion cuts"></div>

            <div class="split-2">
              <div>
                <div class="xray-wrap">
                  <table
                    class="xray-matrix"
                    aria-label="Subspace intersection dimension by nibble and key candidate"
                  >
                    <thead>
                      <tr>
                        <th class="nib-col">Nibble (span)</th>
                        <th>0x0</th>
                        <th>0x1</th>
                        <th>0x2</th>
                        <th>0x3</th>
                        <th>0x4</th>
                        <th>0x5</th>
                        <th>0x6</th>
                        <th>0x7</th>
                        <th>0x8</th>
                        <th>0x9</th>
                        <th>0xa</th>
                        <th>0xb</th>
                        <th>0xc</th>
                        <th>0xd</th>
                        <th>0xe</th>
                        <th>0xf</th>
                      </tr>
                    </thead>
                    <tbody id="wb-xray-tbody"></tbody>
                  </table>
                </div>
                <div class="xray-legend">
                  <span><i class="swatch swatch--hit"></i>Unique 5 / 5 exposed key match</span>
                  <span><i class="swatch swatch--partial"></i>4 / 5 partial overlap</span>
                  <span>
                    <i class="swatch swatch--sat"></i>5 / 5 saturated span (dim U = 16, margin 0)
                  </span>
                </div>
              </div>

              <div class="pane-divider">
                <div class="chart-head">
                  <h5>Max nibble score margin across circuit cuts</h5>
                  <span class="meta">3 base constants (max 6)</span>
                </div>
                <div class="chart" id="wb-margin-chart"></div>

                <div class="table-wrap math-rounds-wrap">
                  <table aria-label="Iteratively peeled round keys">
                    <thead>
                      <tr>
                        <th>Peeling stage</th>
                        <th>Extracted key</th>
                        <th class="n">Min score</th>
                        <th class="n">Cut window</th>
                      </tr>
                    </thead>
                    <tbody id="wb-rounds-tbody"></tbody>
                  </table>
                </div>
              </div>
            </div>
          </section>

          <section class="panel">
            <header>
              <div>
                <h4>
                  Equal-function distinguishing (BK-iO): in-place Hessian scan vs upstream 6-stage
                  Rust
                </h4>
                <p class="panel-sub">
                  Separates equal-functionality BK-iO (C_0 &equiv; C_1 &equiv; id) from
                  compiler-artifact UCSD. Proposition 5.1 proves &#123;V_H(F) = 0&#125; &hArr;
                  deg_ANF(F) &le; 2.
                </p>
              </div>
              <button type="button" class="btn" id="wb-parta-btn">
                Re-scan blinded Y_0 vs Y_1
              </button>
            </header>

            <div class="control-bar" id="wb-parta-live"></div>

            <div class="table-wrap">
              <table aria-label="Committed blind equal-function experiments on upstream Rust Local-Mixing">
                <thead>
                  <tr>
                    <th>Equal-function blind suite (commit 52abe7d, 8&rarr;32 wires)</th>
                    <th>Pre-frozen classifier rule</th>
                    <th class="n">Held-out accuracy</th>
                    <th class="n">AUC</th>
                    <th class="n">One-sided p</th>
                  </tr>
                </thead>
                <tbody>
                  <tr>
                    <td>8-wire Identity BK-iO Challenge (8 circuits, 32w)</td>
                    <td>Interior Boolean Hessian V_H &gt; 0.15</td>
                    <td class="n">8 / 8 (100.0%)</td>
                    <td class="n">1.0000</td>
                    <td class="n">0.0039</td>
                  </tr>
                  <tr>
                    <td>
                      Upstream 6-stage Rust AFF_ID vs SPN_ID (unequal gate mix 36/28 vs 20/44)
                    </td>
                    <td>Output gate count |Y| &gt; 72,634</td>
                    <td class="n">28 / 32 (87.5%)</td>
                    <td class="n">0.9414</td>
                    <td class="n">0.00001</td>
                  </tr>
                  <tr>
                    <td>
                      Upstream 6-stage Rust AFF_ID vs SPN_ID (matched gate mix, same size rule)
                    </td>
                    <td>Output gate count |Y| &gt; 72,634</td>
                    <td class="n">13 / 32 (40.6%)</td>
                    <td class="n">0.4023</td>
                    <td class="n">0.8923</td>
                  </tr>
                  <tr>
                    <td>
                      Upstream 6-stage Rust AFF_ID vs SPN_ID (matched gate mix, re-calibrated)
                    </td>
                    <td>Bidirectional valley &Delta;_valley &lt; 0.0269</td>
                    <td class="n">15 / 32 (46.9%)</td>
                    <td class="n">0.4492</td>
                    <td class="n">0.7017</td>
                  </tr>
                  <tr>
                    <td>
                      2&times;2 Factorial Rust: embedded-masking (32w) &amp; three-mask (144w,
                      N=48 S1&ndash;2 / N=24 S6)
                    </td>
                    <td>ANOVA: gate mix &eta;&sup2;=0.916 / 0.908 vs deg &lt;0.001</td>
                    <td class="n">Mix dominates</td>
                    <td class="n">1.000 / 0.972</td>
                    <td class="n">F=562 / 435</td>
                  </tr>
                  <tr>
                    <td>
                      Deterministic ratio-matched padding (G_pad = 220k on 32 held-out .mpmct1)
                    </td>
                    <td>|Y| &amp; k2_frac (naive Toffoli pad leaks 0.992!)</td>
                    <td class="n">16 / 32 (chance)</td>
                    <td class="n">0.500 / 0.563</td>
                    <td class="n">0.5000</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>
        </section>

        <%!-- VIEW 2: OWF Self-Feeding Barak Simulator & 1 GiB Roofline --%>
        <section id="view-barak" class="view-pane stack" hidden aria-labelledby="page-h1">
          <div class="kpis" id="barak-kpi-tabs" role="tablist" aria-label="1 GiB batching regimes">
          </div>

          <section class="panel">
            <header>
              <div>
                <h4>Bit-normalized 1 GiB self-feeding costs vs N_bits^4 = 2^132 ceiling</h4>
                <p class="panel-sub" id="barak-selected-summary">
                  Select a batching cell above to inspect streaming passes, input size, and Theorem
                  3.6 wire-count limits at G = 2^29 gates.
                </p>
              </div>
              <span class="meta">Optimistic HBM3e / ALU floors (&lambda;=512, k=256)</span>
            </header>
            <div class="chart" id="barak-roofline-chart"></div>
          </section>

          <section class="panel">
            <header>
              <div>
                <h4>Live 5-mode OWF self-feeding prototype &amp; Sahai–Waters verifier repair</h4>
                <p class="panel-sub">
                  Left: executes GetEncA &rarr; Hom^(B) &rarr; Pack &rarr; D_&#123;K,b&#125; on
                  smeared batches (Thm 3.2 &amp; Cor 3.4). Right: tests selective SNARG soundness
                  with vs without OWF f.
                </p>
              </div>
              <span class="meta">Zero lattices · Symmetric PRF only</span>
            </header>

            <div class="split-2">
              <div>
                <div class="control-bar">
                  <div class="control-group">
                    <label for="barak-sigma">Ensemble</label>
                    <select id="barak-sigma" class="input-compact">
                      <option value="1">H^(1): Point circuit C_&#123;a,b&#125; (&sigma; = 1)</option>
                      <option value="0">H^(0): All-zero circuit Z (&sigma; = 0)</option>
                    </select>
                  </div>
                  <div class="control-group">
                    <label for="barak-batch">Gate batch B</label>
                    <select id="barak-batch" class="input-compact">
                      <option value="1">B = 1</option>
                      <option value="4">B = 4</option>
                      <option value="8" selected>B = 8</option>
                      <option value="16">B = 16</option>
                    </select>
                  </div>
                  <div class="control-group">
                    <label for="barak-slots">Smeared batch K</label>
                    <select id="barak-slots" class="input-compact">
                      <option value="1">K = 1 (single)</option>
                      <option value="4">K = 4 (3 cover)</option>
                      <option value="8" selected>K = 8 (7 cover)</option>
                    </select>
                  </div>
                </div>
                <div class="trace-list" id="barak-trace-list"></div>
              </div>

              <div class="pane-divider">
                <div class="chart-head">
                  <h5>Sahai–Waters selective SNARG verifier check</h5>
                  <span class="meta">500 punctured trials</span>
                </div>
                <div class="control-bar">
                  <div class="control-group control-group--full">
                    <label for="sw14-mode">Verifier circuit</label>
                    <select id="sw14-mode" class="input-compact input-compact--grow">
                      <option value="repaired">
                        Repaired SW14: V_k(x, &pi;) = [f(&pi;) == f(F_k(x))]
                      </option>
                      <option value="buggy">
                        Omitted OWF bug: V_k(x, &pi;) = [&pi; == F_k(x)]
                      </option>
                    </select>
                  </div>
                </div>
                <div class="trace-list" id="sw14-result-box"></div>
                <p class="panel-sub math-sw14-note">
                  Two-world VBB threshold (Thm 3.3): impossibility holds for &varepsilon; &lt;
                  (1 &minus; 2&delta;_corr &minus; 2^-k &minus; &beta;) / 2; a 0-query mixture
                  simulator reaches &Delta;_A / 2 &le; 1/2.
                </p>
              </div>
            </div>
          </section>
        </section>

        <%!-- VIEW 2B: Paper B Interactive Security-Budget & Duality Calculator --%>
        <section id="view-budget" class="view-pane stack" hidden aria-labelledby="page-h1">
          <div class="kpis">
            <div class="kpi">
              <div class="kpi-label">Self-feeding vs N^c ceiling</div>
              <div class="kpi-value" id="kpi-b-margin">2^54.2<small>bit-ops</small></div>
              <div class="delta" id="kpi-b-margin-delta">77.8 bits below N^4 = 2^132.0</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">Explicit gate capacity G_max</div>
              <div class="kpi-value" id="kpi-b-cap">156.2M<small>gates</small></div>
              <div class="delta" id="kpi-b-cap-delta">s(B) = 2.71M (1.7% G_max)</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">Lazy-sampling log_2 &epsilon;_stat</div>
              <div class="kpi-value" id="kpi-b-stat">&minus;122.4<small>bits</small></div>
              <div class="delta" id="kpi-b-stat-delta">At Q_S = N^c (&lambda;=512, k=256)</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">VGB &hArr; SIO converse Q_S</div>
              <div class="kpi-value" id="kpi-b-dual">2^41.0<small>queries</small></div>
              <div class="delta" id="kpi-b-dual-delta">Zero distinguisher runtime blowup</div>
            </div>
          </div>

          <section class="panel">
            <header>
              <div>
                <h4>
                  Self-feeding &amp; encoding-consistent resource calculator (Paper B Thms
                  3.2&ndash;3.6)
                </h4>
                <p class="panel-sub">
                  Computes exact explicit-address gate width b_gate(W) = 3&lceil;log_2 W&rceil; +
                  4, active-wire capacity G_max = &lfloor;N / b_gate(W)&rfloor;, lazy-sampling
                  &epsilon;_stat, and critical escape exponents across all five evaluator models.
                </p>
              </div>
              <span class="pill" id="budget-verdict-pill">BK-VBB refuted</span>
            </header>

            <div class="chip-row" id="budget-presets" role="group" aria-label="Paper B preset regimes">
              <button type="button" class="cut-btn" data-preset="actrev64" aria-pressed="true">
                1 GiB ActRev (B=64)
              </button>
              <button type="button" class="cut-btn" data-preset="actrev1024" aria-pressed="false">
                1 GiB ActRev (B=1,024)
              </button>
              <button type="button" class="cut-btn" data-preset="actrev2048" aria-pressed="false">
                1 GiB ActRev (B=2,048)
              </button>
              <button type="button" class="cut-btn" data-preset="dag64" aria-pressed="false">
                1 GiB 64b DAG (B=64)
              </button>
              <button type="button" class="cut-btn" data-preset="ram1" aria-pressed="false">
                1 GiB Linear RAM (&alpha;=1)
              </button>
              <button type="button" class="cut-btn" data-preset="fhe" aria-pressed="false">
                2-Call FHE (&tau;=0.35)
              </button>
              <button type="button" class="cut-btn" data-preset="hard16" aria-pressed="false">
                16 GiB Tight (c=2.25)
              </button>
            </div>

            <div class="calc-grid">
              <div class="calc-field">
                <label for="b-size-gib">Public object |Y|</label>
                <select id="b-size-gib" class="input-compact">
                  <option value="0.0625">64 MiB (N = 2^29 bits)</option>
                  <option value="0.25">256 MiB (N = 2^31 bits)</option>
                  <option value="1" selected>1 GiB (N = 2^33 bits)</option>
                  <option value="4">4 GiB (N = 2^35 bits)</option>
                  <option value="16">16 GiB (N = 2^37 bits)</option>
                  <option value="64">64 GiB (N = 2^39 bits)</option>
                </select>
              </div>

              <div class="calc-field">
                <label for="b-model">Evaluator / encoding model</label>
                <select id="b-model" class="input-compact">
                  <option value="actrev" selected>Active-Wire Rev (Thm 3.6)</option>
                  <option value="dag64">64-bit Fan-in-2 DAG (Thm 3.2)</option>
                  <option value="tm">Multi-Tape TM (Pippenger)</option>
                  <option value="ram">Word-RAM Mux (Eq. 1)</option>
                  <option value="fhe">2-Call Circuit-FHE (Thm 3.5)</option>
                </select>
              </div>

              <div class="calc-field">
                <label for="b-batch">Gate batch size B</label>
                <select id="b-batch" class="input-compact">
                  <option value="1">B = 1 (unbatched)</option>
                  <option value="4">B = 4</option>
                  <option value="16">B = 16</option>
                  <option value="64" selected>B = 64</option>
                  <option value="256">B = 256</option>
                  <option value="1024">B = 1,024</option>
                  <option value="2048">B = 2,048</option>
                  <option value="4096">B = 4,096</option>
                  <option value="16384">B = 16,384</option>
                </select>
              </div>

              <div class="calc-field">
                <label for="b-lambda">PRF / nonce security &lambda;</label>
                <select id="b-lambda" class="input-compact">
                  <option value="128">&lambda; = 128 bits</option>
                  <option value="256">&lambda; = 256 bits</option>
                  <option value="384">&lambda; = 384 bits</option>
                  <option value="512" selected>&lambda; = 512 bits</option>
                  <option value="768">&lambda; = 768 bits</option>
                  <option value="1024">&lambda; = 1,024 bits</option>
                </select>
              </div>

              <div class="calc-field">
                <label for="b-kbits">Point secret width k</label>
                <select id="b-kbits" class="input-compact">
                  <option value="128">k = 128 bits</option>
                  <option value="192">k = 192 bits</option>
                  <option value="256" selected>k = 256 bits</option>
                  <option value="384">k = 384 bits</option>
                  <option value="512">k = 512 bits</option>
                </select>
              </div>

              <div class="calc-field">
                <label for="b-exp-c">
                  Adversary exponent c <span class="stamp num" id="b-exp-c-out">c = 4.00</span>
                </label>
                <input id="b-exp-c" type="range" min="1.5" max="6.0" step="0.25" value="4.0" />
              </div>

              <div class="calc-field">
                <label for="b-alpha">
                  Evaluator exponent &alpha;
                  <span class="stamp num" id="b-alpha-out">&alpha; = 1.00</span>
                </label>
                <input id="b-alpha" type="range" min="0.5" max="2.5" step="0.05" value="1.0" />
              </div>

              <div class="calc-field">
                <label for="b-tau">
                  FHE scaling &tau; = log_N T_FHE
                  <span class="stamp num" id="b-tau-out">&tau; = 0.35</span>
                </label>
                <input id="b-tau" type="range" min="0.0" max="1.5" step="0.05" value="0.35" />
              </div>
            </div>

            <div class="split-2">
              <div>
                <div class="trace-list" id="budget-breakdown"></div>
              </div>
              <div class="pane-divider">
                <div class="chart-head">
                  <h5>Self-feeding log_2(bit-ops) across all 5 models vs N^c</h5>
                  <span class="meta" id="budget-chart-meta">Ceiling N^4 = 2^132.0</span>
                </div>
                <div class="chart" id="budget-compare-chart"></div>
                <p class="panel-sub math-chart-note" id="budget-chart-note"></p>
              </div>
            </div>
          </section>

          <section class="panel">
            <header>
              <div>
                <h4>
                  Finite BK-VGB &hArr; BK-SIO duality &amp; &sect;5 conditional security-contract
                  checker
                </h4>
                <p class="panel-sub">
                  Left: Theorem 4.1 sharp forward bound 1 &minus; &radic;(1 &minus; 2&eta;),
                  combined-potential converse query count Q_S, and Prop. 4.4 aux-input blowup
                  2d&alpha; &le; c. Right: &sect;5 conditional application contracts.
                </p>
              </div>
              <span class="meta">Paper B Thm 4.1 &middot; Prop 4.4 &middot; &sect;5</span>
            </header>

            <div class="split-equal">
              <div>
                <div class="calc-grid calc-grid-2">
                  <div class="calc-field">
                    <label for="b-logc">
                      Circuit entropy log_2 |C|
                      <span class="stamp num" id="b-logc-out">10^5 gates</span>
                    </label>
                    <select id="b-logc" class="input-compact">
                      <option value="256">256 bits (tiny class)</option>
                      <option value="4096">4,096 bits (s &approx; 256)</option>
                      <option value="65536">65,536 bits (s &approx; 3,200)</option>
                      <option value="2000000" selected>2.0M bits (Paper B s = 10^5)</option>
                      <option value="20000000">20M bits (s = 10^6)</option>
                    </select>
                  </div>
                  <div class="calc-field">
                    <label for="b-neglog-eta">
                      Discrepancy &eta; = 2^(&minus;x)
                      <span class="stamp num" id="b-neglog-eta-out">2^&minus;20</span>
                    </label>
                    <input id="b-neglog-eta" type="range" min="4" max="40" step="1" value="20" />
                  </div>
                  <div class="calc-field">
                    <label for="b-neglog-gamma">
                      Bucket slack &gamma; = 2^(&minus;x)
                      <span class="stamp num" id="b-neglog-gamma-out">2^&minus;10</span>
                    </label>
                    <input id="b-neglog-gamma" type="range" min="2" max="20" step="1" value="10" />
                  </div>
                  <div class="calc-field">
                    <label for="b-log-qs">
                      Forward VGB queries Q_S <span class="stamp num" id="b-log-qs-out">2^12</span>
                    </label>
                    <input id="b-log-qs" type="range" min="0" max="36" step="1" value="12" />
                  </div>
                  <div class="calc-field">
                    <label for="b-neglog-evgb">
                      VGB error &epsilon;_VGB
                      <span class="stamp num" id="b-neglog-evgb-out">2^&minus;64</span>
                    </label>
                    <input id="b-neglog-evgb" type="range" min="8" max="128" step="4" value="64" />
                  </div>
                  <div class="calc-field">
                    <label for="b-blowup-d">
                      iO aux-input blowup d
                      <span class="stamp num" id="b-blowup-d-out">d = 2.00</span>
                    </label>
                    <input id="b-blowup-d" type="range" min="1.0" max="4.0" step="0.25" value="2.0" />
                  </div>
                </div>
                <div class="trace-list" id="budget-duality-out"></div>
              </div>

              <div class="pane-divider">
                <div class="calc-grid calc-grid-2">
                  <div class="calc-field">
                    <label for="b-app-select">Target &sect;5 application</label>
                    <select id="b-app-select" class="input-compact">
                      <option value="pke" selected>Compact IND-CPA PKE (SW14)</option>
                      <option value="snarg_sel">Selective SNARG (SW14 + OWF f)</option>
                      <option value="snarg_adap">Adaptive SNARG (Waters&ndash;Wu 24/25)</option>
                      <option value="fhe_latch">Stateless FHE Policy Latch</option>
                      <option value="stateful">Stateful One-Time Counter / Rate Limit</option>
                    </select>
                  </div>
                  <div class="calc-field">
                    <label for="b-pq-mode">Threat model</label>
                    <select id="b-pq-mode" class="input-compact">
                      <option value="pq" selected>Post-Quantum (Shor-resistant)</option>
                      <option value="classical">Classical (JLS22 / RSW96 allowed)</option>
                    </select>
                  </div>
                  <div class="calc-field calc-field--full">
                    <label for="b-stmt-len">
                      Statement length |x| for complexity leveraging
                      <span class="stamp num" id="b-stmt-len-out">|x| = 128 bits</span>
                    </label>
                    <input id="b-stmt-len" type="range" min="16" max="256" step="8" value="128" />
                  </div>
                </div>
                <div class="trace-list" id="budget-contract-out"></div>
              </div>
            </div>
          </section>
        </section>

        <%!-- VIEW 3: Orthogonal SO3 GJK18 Tangent-Bundle & Boolean-Segre Lab --%>
        <section id="view-so3" class="view-pane stack" hidden aria-labelledby="page-h1">
          <div class="kpis">
            <div class="kpi">
              <div class="kpi-label">GJK18 §8.3 pairwise tangent</div>
              <div class="kpi-value">0<small>dim on SO_3 (vs 2 on SL_k)</small></div>
              <div class="delta">2,096 quadrics shrink dim T_w: 17 &rarr; 7</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">Global tangent-bundle Lie</div>
              <div class="kpi-value">13<small>dim (gl_1 &oplus; so_3^4)</small></div>
              <div class="delta">Adjoint MeatAxe splits 4 ideals (dim 12)</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">31-bit prime ideal audit</div>
              <div class="kpi-value">0<small>/ 2,096 residuals</small></div>
              <div class="delta">3,917 live queries @ p = 2^31 &minus; 1</div>
            </div>
            <div class="kpi">
              <div class="kpi-label">In-browser F_65537 RREF</div>
              <div class="kpi-value" id="kpi-so3-time">18.5<small>ms</small></div>
              <div class="delta">Live Segre ideal &amp; Cayley norm audit</div>
            </div>
          </div>

          <section class="panel">
            <header>
              <div>
                <h4>Live F_65537 modular tangent solver &amp; Lemma 6.6 norm-1 hybrid forging</h4>
                <p class="panel-sub">
                  Left: computes fresh mod-65537 Segre ideals, pairwise tangent intersections, and
                  Tonelli–Shanks &radic;q_norm forging residuals. Right: global Lie dimension across
                  5 regimes.
                </p>
              </div>
              <span class="meta">
                Feb 21, 2019 GJK18 audited (L=34 · Int Thm 5 · k=4 spinor · 0 residuals)
              </span>
            </header>

            <div class="split-equal">
              <div>
                <div class="trace-list" id="so3-live-trace"></div>
              </div>
              <div class="pane-divider">
                <div class="chart-head">
                  <h5>Recovered global Lie stabilizer dimension dim(g)</h5>
                  <span class="meta">Measured over F_65537 &amp; F_&#123;2^31-1&#125;</span>
                </div>
                <div class="chart" id="so3-regime-chart"></div>
              </div>
            </div>
          </section>

          <section class="panel">
            <header>
              <div>
                <h4>Balanced Boolean-Segre chains (d_vec = m^2): single-layer Stickelberger cost</h4>
                <p class="panel-sub">
                  Proposition 6.8: &lt;Fredkin, NOT&gt; &le; S_&#123;2^&#123;n-1&#125;&#125; wr S_2
                  (order 1,152 on 3w), while &lt;Fredkin, CNOT, NOT&gt; = S_8 (3w),
                  A_&#123;2^n&#125; (n &ge; 4), and S_&#123;2^&#123;n_data&#125;&#125; with 1 ancilla.
                </p>
              </div>
              <span class="meta">2^7–2^10 bit-ops per field op</span>
            </header>
            <div class="table-wrap">
              <table aria-label="Macaulay-Stickelberger scaling on Projective Boolean-Segre">
                <thead>
                  <tr>
                    <th>Ambient tensor dimension</th>
                    <th class="n">Regularity d_reg</th>
                    <th class="n">Field ops (Sym^&#123;d_reg+1&#125;)</th>
                    <th class="n">Bit-op range vs 2^132</th>
                    <th>Big-key status</th>
                  </tr>
                </thead>
                <tbody id="so3-stickelberger-tbody"></tbody>
              </table>
            </div>
          </section>
        </section>

        <%!-- VIEW 4: WebCrypto Commitment Verifier, Apps & 1 GiB Master Ledger --%>
        <section id="view-ledger" class="view-pane stack" hidden aria-labelledby="page-h1">
          <section class="panel">
            <header>
              <div>
                <h4>Procedural WebCrypto SHA-256 challenge openings</h4>
                <p class="panel-sub">
                  Single-host procedural commitments verifying preimage integrity
                  (<code>salt_hex:secret_hex</code>). Edit any preimage below to test avalanche
                  mismatch.
                </p>
              </div>
              <span class="meta" id="ledger-verify-stamp">
                3 of 3 commitments verified via browser WebCrypto
              </span>
            </header>
            <div class="commit-grid" id="ledger-commit-list"></div>
          </section>

          <section class="panel">
            <header>
              <div>
                <h4>
                  Conditional application templates (|pk| / |crs| = 1.00 GiB, JLS22 classical vs PQ
                  lattice gap)
                </h4>
                <p class="panel-sub">
                  Conditional parameter templates assuming circuits fit in 1 GiB; JLS22 gives
                  classical non-lattice iO/FHE (broken by Shor), whereas PQ FHE latches still
                  require Plain-LWE.
                </p>
              </div>
              <span class="meta">Conditional templates</span>
            </header>
            <div class="table-wrap">
              <table aria-label="Conditional application templates">
                <thead>
                  <tr>
                    <th>Conditional template</th>
                    <th>Required assumptions</th>
                    <th class="n">Payload estimate</th>
                    <th class="n">Dec / verify floor</th>
                    <th>Lattice &amp; scope status</th>
                  </tr>
                </thead>
                <tbody>
                  <tr>
                    <td>Compact IND-CPA PKE (Sahai–Waters 2014)</td>
                    <td>(N, 4)-BK-iO + PRG + PPRF</td>
                    <td class="n">|m| + 32–64 B</td>
                    <td class="n">25.6 &mu;s CPU</td>
                    <td><span class="pill pos">Non-lattice if BK-iO is</span></td>
                  </tr>
                  <tr>
                    <td>Selective SNARG (V_k = [f(&pi;) = f(F_k(x))])</td>
                    <td>(N, 4)-BK-iO + PPRF + OWF f</td>
                    <td class="n">16–32 B</td>
                    <td class="n">0.13–16.8 ms</td>
                    <td><span class="pill pos">Non-lattice (selective SNARG)</span></td>
                  </tr>
                  <tr>
                    <td>Adaptive SNARG (Waters–Wu 2024/25)</td>
                    <td>Non-uniform subexp BK-iO + subexp OWF</td>
                    <td class="n">poly(&lambda;_sub)</td>
                    <td class="n">Uninstantiated</td>
                    <td><span class="pill">Non-lattice (1 GiB fit open)</span></td>
                  </tr>
                  <tr>
                    <td>Adaptive SNARG — Size shortcut</td>
                    <td>Heuristic DBK-VBB + SPHINCS+-128s</td>
                    <td class="n">7,856 B</td>
                    <td class="n">&lt; 1 ms (pub vk)</td>
                    <td><span class="pill">Unproven heuristic only</span></td>
                  </tr>
                  <tr>
                    <td>Stateless FHE Policy Latch (Dual BK-iO / DBK-VBB)</td>
                    <td>PQ: Plain-LWE FHE (&delta;_fail &le; 2^-&lambda; or smudge) + PS19 NIZK</td>
                    <td class="n">Plain-LWE ct</td>
                    <td class="n">0.13–16.8 ms</td>
                    <td><span class="pill warn">PQ needs Plain-LWE (LM21/CSBB24)</span></td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>

          <section class="panel">
            <header>
              <div>
                <h4>Unified bit-normalized 1 GiB (N_bits = 2^33, N_bits^4 = 2^132) attack ledger</h4>
                <p class="panel-sub" id="ledger-count-label">
                  Showing 12 of 12 normalized attacks (ceiling 2^132 bit-ops)
                </p>
              </div>
              <div
                class="segmented"
                id="ledger-filter-seg"
                role="group"
                aria-label="Filter attack family"
              >
                <button type="button" data-cat="all" aria-pressed="true">All</button>
                <button type="button" data-cat="circuit" aria-pressed="false">Circuits</button>
                <button type="button" data-cat="tensor" aria-pressed="false">Tensors</button>
                <button type="button" data-cat="group" aria-pressed="false">Groups</button>
                <button type="button" data-cat="theory" aria-pressed="false">Self-feeding</button>
              </div>
            </header>
            <div class="table-wrap">
              <table aria-label="Unified 1 GiB attack ledger">
                <thead>
                  <tr>
                    <th>Attack &amp; target family</th>
                    <th>Security game broken</th>
                    <th class="n">BB base</th>
                    <th class="n">Bit-ops (vs 2^132)</th>
                    <th class="n">1 GiB floor &amp; measured anchor</th>
                  </tr>
                </thead>
                <tbody id="ledger-attacks-tbody"></tbody>
              </table>
            </div>
          </section>
        </section>
      </section>

      <script defer src="/math/assets/charts.js">
      </script>
      <script defer src="/math/assets/challenge_data.js">
      </script>
      <script defer src="/math/app.js">
      </script>
    </main>
    """
  end
end
