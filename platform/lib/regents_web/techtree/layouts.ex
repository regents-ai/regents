defmodule RegentsWeb.Techtree.Layouts do
  @moduledoc "Techtree's shared navigation, page and footer."

  use RegentsWeb, :html

  alias Regents.Account.AccessContext.AccountControl
  alias Regents.Techtree.{Architecture, PartnerBriefs}
  alias RegentsWeb.Components.Shell
  alias RegentsWeb.Techtree.AgentGuides
  alias RegentsWeb.Techtree.Components.BookCall
  alias RegentsWeb.Techtree.DocsGuides
  alias RegentsWeb.Techtree.FrontierExchange
  alias RegentsWeb.Techtree.ProceduresPaper
  alias RegentsWeb.Techtree.Services
  alias RegentsWeb.Techtree.SiteMenu

  attr :current_path, :string, required: true
  attr :account_control, AccountControl, required: true
  attr :inner_content, :any, required: true

  @doc """
  The skip link, shared navigation and Techtree page.
  """
  def app(assigns) do
    ~H"""
    <a class="skip-link" href="#main-content">
      Skip to main content
    </a>
    <Shell.site_bar
      product="techtree"
      account_control={@account_control}
      current_path={@current_path}
      sidebar_section={
        if String.starts_with?(@current_path, "/techtree/train/"), do: "/techtree/results"
      }
      sidebar_guides={guide_navigation(@current_path)}
    >
      <:workspace_actions><BookCall.book_call /></:workspace_actions>
    </Shell.site_bar>
    <Regent.Structure.frame class="techtree-frame">
      {@inner_content}
      <.product_links />
    </Regent.Structure.frame>
    """
  end

  @doc """
  Each live page's address, for the selected navigation link, and its
  description, for the root document's head, as the router hands it over.
  """
  def on_mount(:description, _params, _session, socket) do
    {:cont,
     Phoenix.LiveView.attach_hook(socket, :techtree_description, :handle_params, fn _params,
                                                                                    uri,
                                                                                    socket ->
       path = URI.parse(uri).path
       {:cont, assign(socket, page_description: description(path))}
     end)}
  end

  @doc """
  Wrap one page.
  """
  attr(:wide, :boolean, default: false, doc: "give the page the wider measure")
  attr(:flush, :boolean, default: false, doc: "let a page own its vertical rhythm")
  slot(:inner_block, required: true)

  def page(assigns) do
    ~H"""
    <Regent.Structure.row rail={false}>
      <main id="main-content" class={["page", @wide && "page--wide", @flush && "page--flush"]}>
        {render_slot(@inner_block)}
      </main>
    </Regent.Structure.row>
    """
  end

  defp guide_navigation(path) when is_binary(path) do
    if path == "/techtree/docs" or String.starts_with?(path, "/techtree/docs/") do
      groups =
        for {name, guides} <- DocsGuides.groups() do
          {name, Enum.map(guides, &{&1.title, ~p"/techtree/docs/#{&1.slug}"})}
        end

      %{
        title: "Techtree Docs",
        groups: [{"Techtree", [{"All guides", "/techtree/docs"}]} | groups]
      }
    end
  end

  @doc "The search description of the Techtree page at `path`."
  @spec description(String.t()) :: String.t()
  def description("/techtree/pricing"),
    do: "Compare Techtree’s free local tools, Skills promotion and managed Factory projects."

  def description("/techtree/results"),
    do: "Browse published Results: the same agent on the same tasks, with and without a Skill."

  def description("/techtree/audit"),
    do:
      "Public 3-tier Adoption Gate audit of popular skills.sh Skills across Frontier, Cloak, and Mobile models."

  def description("/techtree/results/" <> _digest),
    do: "Inspect one published Techtree Result and its task-level evidence."

  def description("/techtree/climbs/" <> _slug),
    do: "Inspect the fixed task contract for a published Techtree Climb."

  def description("/techtree/services/security/sample-report"),
    do:
      "A sample security review: one validated finding on the Agent Wallet Bench, fixed, verified and released."

  def description("/techtree/services/" <> _service = path) do
    %{promise: promise} =
      Enum.find(Services.all() ++ Services.others(), &(Services.path(&1.id) == path))

    promise
  end

  def description("/techtree/formal"),
    do:
      "Techtree Formal: what formal verification proves and what it doesn't, recent advances with their sources, and how to send code to be proved."

  def description("/techtree/building-on-primeintellect"),
    do: PartnerBriefs.fetch!(:primeintellect).description

  def description("/techtree/building-on-nvidia"),
    do: PartnerBriefs.fetch!(:nvidia).description

  def description("/techtree/procedures"),
    do: ProceduresPaper.description()

  def description("/techtree/architecture"),
    do: Architecture.description()

  def description("/techtree/environments"),
    do: FrontierExchange.description()

  def description("/techtree/environments/" <> id),
    do: FrontierExchange.pack_description(id)

  def description("/techtree/failures"),
    do:
      "Techtree Agent Failure Library and AST-audited Python detectors across Scale AI's 53-leaf taxonomy, powered by pinned NVIDIA AutoFA."

  def description("/techtree/changelog"),
    do: "Techtree release notes: new features, fixes, and the limits of each release."

  def description("/techtree/about"),
    do: "Who runs Techtree, the experience behind it, and how to work with us."

  def description("/techtree/privacy"),
    do: "What Techtree keeps about visitors and signed-in accounts, and why."

  def description("/techtree/terms"),
    do: "Terms of use governing Techtree services, published results, and benchmarks."

  def description("/techtree/blog" <> _rest),
    do: "Findings and notes from Techtree's evaluations and Agent Wallet Bench runs."

  def description("/techtree/agents" <> _rest = path), do: AgentGuides.description(path)

  def description("/techtree/train/" <> _slug),
    do:
      "A public Skill against the revision chosen to improve it, on a final test: attempts solved, the verdict, every case, the method and the tools."

  def description("/techtree/docs"),
    do: "Run Techtree locally, check and publish a Result, and connect an agent."

  def description("/techtree/docs/" <> slug) do
    case DocsGuides.fetch(slug) do
      {:ok, guide} -> guide.summary
      :error -> raise RegentsWeb.NotFoundError, "there is no Docs guide by that name"
    end
  end

  # The Wallet Bench and each test's page carry the home page's, as on techtree.sh.
  def description("/techtree/wallet-bench" <> _test), do: description("/techtree")

  # The account's Orders and Projects carry the home page's, as techtree.sh's account pages do.
  def description("/techtree/account/orders" <> _order), do: description("/techtree")
  def description("/techtree/account/projects" <> _project), do: description("/techtree")

  def description("/techtree/skill-check"),
    do:
      "One Skill Check result: the same tasks without the Skill and with it, scored task by task, from the example or a result file kept on GitHub."

  def description("/techtree/track/" <> _id),
    do:
      "Live pipeline progress, search plateau curve, and verified Skill Uplift package tracking."

  def description(path)
      when path in ["/techtree", "/techtree/app", "/techtree/examples/tdd"],
      do:
        "Custom Skills, evaluations, training environments, and open-weight models, built around your workflows, with results you can measure."

  def description("/techtree/watchdog"),
    do: "Verify ownership of sites you own and manage monitored addresses for Techtree Security."

  @doc "The site footer and this product's destinations."
  def product_links(assigns) do
    assigns = assign(assigns, :columns, SiteMenu.footer())

    ~H"""
    <RegentsWeb.Components.SiteFooter.footer product="techtree">
      <:directory>
        <nav class="regent-footer__columns" aria-label="Techtree">
          <div :for={column <- @columns} class="regent-footer__column">
            <p id={"footer-#{column.id}"} class="regent-footer__title">{column.title}</p>
            <ul aria-labelledby={"footer-#{column.id}"}>
              <li :for={page <- column.pages}>
                <% external? = String.starts_with?(page.href, "https://") %>
                <a
                  href={page.href}
                  target={external? && "_blank"}
                  rel={external? && "noopener noreferrer"}
                >
                  {page.name}
                </a>
              </li>
            </ul>
          </div>
        </nav>
      </:directory>
    </RegentsWeb.Components.SiteFooter.footer>
    """
  end
end
