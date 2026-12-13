defmodule RegentsWeb.Techtree.ChangelogLive do
  @moduledoc "Techtree's release notes, compiled from its committed changelog."
  use RegentsWeb, :live_view

  import Phoenix.HTML, only: [raw: 1]

  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.{BreakUiFixtures, CoreComponents, Format, Layouts}

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  @page_size 25

  @external_resource Application.app_dir(:regents, "priv/techtree/changelog.md")
  @html @external_resource
        |> File.read!()
        |> String.replace_prefix("# Changelog\n", "")
        |> RegentBlog.markdown()
        |> elem(0)

  @impl true
  def mount(params, _session, socket) do
    html =
      if BreakUi.enabled?() do
        case BreakUi.mode(params) do
          :demo -> @html
          mode -> BreakUiFixtures.changelog_assigns(mode).changelog_html
        end
      else
        @html
      end

    sanitized = sanitize_html(html)
    sections = split_sections(sanitized)

    {:ok,
     assign(socket,
       page_title: "Changelog",
       changelog_html: sanitized,
       changelog_sections: sections,
       changelog_page: 1
     )}
  end

  @impl true
  def handle_event("changelog_page", %{"page" => page}, socket) do
    {:noreply, assign(socket, :changelog_page, Format.parse_page(page))}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp sanitize_html(html) when is_binary(html) do
    trimmed = String.trim(html)

    if trimmed == "" do
      ""
    else
      case Floki.parse_fragment(trimmed) do
        {:ok, tree} ->
          tree
          |> Floki.traverse_and_update(&sanitize_node/1)
          |> Floki.raw_html()

        _ ->
          trimmed
      end
    end
  end

  defp sanitize_html(_), do: ""

  defp sanitize_node({"img", attrs, _children}) do
    src =
      attrs
      |> Enum.find_value(fn
        {"src", value} when is_binary(value) -> String.trim(value)
        _ -> nil
      end)

    if is_binary(src) and src != "" do
      {"img", ensure_img_fallback_attr(attrs), []}
    else
      nil
    end
  end

  defp sanitize_node(node), do: node

  defp ensure_img_fallback_attr(attrs) do
    if Enum.any?(attrs, fn {k, _} -> k == "data-img-fallback" end),
      do: attrs,
      else: attrs ++ [{"data-img-fallback", "hide"}]
  end

  defp split_sections(""), do: []

  defp split_sections(html) do
    Regex.split(~r/(?=<h2\b)/i, html, trim: true)
    |> Enum.reject(&(String.trim(&1) == ""))
  end

  @impl true
  # @html is rendered from the committed changelog at compile time, never request data.
  # sobelow_skip ["XSS.Raw"]
  def render(assigns) do
    sections = Map.get(assigns, :changelog_sections) || split_sections(assigns.changelog_html)
    pagination = Format.paginate(sections, Map.get(assigns, :changelog_page, 1), @page_size)
    visible_html = Enum.join(pagination.items, "\n")

    assigns =
      assign(assigns,
        changelog_pagination: pagination,
        visible_changelog_html: visible_html
      )

    ~H"""
    <Layouts.page wide flush>
      <.opening
        eyebrow="News"
        title="Changelog"
        line="What changed, what you can use, and what comes next."
        shape={5}
        icon="newspaper"
      >
        <:actions>
          <.link navigate={~p"/techtree/docs/install"} class="rg-button rg-button--primary">
            Install
          </.link>
        </:actions>
      </.opening>
      <section class="mk-section">
        <p :if={@visible_changelog_html == ""} id="changelog-empty" class="empty-state" role="status">
          No release notes have been published yet.
        </p>
        <article
          :if={@visible_changelog_html != ""}
          id="changelog"
          class="rg-blog__prose"
          aria-label="Release history"
        >
          {raw(@visible_changelog_html)}
        </article>
        <CoreComponents.pager
          id="changelog-pager"
          pagination={@changelog_pagination}
          event="changelog_page"
          noun="releases"
        />
      </section>
    </Layouts.page>
    """
  end
end
