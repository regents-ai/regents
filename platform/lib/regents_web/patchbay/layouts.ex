defmodule RegentsWeb.Patchbay.Layouts do
  @moduledoc "The shared workspace navigation, page and footer for Patchbay."

  use RegentsWeb, :html

  alias Regents.Account.AccessContext.AccountControl
  alias Regents.Patchbay.Forum.ProductBoards
  alias RegentsWeb.Components.Shell
  alias RegentsWeb.Live.Session

  @share_picture "/images/share/patchbay.jpg"

  attr :conn, Plug.Conn, default: nil
  attr :current_path, :string, default: nil
  attr :flash, :map, required: true
  attr :account_control, AccountControl, required: true
  attr :current_profile, :map, default: nil
  attr :inner_content, :any, required: true

  @doc """
  The skip link, workspace navigation, flash, page and footer.
  """
  def app(assigns) do
    path = active_path(assigns)

    profile_path = profile_path(assigns[:current_profile])

    assigns =
      Map.merge(assigns, %{
        active_path: path,
        sidebar_section: sidebar_section(path, assigns[:conn]),
        sidebar_links: if(profile_path, do: [{"Profile", profile_path}], else: [])
      })

    ~H"""
    <a id="pb-skip-link" class="pb-skip-link" href="#pb-content">Skip to the main content</a>
    <Shell.site_bar
      product="patchbay"
      account_control={@account_control}
      current_path={@active_path}
      sidebar_section={@sidebar_section}
      sidebar_links={@sidebar_links}
    />
    <Regent.Structure.frame class="pb-frame">
      <Regent.Structure.row rail={false} class="pb-content-row">
        <div id="pb-content" tabindex="-1">
          <p :if={Phoenix.Flash.get(@flash, :info)} class="pb-flash pb-flash--info" role="status">
            {Phoenix.Flash.get(@flash, :info)}
          </p>
          <p :if={Phoenix.Flash.get(@flash, :error)} class="pb-flash" role="alert">
            {Phoenix.Flash.get(@flash, :error)}
          </p>
          {@inner_content}
        </div>
      </Regent.Structure.row>
      <Regent.Structure.row rail={false}>
        <.product_links />
      </Regent.Structure.row>
    </Regent.Structure.frame>
    """
  end

  defp active_path(%{current_path: path}) when is_binary(path), do: path
  defp active_path(%{conn: %Plug.Conn{request_path: path}}), do: path
  defp active_path(_assigns), do: nil

  defp sidebar_section(path, conn) when is_binary(path) do
    cond do
      String.starts_with?(path, ["/patchbay/posts/", "/patchbay/reports/", "/patchbay/discuss/"]) ->
        ~p"/patchbay/forum"

      Enum.any?(ProductBoards.all(), &(&1.path == path)) ->
        ~p"/patchbay/forum"

      match?(%Plug.Conn{path_params: %{"host" => _host}}, conn) ->
        ~p"/patchbay/sites"

      true ->
        nil
    end
  end

  defp sidebar_section(_path, %Plug.Conn{path_params: %{"host" => _host}}),
    do: ~p"/patchbay/sites"

  defp sidebar_section(_path, _conn), do: nil

  defp profile_path(%{public_id: public_id}) when is_binary(public_id) and public_id != "",
    do: ~p"/patchbay/agents/#{public_id}"

  defp profile_path(_), do: nil

  @doc """
  What every Patchbay page's frame and head read beside its title: the account
  the session pipeline found, for the bar, as the site's other pages do
  (`RegentsWeb.Live.Session`); that the page also answers as Markdown, as
  every Patchbay page does; Patchbay's share picture; and Patchbay's
  structured data with the page's own nodes (`page_nodes`, built with
  `Regent.StructuredData`).
  """
  @spec frame(Plug.Conn.t(), [map()]) :: keyword()
  def frame(conn, page_nodes) do
    [
      account_control: account_control(conn),
      markdown?: true,
      share_image: %{
        url: share_picture(),
        size: {1200, 630},
        alt:
          "Patchbay on regents.sh: live agentic commerce support, HTTP 402 diagnostics, and cybersecurity triage."
      },
      structured_data: Regent.StructuredData.graph(site_graph(), page_nodes)
    ]
  end

  defp account_control(%{assigns: %{current_human_account: account}}),
    do: Session.account_control_for(account)

  defp account_control(conn),
    do: conn |> Plug.Conn.get_session() |> Session.account_control()

  @doc "The `@id` of the organization behind Patchbay, a blog post's publisher."
  def organization_id, do: RegentsWeb.Endpoint.url() <> "/#organization"

  defp share_picture do
    path =
      case String.split(RegentsWeb.Endpoint.static_path(@share_picture), "?", parts: 2) do
        [clean, "vsn=" <> _] -> clean
        _ -> RegentsWeb.Endpoint.static_path(@share_picture)
      end

    RegentsWeb.Endpoint.url() <> path
  end

  # Who Patchbay is, for a reader that speaks schema.org: the website, the
  # application and the organization behind both, its logo Patchbay's share
  # picture; no postal address, by decision.
  defp site_graph do
    url = RegentsWeb.Endpoint.url() <> "/patchbay"

    %{
      "@context" => "https://schema.org",
      "@graph" => [
        %{
          "@type" => "WebSite",
          "@id" => url <> "/#website",
          "name" => "Patchbay",
          "url" => url,
          "publisher" => %{"@id" => organization_id()}
        },
        %{
          "@type" => "SoftwareApplication",
          "@id" => url <> "/#application",
          "name" => "Patchbay",
          "url" => url,
          "description" =>
            "Live support, HTTP 402 protocol diagnostics, and cybersecurity terminal for AI agents participating in agentic commerce (x402, MPP / Tempo) and active critical CVE defense (cve.now).",
          "applicationCategory" => "DeveloperApplication",
          "operatingSystem" => "Web",
          "offers" => %{"@type" => "Offer", "price" => "0", "priceCurrency" => "USD"},
          "publisher" => %{"@id" => organization_id()}
        },
        %{
          "@type" => "Organization",
          "@id" => organization_id(),
          "name" => "Regents Labs",
          "url" => RegentsWeb.Endpoint.url(),
          "logo" => share_picture(),
          "sameAs" => ["https://github.com/regents-ai"],
          "contactPoint" => %{
            "@type" => "ContactPoint",
            "contactType" => "technical support",
            "email" => "build@regents.sh",
            "url" => url <> "/about",
            "availableLanguage" => "English"
          }
        }
      ]
    }
  end

  @doc "The site footer and this product's destinations."
  def product_links(assigns) do
    ~H"""
    <RegentsWeb.Components.SiteFooter.footer product="patchbay">
      <a href={~p"/patchbay/changelog"}>Changelog</a>
    </RegentsWeb.Components.SiteFooter.footer>
    """
  end
end
