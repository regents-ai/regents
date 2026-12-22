defmodule RegentsWeb.Techtree.Components.SwarmVerifyPlayground do
  @moduledoc "The browser controls for Swarm Verify's local Everystate checker."
  use Phoenix.Component

  alias RegentsWeb.Techtree.SwarmVerifySpecs

  @doc "Renders the checker with its models and trace examples for offline use."
  def playground(assigns) do
    assigns = Map.put(assigns, :specs, SwarmVerifySpecs.all())

    ~H"""
    <section
      id="swarm-verify-playground"
      class="mk-section sv-playground"
      aria-labelledby="sv-title"
      phx-hook="SwarmVerifyPlayground"
      phx-update="ignore"
      data-specs={Jason.encode!(@specs)}
    >
      <header class="mk-section__head">
        <h2 id="sv-title">Verification workbench</h2>
        <p>
          Edit a model, follow a counterexample, or check a recorded trace.
          Everystate runs locally in your browser.
        </p>
      </header>
      <noscript><p>Enable JavaScript to run the checker and edit traces.</p></noscript>
      <Regent.Structure.panel class="sv-panel rg-panel__body">
        <div class="sv-tabs" role="tablist" aria-label="Verification mode">
          <button
            type="button"
            id="sv-tab-model"
            role="tab"
            aria-selected="true"
            aria-controls="sv-model"
          >
            Model Check
          </button>
          <button
            type="button"
            id="sv-tab-conform"
            role="tab"
            aria-selected="false"
            aria-controls="sv-conform"
            tabindex="-1"
          >
            Trace Conformance
          </button>
        </div>
        <div class="sv-layout">
          <div class="sv-settings">
            <label for="sv-spec">Specification</label>
            <select id="sv-spec">
              <option :for={spec <- @specs} value={spec.root}>{spec.root}</option>
            </select>
            <fieldset
              :for={{spec, i} <- Enum.with_index(@specs)}
              data-guards={spec.root}
              hidden={i != 0}
            >
              <legend>Safety guards</legend>
              <label :for={guard <- spec.guards} for={"sv-guard-#{guard.name}"} class="sv-guard">
                <input id={"sv-guard-#{guard.name}"} type="checkbox" value={guard.name} checked />
                <span><code>{guard.name}</code><small>{guard.label}</small></span>
              </label>
            </fieldset>
          </div>
          <div class="sv-workspace">
            <div id="sv-model" role="tabpanel" aria-labelledby="sv-tab-model">
              <h3>Explore every reachable state</h3>
              <p>Check the model’s invariants with the selected guards.</p>
              <button type="button" class="rg-button" data-run disabled>Run Everystate (WASM)</button>
            </div>
            <div id="sv-conform" role="tabpanel" aria-labelledby="sv-tab-conform" hidden>
              <h3>Replay an observed run</h3>
              <div class="sv-presets" role="group" aria-label="Load a trace">
                <button type="button" class="rg-button rg-button--secondary" data-preset="valid">
                  Load valid trace
                </button>
                <button type="button" class="rg-button rg-button--secondary" data-preset="bug">
                  Load planted bug
                </button>
              </div>
              <label for="sv-jsonl">Trace (JSONL)</label>
              <textarea id="sv-jsonl" rows="7" wrap="off" spellcheck="false" autocapitalize="off"></textarea>
              <button type="button" class="rg-button" data-run disabled>Check Conformance</button>
            </div>
            <details
              id="sv-source"
              class="sv-source"
              phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
            >
              <summary>Edit specification and configuration</summary>
              <label for="sv-tla">TLA+ module (.tla)</label>
              <textarea id="sv-tla" rows="12" wrap="off" spellcheck="false" autocapitalize="off">{hd(@specs).tla}</textarea>
              <label for="sv-cfg">Configuration (.cfg)</label>
              <textarea id="sv-cfg" rows="8" wrap="off" spellcheck="false" autocapitalize="off">{hd(@specs).config}</textarea>
              <div class="sv-actions">
                <button type="button" class="rg-button rg-button--secondary" id="sv-reset" disabled>
                  Reset to canonical
                </button>
                <span id="sv-edit-status" role="status">Canonical source</span>
              </div>
            </details>
          </div>
        </div>
        <div class="sv-output">
          <div class="sv-result-head">
            <h3>Result</h3>
            <span id="sv-status" role="status" aria-live="polite" aria-atomic="true"></span>
          </div>
          <dl class="sv-metrics" aria-label="Run measurements"></dl>
          <div id="sv-details"></div>
          <section id="sv-proof" aria-labelledby="sv-proof-title" hidden>
            <div class="sv-result-head">
              <h4 id="sv-proof-title">Proof draft <code>(StateMachineConformanceReport)</code></h4>
              <span id="sv-verdict"></span>
            </div>
            <dl class="sv-hashes">
              <div>
                <dt>Module SHA-256</dt><dd><code data-hash="tla"></code></dd>
              </div>
              <div>
                <dt>Config SHA-256</dt><dd><code data-hash="cfg"></code></dd>
              </div>
            </dl>
            <div class="sv-actions">
              <button type="button" class="rg-button rg-button--secondary" id="sv-copy">Copy JSON</button>
              <button type="button" class="rg-button rg-button--secondary" id="sv-download">Download .json</button>
              <span id="sv-export-status" role="status"></span>
            </div>
            <section class="sv-cli" aria-labelledby="sv-cli-title">
              <div class="sv-actions">
                <h5 id="sv-cli-title">Sign &amp; submit with CLI</h5>
                <button type="button" class="rg-button rg-button--secondary" id="sv-copy-cli">Copy CLI</button>
                <span id="sv-cli-status" role="status"></span>
              </div>
              <p>Download the draft, then run this command in its directory.</p>
              <code
                :for={{spec, index} <- Enum.with_index(@specs)}
                data-cli-for={spec.root}
                hidden={index != 0}
              >{cli_command(spec.root)}</code>
            </section>
            <a href="/techtree/formal">Browse signed post-quantum proofs in Techtree Formal →</a>
          </section>
        </div>
      </Regent.Structure.panel>
    </section>
    """
  end

  defp cli_command(spec) when is_binary(spec) do
    unless Regex.match?(~r/\A[A-Za-z0-9_-]+\z/, spec),
      do: raise(ArgumentError, "invalid Swarm Verify spec identifier: #{inspect(spec)}")

    "regents techtree formal sign #{spec}-everystate-draft.json --out #{spec}.proof.json && " <>
      "regents techtree formal submit --file #{spec}.proof.json"
  end
end
