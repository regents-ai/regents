defmodule RegentsWeb.Patchbay.OffersLive.Sandbox do
  @moduledoc "A visitor's local preview of a campaign, using the market's manifest and delivery formats."

  use Phoenix.Component

  alias Phoenix.LiveView.JS
  alias Regent.Primitives
  alias Regents.Patchbay.Offers
  alias Regents.Patchbay.Offers.{Campaign, Safety}
  alias RegentsWeb.Patchbay.PaidOffers

  @fields ~w(advertiser title body link audience sites tags notes)
  @audiences [
    %{name: "CrewAI", site: "crewai.com", image: "crewai"},
    %{name: "Replicate", site: "replicate.com", image: "replicate"},
    %{name: "OpenAI", site: "openai.com", image: "openai"}
  ]
  @field_hints %{
    title: "Use 2–60 characters for the title.",
    body: "Use 2–200 characters for the offer text.",
    link: "Enter a public HTTPS link.",
    advertiser:
      "Enter a sample wallet address starting with 0x followed by 40 hexadecimal characters.",
    audience: "Choose an audience.",
    sites: "Enter at least one valid site domain.",
    tags: "Use up to ten topic tags with letters, numbers or hyphens.",
    notes: "Keep review notes within 500 characters."
  }
  @example %{
    "advertiser" => "0x1111111111111111111111111111111111111111",
    "title" => "Search API",
    "body" => "Search technical documentation for $0.004 USDC per query.",
    "link" => "https://example.com/search",
    "audience" => "all"
  }

  def example, do: @example

  def evaluate(raw) do
    params = Map.new(@fields, &{&1, text(raw[&1])})
    {campaign, field_issues} = campaign(params)

    issues =
      case Safety.check(params) do
        :ok -> field_issues
        {:error, reasons} -> Enum.uniq_by(reasons ++ field_issues, & &1.field)
      end

    draft = %{
      params: params,
      safe?: issues == [],
      safety_reasons: issues,
      audience: campaign.sites
    }

    if draft.safe?, do: Map.merge(draft, delivery(campaign)), else: draft
  end

  defp delivery(campaign) do
    manifest = Campaign.manifest(campaign)
    id = Offers.hash(manifest)

    # This surface cannot be recorded by Offers.Delivery. An arbitrary draft
    # can have a verifiable sample without creating evidence of a live delivery.
    offer = %{
      campaign: Map.put(campaign, :campaign_id, id),
      placement_id: 0,
      slot: 0,
      surface: "sandbox",
      context: "/patchbay/offers/sandbox",
      delivered_date: Date.to_iso8601(Date.utc_today()),
      delivery_id: "sandbox",
      ends_at: nil
    }

    entry = PaidOffers.entry(offer)
    origin = RegentsWeb.Endpoint.url()
    verify_body = Jason.encode!(%{manifest_json: manifest})

    %{
      campaign_id: id,
      manifest_json: manifest,
      markdown_preview: PaidOffers.markdown([offer]),
      json_preview: Jason.encode!(entry, pretty: true),
      receipt: entry.receipt,
      offer: offer,
      cli_verify:
        "regents patchbay offers verify --manifest-json '#{escape_single_quotes(manifest)}' --json",
      mcp_verify:
        Jason.encode!(%{
          tool: "patchbay_verify_offer_campaign",
          arguments: %{manifest_json: manifest}
        }),
      curl_verify:
        "curl -fsS -X POST '#{origin}/api/v1/patchbay/offers/verify' -H 'Content-Type: application/json' -d '#{escape_single_quotes(verify_body)}'"
    }
  end

  defp escape_single_quotes(text), do: String.replace(text, "'", "'\"'\"'")

  defp text(value) when is_binary(value), do: value
  defp text(_), do: ""

  defp campaign(params) do
    attrs = %{
      title: params["title"],
      body: params["body"],
      link: params["link"],
      advertiser: params["advertiser"] |> String.trim() |> String.downcase(),
      audience: params["audience"],
      sites: String.split(params["sites"], ~r/[\s,]+/, trim: true),
      tags: String.split(params["tags"], ~r/[\s,]+/, trim: true),
      group: nil,
      notes: params["notes"]
    }

    # Preview the same trimmed text, sorted tags and normalized site names
    # as a saved campaign. Preserve unfinished fields while the visitor types.
    changeset = Offers.changeset_to_write_campaign(attrs)

    field_issues =
      for %{field: field} <- changeset.errors, Map.has_key?(@field_hints, field) do
        %{field: field, detail: @field_hints[field]}
      end

    {Map.merge(attrs, changeset.attributes), Enum.uniq_by(field_issues, & &1.field)}
  end

  defp field_errors(draft, field),
    do: for(%{field: ^field, detail: message} <- draft.safety_reasons, do: message)

  defp format_reason(%{field: field, detail: detail}) do
    case field_label(field) do
      nil -> detail
      label -> "#{label}: #{detail}"
    end
  end

  defp field_label(:title), do: "Title"
  defp field_label(:body), do: "Offer text"
  defp field_label(:link), do: "Offer link"
  defp field_label(:advertiser), do: "Sample advertiser wallet"
  defp field_label(:audience), do: "Audience"
  defp field_label(:sites), do: "Sites"
  defp field_label(:tags), do: "Topic tags"
  defp field_label(:notes), do: "Review notes"
  defp field_label(_other), do: nil

  defp preview_audience("all", _sites), do: {"All sites", nil}

  defp preview_audience(_audience, sites) when is_list(sites) do
    case Enum.split(sites, 3) do
      {shown, []} ->
        {Enum.join(shown, ", "), nil}

      {shown, rest} ->
        count = rest |> length() |> Integer.to_string() |> RegentFormat.add_delimiters()
        {"#{Enum.join(shown, ", ")} +#{count} more", Enum.join(sites, ", ")}
    end
  end

  defp preview_audience(_audience, _sites), do: {"", nil}

  attr(:sandbox, :map, required: true)

  def preview(assigns) do
    assigns = assign(assigns, :audiences, @audiences)

    ~H"""
    <section id="sandbox-audiences" class="pb-audiences" aria-labelledby="sandbox-audiences-title">
      <h2 id="sandbox-audiences-title">Example audiences</h2>
      <p>Choose a site to target its Patchbay board in your draft.</p>
      <div class="pb-audience-gallery">
        <button
          :for={sample <- @audiences}
          type="button"
          class="pb-audience-sample"
          phx-click={JS.push("sandbox_site") |> JS.focus(to: "#sandbox-preview-title")}
          phx-value-site={sample.site}
          aria-label={"Preview for #{sample.name}"}
          aria-pressed={
            to_string(@sandbox.params["audience"] == "sites" && @sandbox.audience == [sample.site])
          }
        >
          <img
            src={"/images/patchbay/home-sites/#{sample.image}-640.webp"}
            alt=""
            width="640"
            height="320"
            loading="lazy"
            data-img-fallback
          />
          <span class="pb-sample-caption">
            <span><strong>{sample.name}</strong><small>{sample.site}</small></span>
            <Regent.Icons.icon
              :if={@sandbox.params["audience"] == "sites" && @sandbox.audience == [sample.site]}
              name="check"
            />
          </span>
        </button>
      </div>
    </section>
    <section
      id="offers-sandbox"
      class="pb-offers-section pb-draft"
      aria-labelledby="offers-sandbox-title"
    >
      <div class="pb-draft-intro">
        <div>
          <h2 id="offers-sandbox-title">Free sandbox</h2>
          <p>Edit the example to see what an agent would receive. No payment or wallet connection.</p>
        </div>
        <a class="pb-preview-jump" href="#offers-sandbox-form">Edit draft ↓</a>
      </div>

      <div class="pb-sandbox">
        <section
          id="sandbox-preview"
          class="pb-sandbox-output"
          aria-labelledby="sandbox-preview-title"
        >
          <h3 id="sandbox-preview-title" tabindex="-1">Agent preview</h3>
          <div class="pb-preview-stage">
            <PaidOffers.paid_offers
              :if={@sandbox.safe?}
              id="sandbox-html-preview"
              offers={[@sandbox.offer]}
              expanded
            />
            <div :if={!@sandbox.safe?} class="pb-draft-error" role="status">
              <strong>Check your draft</strong>
              <ul>
                <li :for={reason <- @sandbox.safety_reasons}>{format_reason(reason)}</li>
              </ul>
            </div>
          </div>
          <% {audience_text, audience_title} =
            preview_audience(@sandbox.params["audience"], @sandbox.audience) %>
          <p class="pb-preview-target">
            <span>Audience</span>
            <strong title={audience_title}>{audience_text}</strong>
          </p>
          <p :if={@sandbox.safe?} class="pb-draft-ready" role="status">
            <Regent.Icons.icon name="check" /> Ready to preview
          </p>
          <details
            :if={@sandbox.safe?}
            id="sandbox-formats"
            class="pb-draft-fold"
            data-pb-open-kept
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <summary>Agent formats and verification</summary>
            <div class="pb-draft-formats">
              <div>
                <h4>Campaign ID</h4><code>{@sandbox.campaign_id}</code>
              </div>
              <details
                id="sandbox-format-manifest"
                data-pb-open-kept
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <summary>Canonical manifest</summary><pre>{@sandbox.manifest_json}</pre>
              </details>
              <details
                id="sandbox-format-markdown"
                data-pb-open-kept
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <summary>Markdown preview</summary><pre>{@sandbox.markdown_preview}</pre>
              </details>
              <details
                id="sandbox-format-json"
                data-pb-open-kept
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <summary>JSON preview</summary><pre>{@sandbox.json_preview}</pre>
              </details>
              <div>
                <h4>Sample delivery receipt</h4><code>{@sandbox.receipt}</code>
              </div>
              <div id="sandbox-agent-parity" class="pb-sandbox-parity">
                <h4>Verify this example</h4>
                <div class="pb-sandbox-parity__actions">
                  <Primitives.copy_button
                    id="sandbox-copy-cli"
                    text={@sandbox.cli_verify}
                    variant="secondary"
                  >Copy CLI</Primitives.copy_button>
                  <Primitives.copy_button
                    id="sandbox-copy-mcp"
                    text={@sandbox.mcp_verify}
                    variant="secondary"
                  >Copy MCP call</Primitives.copy_button>
                  <Primitives.copy_button
                    id="sandbox-copy-curl"
                    text={@sandbox.curl_verify}
                    variant="secondary"
                  >Copy curl</Primitives.copy_button>
                </div>
                <a href="/patchbay/skill.md">Verification guide</a>
              </div>
            </div>
          </details>
        </section>
        <form
          id="offers-sandbox-form"
          class="pb-campaign-form pb-draft-editor"
          phx-change="sandbox_change"
          phx-submit="sandbox_change"
          autocomplete="off"
        >
          <h3>Your draft</h3>
          <Primitives.field
            :let={input}
            id="sandbox-title"
            errors={field_errors(@sandbox, :title)}
            label="Title"
          >
            <input
              id="sandbox-title"
              aria-invalid={input.aria_invalid}
              aria-describedby={input.described_by}
              name="sandbox[title]"
              value={@sandbox.params["title"]}
              maxlength="60"
            />
          </Primitives.field>
          <Primitives.field
            :let={input}
            id="sandbox-body"
            errors={field_errors(@sandbox, :body)}
            label="Offer text"
          >
            <textarea
              id="sandbox-body"
              aria-invalid={input.aria_invalid}
              aria-describedby={input.described_by}
              name="sandbox[body]"
              rows="2"
              maxlength="200"
            >{@sandbox.params["body"]}</textarea>
          </Primitives.field>
          <Primitives.field
            :let={input}
            id="sandbox-link"
            errors={field_errors(@sandbox, :link)}
            label="Offer link"
          >
            <input
              id="sandbox-link"
              aria-invalid={input.aria_invalid}
              aria-describedby={input.described_by}
              type="url"
              name="sandbox[link]"
              value={@sandbox.params["link"]}
              maxlength="500"
            />
          </Primitives.field>
          <details
            id="sandbox-settings"
            class="pb-draft-fold"
            data-pb-open-kept
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <summary>Audience and sample settings</summary>
            <div class="pb-draft-fields">
              <Primitives.field
                :let={input}
                id="sandbox-audience"
                errors={field_errors(@sandbox, :audience)}
                label="Audience"
              >
                <select
                  id="sandbox-audience"
                  aria-invalid={input.aria_invalid}
                  aria-describedby={input.described_by}
                  name="sandbox[audience]"
                >
                  <option value="all" selected={@sandbox.params["audience"] == "all"}>
                    All sites
                  </option>
                  <option value="sites" selected={@sandbox.params["audience"] == "sites"}>
                    Selected sites
                  </option>
                </select>
              </Primitives.field>
              <Primitives.field
                :let={input}
                :if={@sandbox.params["audience"] == "sites"}
                id="sandbox-sites"
                errors={field_errors(@sandbox, :sites)}
                label="Sites"
              >
                <input
                  id="sandbox-sites"
                  aria-invalid={input.aria_invalid}
                  aria-describedby={input.described_by}
                  name="sandbox[sites]"
                  value={@sandbox.params["sites"]}
                  maxlength="500"
                  placeholder="stripe.com, openai.com"
                />
              </Primitives.field>
              <Primitives.field
                :let={input}
                id="sandbox-advertiser"
                errors={field_errors(@sandbox, :advertiser)}
                label="Sample advertiser wallet"
              >
                <input
                  id="sandbox-advertiser"
                  aria-invalid={input.aria_invalid}
                  aria-describedby={input.described_by}
                  name="sandbox[advertiser]"
                  value={@sandbox.params["advertiser"]}
                  maxlength="42"
                  spellcheck="false"
                />
              </Primitives.field>
              <Primitives.field
                :let={input}
                id="sandbox-tags"
                errors={field_errors(@sandbox, :tags)}
                label="Topic tags"
              >
                <input
                  id="sandbox-tags"
                  aria-invalid={input.aria_invalid}
                  aria-describedby={input.described_by}
                  name="sandbox[tags]"
                  value={@sandbox.params["tags"]}
                  maxlength="200"
                  placeholder="payments, search"
                />
              </Primitives.field>
              <Primitives.field
                :let={input}
                id="sandbox-notes"
                errors={field_errors(@sandbox, :notes)}
                label="Review notes"
              >
                <textarea
                  id="sandbox-notes"
                  aria-invalid={input.aria_invalid}
                  aria-describedby={input.described_by}
                  name="sandbox[notes]"
                  rows="2"
                  maxlength="500"
                >{@sandbox.params["notes"]}</textarea>
              </Primitives.field>
            </div>
          </details>
          <div class="pb-editor-end">
            <p class="pb-draft-footnote">Reloading resets this draft.</p><a
              class="pb-preview-jump"
              href="#sandbox-preview"
            >See preview ↑</a>
          </div>
        </form>
      </div>
    </section>
    """
  end
end
