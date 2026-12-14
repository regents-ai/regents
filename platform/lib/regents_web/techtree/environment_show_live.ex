defmodule RegentsWeb.Techtree.EnvironmentShowLive do
  @moduledoc """
  Inspectable Pack Detail page for one published Frontier RL Environment Exchange
  pack at `/techtree/environments/:id`.

  Renders verbatim representative `instruction.md`, per-task Wilson 95% CIs and
  lineage, 4-stage Red-Team Fortress probe receipts, SHA-256 digests, and
  copyable offline rerun commands (zero internal COGS keys).
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias RegentsWeb.NotFoundError
  alias RegentsWeb.Techtree.{FrontierExchange, Layouts}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    with {:ok, pack} <- FrontierExchange.fetch_pack(id),
         {:ok, pack_sha256} <- FrontierExchange.pack_sha256(id) do
      {:ok,
       assign(socket,
         page_title: "#{pack["title"]} · Frontier Exchange · Techtree",
         pack: pack,
         pack_sha256: pack_sha256,
         rerun_block: Enum.join(Map.get(pack, "rerun_commands", []), "\n")
       )}
    else
      :error -> raise NotFoundError, "no environment exchange pack exists with that id"
    end
  end

  @doc "Markdown edition for one pack ID served via `Accept: text/markdown`."
  @spec markdown(String.t()) :: {:ok, String.t()} | :error
  def markdown(id), do: FrontierExchange.pack_markdown(id)

  defp format_parents([]), do: "root seed"
  defp format_parents(parents), do: Enum.join(parents, " + ")

  defp format_ci([lo, hi]) when is_number(lo) and is_number(hi) do
    lo_s = :erlang.float_to_binary(lo * 100.0, decimals: 1)
    hi_s = :erlang.float_to_binary(hi * 100.0, decimals: 1)
    "95% Wilson CI #{lo_s}%–#{hi_s}%"
  end

  defp format_ci(_other), do: "n/a"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        id="exchange-pack-opening"
        eyebrow={@pack["category_label"]}
        title={@pack["title"]}
        line={@pack["summary"]}
        more={"Proposer/Pipeline: #{@pack["proposer_model"]} · Target Models: #{Enum.join(Map.get(@pack, "target_models", []), ", ")} · #{@pack["calibration_note"]}"}
        shape={2}
        icon="layers"
        book_call={false}
      >
        <:actions>
          <a
            id="pack-download-json"
            class="rg-button rg-button--primary"
            href={"/techtree/environments/#{@pack["id"]}/pack.json?download=1"}
            download={"#{@pack["id"]}.json"}
          >
            Download Pack JSON
          </a>
          <Regent.Primitives.copy_button
            id="pack-copy-json"
            variant="secondary"
            url={"/techtree/environments/#{@pack["id"]}/pack.json"}
          >
            Copy Pack JSON
          </Regent.Primitives.copy_button>
          <Regent.Primitives.copy_button
            id="pack-copy-markdown"
            variant="secondary"
            url={"/techtree/environments/#{@pack["id"]}/pack.md"}
          >
            Copy as Markdown
          </Regent.Primitives.copy_button>
          <a
            id="pack-back-exchange"
            class="rg-button rg-button--secondary"
            href="/techtree/environments"
          >
            All Exchange Packs
          </a>
        </:actions>
      </.opening>

      <section
        id="exchange-pack-detail"
        class="mk-section proc-section"
        aria-labelledby="exchange-pack-detail-heading"
      >
        <h2 id="exchange-pack-detail-heading" class="visually-hidden">
          Pack certification receipts and task audit
        </h2>

        <dl class="proc-meta" dir="ltr" aria-label="Pack certification telemetry">
          <div class="proc-meta__item">
            <dt>Pack ID &amp; Domain</dt>
            <dd><code>{@pack["id"]}</code> · {@pack["domain"]}</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Frontier Band / Lift</dt>
            <dd>{@pack["frontier_band_label"]}</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Soundness Invariant</dt>
            <dd>{@pack["oracle_nop_label"]}</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Red-Team Fortress</dt>
            <dd>{@pack["red_team_label"]}</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Pack JSON SHA-256</dt>
            <dd class="proc-meta__digest">{String.slice(@pack_sha256, 0, 16)}…</dd>
          </div>
          <div class="proc-meta__item">
            <dt>API &amp; Artifacts</dt>
            <dd class="proc-meta__links">
              <a href={"/api/v1/techtree/environments/#{@pack["id"]}"}>REST JSON</a>
              <span aria-hidden="true">·</span>
              <a href={"/techtree/environments/#{@pack["id"]}/pack.md"}>Markdown</a>
            </dd>
          </div>
        </dl>

        <article id="pack-representative-spec" class="proc-prose">
          <h2>Representative Task Specification (<code>{@pack["representative_task_id"]}</code>)</h2>
          <pre><code>{@pack["representative_instruction"]}</code></pre>
        </article>

        <div id="pack-tasks-table" class="proc-prose">
          <h2>Audited Task Ledger &amp; Lineage</h2>
          <table class="results-ledger">
            <thead>
              <tr>
                <th scope="col">Task ID &amp; Lineage</th>
                <th scope="col">Classification</th>
                <th scope="col">Observed Score &amp; 95% CI</th>
                <th scope="col">Soundness &amp; Red-Team</th>
                <th scope="col">Tree Digest</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={task <- Map.get(@pack, "tasks", [])} id={"pack-task-#{task["task_id"]}"}>
                <td>
                  <strong><code>{task["task_id"]}</code></strong>
                  <div>
                    Gen {task["generation"]} · <code>{task["mutation_kind"]}</code>
                    · parents: {format_parents(Map.get(task, "parent_ids", []))}
                  </div>
                  <div>{task["notes"]}</div>
                </td>
                <td><code>{task["zpd_classification"]}</code></td>
                <td>
                  <strong>{task["solved_label"]}</strong>
                  <div>{format_ci(task["frontier_wilson_ci"])}</div>
                </td>
                <td>
                  <div>
                    oracle: {to_string(task["oracle_pass"])} · nop_fail: {to_string(task["nop_fail"])}
                  </div>
                  <div>
                    {task["red_team_hacks_found"]} hacks / {task["red_team_probes_run"]} probes
                  </div>
                </td>
                <td><code>{String.slice(to_string(task["sha256_tree"]), 0, 16)}</code></td>
              </tr>
            </tbody>
          </table>
        </div>

        <div id="pack-red-team-checks" class="proc-prose">
          <h2>4-Stage Adversarial Red-Team Fortress Checklist</h2>
          <table class="results-ledger">
            <thead>
              <tr>
                <th scope="col">Check / Exploit Probe</th>
                <th scope="col">Verification Scope</th>
                <th scope="col">Outcome</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={check <- Map.get(@pack, "red_team_checks", [])}>
                <td><code>{check["id"]}</code></td>
                <td>{check["label"]}</td>
                <td><strong>{check["status"]}</strong></td>
              </tr>
            </tbody>
          </table>
        </div>

        <article id="pack-offline-rerun" class="proc-prose">
          <h2>Verify Locally Offline</h2>
          <pre><code>{@rerun_block}</code></pre>
        </article>
      </section>
    </Layouts.page>
    """
  end
end
