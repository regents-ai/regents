defmodule RegentsWeb.Siwa.ConsoleLive do
  @moduledoc """
  The SIWA pages, where a person runs their company's agent sign-in: Overview
  (`/siwa/console`), Sites (`/siwa/sites`), one site with its proof and keys
  (`/siwa/sites/:site_id`), Billing (`/siwa/billing`) and Settings
  (`/siwa/settings`). All of it is read from the sign-in service's control API
  (`Regents.SiwaControl`) each time; this site keeps none of it. A person
  with no company names it first, then lands on Sites.

  Overview shows the company's billing period from the account read: its dates,
  the agents counted against those included, the fee so far and the cap, which
  the person sets, changes or removes there. With no period running it says
  billing hasn't started, with a link to Billing. Once one runs, a second read
  lists the period's agents, newest first, into a stream, a page at a time by the
  service's cursor, so the page keeps none of the rows.

  Billing shows the company's plan from the same account read, in exactly one
  state (`plan/1`): billing off at SIWA, an internal company SIWA doesn't bill,
  no subscription running (the price and Subscribe), or one running (its status,
  Manage and the invoices, listed as the agents are). Subscribe and Manage ask the
  service for a Stripe page that sends the person back to this page, and send the
  browser there. Back from Stripe, the page reads the account again as it does on
  any visit; a subscription Stripe hasn't told SIWA about yet shows Subscribe until
  the person reloads. A billing route that says billing is off is what the account
  would say now, so the page shows billing off.

  Sites' New site form asks for a name, one https address and a handle (the
  service's `audience`), and makes a production site. The handle is made from
  the name in the `draft` event and follows it until the person changes the
  handle (`follow/2`). Its Practice site link turns the same form into one for a
  sandbox site, which the page calls a practice site: an http://localhost
  address on the person's own computer, which their agent reaches by its handle.
  A practice site's page shows that request as a command to copy.

  A production site takes agents only once the company has proven its origins
  are its own: its Proof section shows the site's token, which is public, and
  the address of the file each origin publishes it in, and Check asks the
  service to read them. The answer is the site after the check, proven or with
  why the first origin failed. A sandbox site needs no proof and has no Proof
  section.

  The service is asked with the control token this browser's sign-in traded for
  (`RegentsWeb.SiwaSessionController`), which only this machine holds
  (`Regents.SiwaControl.Tokens`). When there is none, or the service says it
  has ended, the page asks the browser's sign-in to trade again (the
  `SiwaControl` hook) and runs what was waiting once it has. Each read and each
  change is tried again once after a trade; one that still finds no token says
  to sign in again. A trade refused for too many tries shows Busy, and one SIWA
  can't make shows Unavailable; neither is tried again until the person asks.

  A new site key goes from the service's answer straight to the browser, into
  its box on the page, and is never kept in the page's state, so no later
  render, log or crash report holds it.

  The shell passes `lease` (its `session_lease`), `account`, `signed_out_reason`,
  `page` (its live action) and `site_id`.
  """
  use RegentsWeb, :live_component

  import RegentsWeb.Components.PageHead, only: [page_head: 1]

  alias Phoenix.LiveView.JS
  alias Regent.Icons
  alias Regent.Primitives, as: P
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.PublicIdentity
  alias Regents.SiwaControl
  alias Regents.SiwaControl.{Refusal, Secret, Tokens}
  alias RegentsWeb.Live.Session
  alias RegentsWeb.{Motion, Read}
  alias RegentsWeb.Siwa.BreakUiFixtures

  @reads [:company, :sites, :site, :agents, :more_agents, :invoices, :more_invoices]
  @forms ~w(company site details cap block)
  @fields %{
    "company" => ~w(name),
    "site" => ~w(name audience origins),
    "details" => ~w(name origins),
    "block" => ~w(kind value reason)
  }

  # The service's bounds for a cap, in cents: $0 caps at the free tier, up to
  # the largest amount the service keeps.
  @least_cap 0
  @most_cap 2_147_483_647
  @dollars ~r/\A[0-9]+(\.[0-9]{1,2})?\z/

  # SIWA Price v2: first 500 active agents per period are free ($0) with a card
  # on file, and each active agent after adds 4.9 cents ($0.049).
  @included_agents 500
  @agent_cents Decimal.new("4.9")

  # The subscription statuses that keep a company's production sites taking agents.
  @running ~w(active trialing past_due)

  # An agent is a wallet on one of the chains SIWA signs agents in on.
  @subject ~r/\Aeip155:(1|8453):(0x[0-9a-f]{40})\z/
  @chains %{"1" => {"ethereum", "Ethereum"}, "8453" => {"base", "Base"}}
  # The page's word for each field the service names in a refusal. The service
  # gives its reasons for origins as for a list, so they read after "Addresses".
  @labels %{
    "name" => "Name",
    "audience" => "Handle",
    "origins" => "Addresses",
    "kind" => "Type",
    "value" => "Identifier",
    "reason" => "Reason"
  }

  # The site's own words for the refusals a person can meet here; any other is
  # shown in the service's words.
  @refusals %{
    "site_not_found" => "This site doesn't exist, or it was archived.",
    "site_key_not_found" => "This key doesn't exist. Reload the page to see the site's keys.",
    "site_key_limit" => "A site can have 5 keys in use. Revoke one, then make another.",
    "blocked_agent_not_found" => "That block entry was already removed.",
    "customer_not_found" => "Your company isn't set up yet. Reload the page to name it.",
    "rate_limited" => "Too many tries in a short time. Wait a moment, then try again.",
    "subscription_exists" => "Your company already subscribes. Reload the page to manage it.",
    "billing_not_needed" => "Your company isn't billed.",
    "billing_not_started" => "Your company hasn't subscribed yet. Reload the page to subscribe.",
    "billing_provider_failed" => "Stripe didn't answer, so try again in a moment."
  }

  @unavailable "SIWA isn't available right now. Try again later."

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&assign(&1, :account, &2))
     |> assign(owner: nil, company: %Read{}, sites: %Read{}, site: %Read{})
     |> assign(agents: %Read{}, more_agents: %Read{}, invoices: %Read{}, more_invoices: %Read{})
     |> stream_configure(:agents, dom_id: &"siwa-agent-#{&1.chain}-#{&1.address}")
     |> stream_configure(:invoices, dom_id: &"siwa-invoice-#{&1.id}")
     |> fresh()}
  end

  # A page for another account, another tab or another site starts afresh; the
  # company already read for the same account is kept.
  @impl true
  def update(assigns, socket) do
    socket = assign(socket, assigns)
    mode = socket.assigns[:break_ui_mode]

    if BreakUiFixtures.active?(mode) do
      {:ok, apply_break_ui(socket, mode)}
    else
      owner = owner(socket.assigns)

      if owner == socket.assigns.owner,
        do: {:ok, socket},
        else: {:ok, socket |> assign(owner: owner) |> fresh() |> begin()}
    end
  end

  defp apply_break_ui(socket, mode) do
    account = socket.assigns.account || BreakUiFixtures.dev_account(mode)
    page = socket.assigns.page
    site_id = socket.assigns.site_id || "00000000-0000-4000-8000-000000000001"
    owner = {:break_ui, mode, account.id, page, site_id}

    if socket.assigns.owner == owner do
      socket
    else
      company = BreakUiFixtures.company_payload(mode)

      socket
      |> assign(account: account, owner: owner)
      |> fresh()
      |> assign(company: BreakUiFixtures.read_ready(account.id, company))
      |> apply_break_ui_page(page, mode, account.id, site_id)
    end
  end

  defp apply_break_ui_page(socket, :siwa_overview, mode, account_id, _site_id) do
    rows = BreakUiFixtures.overview_agents(mode)

    socket
    |> assign(
      agents: BreakUiFixtures.read_ready(account_id, %{rows: []}),
      next: if(mode in [:worst, :huge], do: "break-ui-cursor", else: nil)
    )
    |> stream(:agents, rows, reset: true)
  end

  defp apply_break_ui_page(socket, :siwa_sites, mode, account_id, _site_id) do
    sites = BreakUiFixtures.sites_payload(mode)
    assign(socket, sites: BreakUiFixtures.read_ready(account_id, sites))
  end

  defp apply_break_ui_page(socket, :siwa_site, mode, account_id, site_id) do
    detail = BreakUiFixtures.site_detail_payload(mode, site_id)
    selected = selected_break_ui_agent(detail.site_agents, mode)
    days = if mode in [:worst, :huge], do: 90, else: 30

    assign(socket,
      site: BreakUiFixtures.read_ready({account_id, site_id}, detail),
      selected_agent: selected,
      stats_days: days
    )
  end

  defp apply_break_ui_page(socket, :siwa_billing, mode, account_id, _site_id) do
    rows = BreakUiFixtures.invoices_payload(mode)
    read_val = if rows == [], do: nil, else: %{rows: []}

    socket
    |> assign(
      invoices: BreakUiFixtures.read_ready(account_id, read_val),
      invoices_next: if(mode in [:worst, :huge], do: "break-ui-cursor", else: nil)
    )
    |> stream(:invoices, rows, reset: true)
  end

  defp apply_break_ui_page(socket, _other, _mode, _account_id, _site_id), do: socket

  defp selected_break_ui_agent([%{"subject" => sub} | _], :worst), do: sub
  defp selected_break_ui_agent(_agents, _mode), do: nil

  defp owner(%{account: nil}), do: nil
  defp owner(%{account: account, page: page, site_id: site_id}), do: {account.id, page, site_id}

  # The agents and invoices listed so far go too, and any page of them still on
  # its way is dropped when it lands.
  defp fresh(socket) do
    socket
    |> assign(
      control: :ready,
      waiting: [],
      again: MapSet.new(),
      busy: %{},
      adding: false,
      practice: false,
      drafts: %{},
      errors: %{},
      notices: %{},
      revealed: nil,
      next: nil,
      names: %{},
      invoices_next: nil,
      selected_agent: nil,
      stats_days: 30
    )
    |> Read.clear(:agents)
    |> Read.clear(:more_agents)
    |> Read.clear(:invoices)
    |> Read.clear(:more_invoices)
    |> stream(:agents, [], reset: true)
    |> stream(:invoices, [], reset: true)
  end

  # Overview, Billing and Settings read the company each time; the other pages
  # read it once.
  defp begin(%{assigns: %{owner: nil}} = socket), do: socket

  defp begin(socket) do
    if socket.assigns.page in [:siwa_sites, :siwa_site] and known_company?(socket.assigns),
      do: run_page(socket),
      else: run(socket, :company)
  end

  defp known_company?(%{
         company: %Read{owner: id, value: %{"customer" => %{"id" => _}}},
         account: %{id: id}
       }),
       do: true

  defp known_company?(_assigns), do: false

  defp run_page(%{assigns: %{page: :siwa_sites}} = socket), do: run(socket, :sites)
  defp run_page(%{assigns: %{page: :siwa_site}} = socket), do: run(socket, :site)

  # A period with no agents yet has none to list.
  defp run_page(
         %{
           assigns: %{
             page: :siwa_overview,
             company: %Read{value: %{"usage" => %{"activeAgents" => counted}}}
           }
         } = socket
       )
       when counted > 0,
       do: run(socket, :agents)

  # Only a running subscription has invoices to list.
  defp run_page(%{assigns: %{page: :siwa_billing, company: %Read{value: company}}} = socket) do
    case plan(company) do
      {:running, _status} -> run(socket, :invoices)
      _no_invoices -> socket
    end
  end

  defp run_page(socket), do: socket

  # The one Billing state the account is in. Billing off at SIWA comes first,
  # then a company SIWA doesn't bill; any subscription status but these three
  # keeps the company's production sites from taking agents.
  defp plan(%{"billing" => %{"configured" => false}}), do: :off
  defp plan(%{"customer" => %{"kind" => "internal"}}), do: :internal

  defp plan(%{"billing" => %{"subscriptionStatus" => status}}) when status in @running,
    do: {:running, status}

  defp plan(_company), do: :subscribe

  @impl true
  def handle_event("traded", %{"outcome" => outcome}, socket),
    do: {:noreply, traded(socket, outcome)}

  def handle_event("retry", _params, socket), do: {:noreply, socket |> fresh() |> begin()}

  def handle_event("draft", %{"site" => site}, socket),
    do: {:noreply, update(socket, :drafts, &Map.put(&1, "site", follow(site, &1["site"])))}

  def handle_event("draft", params, socket),
    do: {:noreply, update(socket, :drafts, &Map.merge(&1, Map.take(params, @forms)))}

  def handle_event("create_company", %{"company" => params}, socket),
    do: {:noreply, submit(socket, "company", params, {:create_company, name(params)})}

  def handle_event("update_company", %{"company" => params}, socket),
    do: {:noreply, submit(socket, "company", params, {:update_company, name(params)})}

  # The form's one address is the site's one origin.
  def handle_event("create_site", %{"site" => params}, socket) do
    site =
      params
      |> Map.take(~w(name audience))
      |> Map.put("environment", if(socket.assigns.practice, do: "sandbox", else: "production"))
      |> Map.put("origins", [params["origins"] |> to_string() |> String.trim()])

    {:noreply, submit(socket, "site", params, {:create_site, site})}
  end

  # The service takes a site's name and origins together.
  def handle_event("update_site", %{"details" => params}, socket) do
    details = %{"name" => params["name"], "origins" => origins(params["origins"])}
    {:noreply, submit(socket, "details", params, {:update_site, socket.assigns.site_id, details})}
  end

  def handle_event("make_key", _params, socket),
    do: {:noreply, act(socket, {:make_key, socket.assigns.site_id})}

  def handle_event("revoke_key", %{"id" => key_id}, socket),
    do: {:noreply, act(socket, {:revoke_key, socket.assigns.site_id, key_id})}

  def handle_event("archive", _params, socket),
    do: {:noreply, act(socket, {:archive, socket.assigns.site_id})}

  def handle_event("check_proof", _params, socket),
    do: {:noreply, act(socket, {:check_proof, socket.assigns.site_id})}

  def handle_event("toggle_policy", %{"policy" => policy_key}, socket)
      when policy_key in ~w(requirePqHybrid requireAgentBook requireErc8004) do
    if pending?(pending(socket.assigns), :update_policies) do
      {:noreply, socket}
    else
      current =
        case socket.assigns.site do
          %Read{value: %{site: %{"policies" => %{} = policies}}} -> policies
          _ -> %{}
        end

      updated = Map.put(current, policy_key, !Map.get(current, policy_key, false))
      {:noreply, act(socket, {:update_policies, socket.assigns.site_id, updated})}
    end
  end

  def handle_event("block_agent", %{"block" => params}, socket) do
    kind = if params["kind"] in ["human", "human_id"], do: "human", else: "subject"
    value = params["value"] |> to_string() |> String.trim()
    reason = params["reason"] |> to_string() |> String.trim()

    payload =
      %{"kind" => kind, "value" => value}
      |> then(&if(reason == "", do: &1, else: Map.put(&1, "reason", reason)))

    {:noreply, submit(socket, "block", params, {:block_agent, socket.assigns.site_id, payload})}
  end

  def handle_event("quick_block_subject", %{"subject" => subject}, socket)
      when is_binary(subject) and subject != "" do
    payload = %{
      "kind" => "subject",
      "value" => String.trim(subject),
      "reason" => "Blocked from Console"
    }

    {:noreply, act(socket, {:block_agent, socket.assigns.site_id, payload})}
  end

  def handle_event("quick_block_human", %{"human" => human_id}, socket)
      when is_binary(human_id) and human_id != "" do
    payload = %{
      "kind" => "human",
      "value" => String.trim(human_id),
      "reason" => "Human blocked from Console"
    }

    {:noreply, act(socket, {:block_agent, socket.assigns.site_id, payload})}
  end

  def handle_event("unblock_agent", %{"id" => block_id}, socket),
    do: {:noreply, act(socket, {:unblock_agent, socket.assigns.site_id, block_id})}

  def handle_event("refresh_events", _params, socket),
    do: {:noreply, act(socket, {:refresh_events, socket.assigns.site_id})}

  def handle_event("refresh_site_agents", _params, socket),
    do: {:noreply, act(socket, {:refresh_site_agents, socket.assigns.site_id})}

  def handle_event("select_agent", %{"subject" => subject}, socket) do
    next = if socket.assigns.selected_agent == subject, do: nil, else: subject
    {:noreply, assign(socket, selected_agent: next)}
  end

  def handle_event("change_stats_days", %{"days" => days_str}, socket) do
    days = if days_str == "90", do: 90, else: 30

    if BreakUiFixtures.active?(socket.assigns[:break_ui_mode]) do
      {:noreply,
       socket
       |> assign(stats_days: days)
       |> put_site(
         socket.assigns.site_id || "00000000-0000-4000-8000-000000000001",
         &Map.put(&1, :stats, BreakUiFixtures.site_stats(days))
       )}
    else
      {:noreply,
       socket
       |> assign(stats_days: days)
       |> act({:load_site_stats, socket.assigns.site_id, days})}
    end
  end

  def handle_event("add_site", _params, socket), do: {:noreply, assign(socket, adding: true)}

  def handle_event("practice_site", _params, socket), do: {:noreply, site_kind(socket, true)}
  def handle_event("live_site", _params, socket), do: {:noreply, site_kind(socket, false)}

  def handle_event("cancel_site", _params, socket) do
    {:noreply,
     socket
     |> assign(adding: false, practice: false)
     |> update(:drafts, &Map.delete(&1, "site"))
     |> update(:errors, &Map.delete(&1, "site"))
     |> update(:notices, &Map.delete(&1, "site"))}
  end

  def handle_event("hide_key", _params, socket), do: {:noreply, assign(socket, revealed: nil)}

  def handle_event("set_cap", %{"cap" => %{"amount" => amount} = params}, socket) do
    case cents(amount) do
      {:ok, cap_cents} ->
        {:noreply, submit(socket, "cap", params, {:set_cap, cap_cents})}

      {:error, words} ->
        {:noreply,
         socket
         |> update(:drafts, &Map.put(&1, "cap", params))
         |> update(:notices, &Map.delete(&1, "cap"))
         |> cap_error(words)}
    end
  end

  def handle_event("remove_cap", _params, socket) do
    {:noreply,
     socket
     |> update(:drafts, &Map.delete(&1, "cap"))
     |> update(:errors, &Map.delete(&1, "cap"))
     |> act({:set_cap, nil})}
  end

  def handle_event("list_agents", _params, socket), do: {:noreply, run(socket, :agents)}

  # A press after the last page landed, or while the next page is in flight, is ignored.
  def handle_event("more_agents", _params, %{assigns: %{next: nil}} = socket),
    do: {:noreply, socket}

  def handle_event(
        "more_agents",
        _params,
        %{assigns: %{more_agents: %Read{state: :loading}}} = socket
      ),
      do: {:noreply, socket}

  def handle_event("more_agents", _params, socket), do: {:noreply, run(socket, :more_agents)}

  def handle_event("subscribe", _params, socket) do
    if pending?(pending(socket.assigns), :checkout),
      do: {:noreply, socket},
      else: {:noreply, act(socket, :checkout)}
  end

  def handle_event("manage", _params, socket) do
    if pending?(pending(socket.assigns), :portal),
      do: {:noreply, socket},
      else: {:noreply, act(socket, :portal)}
  end

  def handle_event("list_invoices", _params, socket), do: {:noreply, run(socket, :invoices)}

  def handle_event("more_invoices", _params, %{assigns: %{invoices_next: nil}} = socket),
    do: {:noreply, socket}

  def handle_event(
        "more_invoices",
        _params,
        %{assigns: %{more_invoices: %Read{state: :loading}}} = socket
      ),
      do: {:noreply, socket}

  def handle_event("more_invoices", _params, socket),
    do: {:noreply, run(socket, :more_invoices)}

  defp name(params), do: Map.take(params, ["name"])

  # The New site form turns between a live site and a practice one, keeping what
  # was typed; what the service said about the other kind no longer applies.
  defp site_kind(socket, practice) do
    socket
    |> assign(practice: practice)
    |> update(:errors, &Map.delete(&1, "site"))
    |> update(:notices, &Map.delete(&1, "site"))
  end

  # The handle follows the name while it is still the one the name before made;
  # once the person changes it, it is theirs as typed.
  defp follow(site, before) do
    if site["audience"] == handle(before["name"]),
      do: Map.put(site, "audience", handle(site["name"])),
      else: site
  end

  # A handle is a lowercase ASCII slug derived from the site name.
  defp handle(name) do
    name
    |> to_string()
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
    |> String.slice(0, 48)
  end

  # Dollars as the person typed them, with or without its sign and commas, in
  # whole cents. The service says whether it is enough.
  defp cents(amount) do
    dollars = String.replace(amount, ~r/[\s$,]/u, "")

    if Regex.match?(@dollars, dollars),
      do:
        dollars
        |> Decimal.new()
        |> Decimal.mult(100)
        |> Decimal.round(0)
        |> Decimal.to_integer()
        |> at_most(),
      else: {:error, "Enter the cap in dollars, such as 0, 50 or 500.00."}
  end

  defp at_most(cents) when cents > @most_cap,
    do: {:error, "Set a cap of at most #{money(@most_cap)}."}

  defp at_most(cents), do: {:ok, cents}

  # One origin a line, as the person typed them.
  defp origins(text) do
    text
    |> to_string()
    |> String.split(["\r\n", "\n"])
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp submit(socket, form, params, op) do
    socket
    |> update(:drafts, &Map.put(&1, form, params))
    |> update(:errors, &Map.delete(&1, form))
    |> act(op)
  end

  defp act(socket, op), do: socket |> update(:notices, &Map.delete(&1, section(op))) |> run(op)

  # Nothing is asked before the page has connected with its sign-in.
  defp run(%{assigns: %{lease: nil}} = socket, _op), do: socket

  defp run(socket, name) when name in @reads do
    ctx = ctx(socket.assigns)
    Read.start(socket, name, read_owner(name, ctx), fn -> read(name, ctx) end)
  end

  defp run(socket, op) do
    ctx = ctx(socket.assigns)
    ref = make_ref()

    socket
    |> update(:busy, &Map.put(&1, ref, op))
    |> start_async({:write, ref}, fn -> call(ctx, &write(op, &1)) end)
  end

  defp ctx(%{
         lease: lease,
         account: account,
         site_id: site_id,
         next: next,
         names: names,
         invoices_next: invoices_next,
         stats_days: stats_days
       }) do
    %{
      topic: SessionAuthority.topic(lease.lineage),
      account_id: account.id,
      site_id: site_id,
      next: next,
      names: names,
      invoices_next: invoices_next,
      stats_days: stats_days
    }
  end

  defp read_owner(:site, ctx), do: {ctx.account_id, ctx.site_id}
  defp read_owner(_name, ctx), do: ctx.account_id

  # A refusal is something to show, not a read that failed; only a service that
  # did not answer, or says it cannot, fails the read.
  defp read(:company, ctx) do
    ctx
    |> call(&SiwaControl.account/1)
    |> then(&with({:ok, data} <- &1, do: {:ok, Map.take(data, ["customer", "usage", "billing"])}))
    |> shown()
  end

  # The first page of invoices; a company with none at all has nothing to list,
  # which `Read` shows as empty.
  defp read(:invoices, ctx) do
    ctx
    |> call(&with({:ok, page} <- SiwaControl.list_invoices(&1, nil), do: invoices(page)))
    |> then(fn
      {:ok, %{rows: []}} -> {:ok, nil}
      result -> result
    end)
    |> shown()
  end

  defp read(:more_invoices, %{invoices_next: next} = ctx) do
    ctx
    |> call(&with({:ok, page} <- SiwaControl.list_invoices(&1, next), do: invoices(page)))
    |> shown()
  end

  # The first page of agents comes with the company's sites, so each agent's
  # first site shows by its name; the later pages use the same names.
  defp read(:agents, ctx) do
    ctx
    |> call(fn token ->
      with {:ok, %{"sites" => sites}} <- SiwaControl.list_sites(token),
           {:ok, page} <- SiwaControl.list_agents(token, nil),
           do: agents(page, Map.new(sites, &{&1["id"], &1["name"]}))
    end)
    |> shown()
  end

  defp read(:more_agents, %{next: next, names: names} = ctx) do
    ctx
    |> call(fn token ->
      fresh_names =
        case SiwaControl.list_sites(token) do
          {:ok, %{"sites" => sites}} when is_list(sites) ->
            Map.merge(names, Map.new(sites, &{&1["id"], &1["name"]}))

          _ ->
            names
        end

      with {:ok, page} <- SiwaControl.list_agents(token, next),
           do: agents(page, fresh_names)
    end)
    |> shown()
  end

  defp read(:sites, ctx) do
    ctx
    |> call(&SiwaControl.list_sites/1)
    |> then(&with({:ok, %{"sites" => sites}} <- &1, do: {:ok, sites}))
    |> shown()
  end

  defp read(:site, %{site_id: id, stats_days: stats_days} = ctx) do
    ctx
    |> call(&fetch_site_detail(&1, id, stats_days))
    |> shown()
  end

  defp fetch_site_detail(token, id, stats_days) do
    with {:ok, site} <- SiwaControl.get_site(token, id),
         {:ok, %{"keys" => keys}} <- SiwaControl.list_site_keys(token, id),
         {:ok, results} <- fetch_site_detail_sections(token, id, stats_days) do
      {blocked, blocked_err} = Map.fetch!(results, :blocked)
      {events, events_err} = Map.fetch!(results, :events)
      {site_agents, agents_err} = Map.fetch!(results, :site_agents)
      {stats, stats_err} = Map.fetch!(results, :stats)

      section_errors =
        %{
          blocked: blocked_err,
          events: events_err,
          site_agents: agents_err,
          stats: stats_err
        }
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()

      {:ok,
       %{
         site: site,
         keys: keys,
         blocked: blocked,
         events: events,
         site_agents: site_agents,
         stats: stats,
         section_errors: section_errors
       }}
    end
  end

  defp fetch_site_detail_sections(token, id, stats_days) do
    tasks = [
      {:blocked, fn -> fetch_blocked_agents(token, id) end,
       {[], "Could not load blocked agents right now. Reload the page to try again."}},
      {:events, fn -> fetch_site_events(token, id) end,
       {[], "Could not load recent verification events right now. Press Refresh to try again."}},
      {:site_agents, fn -> fetch_site_agents(token, id) end,
       {[], "Could not load the site agent roster right now. Press Refresh to try again."}},
      {:stats, fn -> fetch_site_stats(token, id, stats_days) end,
       {nil, "Could not load daily activity stats right now. Press 30 days or 90 days to retry."}}
    ]

    raw_results =
      tasks
      |> Regents.BoundedTask.async_stream(
        fn {key, fun, _fallback} -> {key, fun.()} end,
        max_concurrency: 4,
        ordered: true,
        timeout: 15_000,
        on_timeout: :kill_task
      )
      |> Enum.zip(tasks)

    case find_expired_token(raw_results) do
      {:error, _} = expired ->
        expired

      nil ->
        {:ok,
         Map.new(raw_results, fn
           {{:ok, {key, {:ok, data, err}}}, _} -> {key, {data, err}}
           {_, {key, _fun, fallback}} -> {key, fallback}
         end)}
    end
  end

  defp find_expired_token(raw_results) do
    Enum.find_value(raw_results, fn
      {{:ok, {_key, {:error, %Refusal{status: 401, code: "control_token_invalid"}} = expired}}, _} ->
        expired

      _ ->
        nil
    end)
  end

  defp fetch_blocked_agents(token, id) do
    case SiwaControl.list_blocked_agents(token, id) do
      {:ok, %{"blockedAgents" => entries}} when is_list(entries) ->
        {:ok, entries, nil}

      {:error, %Refusal{status: 401, code: "control_token_invalid"}} = expired ->
        expired

      _ ->
        {:ok, [], "Could not load blocked agents right now. Reload the page to try again."}
    end
  end

  defp fetch_site_events(token, id) do
    case SiwaControl.list_site_events(token, id, 25) do
      {:ok, %{"events" => entries}} when is_list(entries) ->
        {:ok, entries, nil}

      {:error, %Refusal{status: 401, code: "control_token_invalid"}} = expired ->
        expired

      _ ->
        {:ok, [],
         "Could not load recent verification events right now. Press Refresh to try again."}
    end
  end

  defp fetch_site_agents(token, id) do
    case SiwaControl.list_site_agents(token, id, 50) do
      {:ok, %{"agents" => entries}} when is_list(entries) ->
        {:ok, entries, nil}

      {:error, %Refusal{status: 401, code: "control_token_invalid"}} = expired ->
        expired

      _ ->
        {:ok, [], "Could not load the site agent roster right now. Press Refresh to try again."}
    end
  end

  defp fetch_site_stats(token, id, days) do
    case SiwaControl.site_stats(token, id, days) do
      {:ok, %{"series" => _} = stats} ->
        {:ok, stats, nil}

      {:error, %Refusal{status: 401, code: "control_token_invalid"}} = expired ->
        expired

      _ ->
        {:ok, nil,
         "Could not load daily activity stats right now. Press 30 days or 90 days to retry."}
    end
  end

  # Billing off at SIWA is an answer to show, too.
  defp shown({:error, %Refusal{status: status, code: code} = refusal})
       when status != 503 or code == "billing_not_configured",
       do: {:ok, {:refused, refusal}}

  defp shown(result), do: result

  # A page of invoices as the list shows them. One that isn't an invoice, or an
  # invoice whose page isn't an https address, means the service answered
  # something else.
  defp invoices(%{"invoices" => invoices, "next" => next}) when is_list(invoices) do
    rows = Enum.map(invoices, &invoice/1)

    if Enum.all?(rows, &is_map/1),
      do: {:ok, %{rows: rows, next: next}},
      else: {:error, :unavailable}
  end

  defp invoices(_other), do: {:error, :unavailable}

  defp invoice(%{
         "id" => id,
         "createdAt" => at,
         "agents" => agents,
         "totalCents" => total,
         "hostedUrl" => url
       })
       when is_binary(id) and is_binary(at) and is_integer(agents) and is_integer(total) and
              (is_nil(url) or is_binary(url)) do
    with {:ok, at, _offset} <- DateTime.from_iso8601(at),
         true <- is_nil(url) or String.starts_with?(url, "https://") do
      %{id: id, at: at, agents: agents, total: total, url: url}
    end
  end

  defp invoice(_other), do: nil

  # A page of agents as the list shows them. An agent that isn't a wallet on a
  # chain SIWA signs in on means the service answered something else.
  defp agents(%{"agents" => agents, "next" => next}, names) do
    rows = Enum.map(agents, &agent(&1, names))

    if Enum.all?(rows, &is_map/1),
      do: {:ok, %{rows: rows, next: next, names: names}},
      else: {:error, :unavailable}
  end

  defp agents(_other, _names), do: {:error, :unavailable}

  defp agent(
         %{"subject" => subject, "firstVerifiedAt" => at, "firstSiteId" => site_id} = raw,
         names
       )
       when is_binary(subject) and is_binary(at) do
    with [chain_id, address] <- Regex.run(@subject, subject, capture: :all_but_first),
         {:ok, at, _offset} <- DateTime.from_iso8601(at) do
      {chain, chain_name} = Map.fetch!(@chains, chain_id)

      %{
        subject: subject,
        chain: chain,
        chain_name: chain_name,
        address: address,
        at: at,
        site: Map.get(names, site_id),
        last_seen_at: raw["lastSeenAt"],
        verified_requests: raw["verifiedRequests"],
        effective_policy: raw["effectivePolicy"],
        agent_book: raw["agentBook"],
        erc8004: raw["erc8004"],
        hello_card: raw["helloCard"]
      }
    end
  end

  defp agent(_other, _names), do: nil

  defp write({:set_cap, cap_cents}, token), do: SiwaControl.set_cap(token, cap_cents)
  defp write({:create_company, params}, token), do: SiwaControl.create_customer(token, params)
  defp write({:update_company, params}, token), do: SiwaControl.update_customer(token, params)
  defp write({:create_site, params}, token), do: SiwaControl.create_site(token, params)
  defp write({:update_site, id, params}, token), do: SiwaControl.update_site(token, id, params)

  defp write({:update_policies, id, policies}, token),
    do: SiwaControl.update_site(token, id, %{"policies" => policies})

  defp write({:block_agent, id, params}, token), do: SiwaControl.block_agent(token, id, params)

  defp write({:unblock_agent, id, block_id}, token),
    do: SiwaControl.unblock_agent(token, id, block_id)

  defp write({:refresh_events, id}, token), do: SiwaControl.list_site_events(token, id, 25)
  defp write({:refresh_site_agents, id}, token), do: SiwaControl.list_site_agents(token, id, 50)
  defp write({:load_site_stats, id, days}, token), do: SiwaControl.site_stats(token, id, days)
  defp write({:make_key, id}, token), do: SiwaControl.create_site_key(token, id)
  defp write({:revoke_key, id, key_id}, token), do: SiwaControl.revoke_site_key(token, id, key_id)
  defp write({:archive, id}, token), do: SiwaControl.archive_site(token, id)
  defp write({:check_proof, id}, token), do: SiwaControl.check_site_proof(token, id)
  defp write(:checkout, token), do: SiwaControl.checkout(token, url(~p"/siwa/billing"))
  defp write(:portal, token), do: SiwaControl.portal(token, url(~p"/siwa/billing"))

  # The token this browser's sign-in holds here, or word that a trade is needed:
  # there is none, or the service says it is no longer good (`control_token_invalid`
  # is its one answer for that, and covers every token a release of the service voids).
  defp call(%{topic: topic, account_id: account_id}, fun) do
    case Tokens.token(topic, account_id) do
      {:ok, token} -> token |> fun.() |> ended()
      :error -> {:error, :sign_in}
    end
  end

  defp ended({:error, %Refusal{status: 401, code: "control_token_invalid"}}),
    do: {:error, :sign_in}

  defp ended(result), do: result

  @impl true
  def handle_async({Read, name, generation} = key, result, socket) do
    cond do
      Map.fetch!(socket.assigns, name).generation != generation ->
        {:noreply, socket}

      result == {:ok, {:error, :sign_in}} ->
        {:noreply, needs_trade(socket, name)}

      true ->
        {:noreply, socket |> Read.settle(key, result) |> settled(name) |> landed(name)}
    end
  end

  # A change from before the page moved on is dropped here; the next read shows it.
  def handle_async({:write, ref}, result, socket) do
    case Map.pop(socket.assigns.busy, ref) do
      {nil, _busy} ->
        {:noreply, socket}

      {op, busy} ->
        socket = assign(socket, busy: busy)

        case result do
          {:ok, {:error, :sign_in}} -> {:noreply, needs_trade(socket, op)}
          result -> {:noreply, socket |> settled(op) |> wrote(op, result)}
        end
    end
  end

  # One trade at a time: what needs one while a trade is under way waits for it,
  # deduplicated so concurrent triggers never replay the same op twice.
  defp needs_trade(socket, op) do
    %{waiting: waiting, again: again} = socket.assigns

    cond do
      MapSet.member?(again, op) ->
        assign(socket, control: :ended, waiting: [], busy: %{}, again: MapSet.new())

      waiting == [] ->
        socket |> assign(waiting: [op]) |> push_event("siwa-control:trade", %{})

      op in waiting ->
        socket

      true ->
        assign(socket, waiting: waiting ++ [op])
    end
  end

  # A trade nothing waits for any more, from before the page moved on, changes nothing.
  defp traded(%{assigns: %{waiting: []}} = socket, _outcome), do: socket

  defp traded(socket, "ready") do
    %{waiting: waiting, again: again} = socket.assigns
    socket = assign(socket, waiting: [], again: MapSet.union(again, MapSet.new(waiting)))
    Enum.reduce(waiting, socket, &run(&2, &1))
  end

  # Nothing is tried again by itself; the person's Try again starts afresh.
  defp traded(socket, "unavailable"),
    do: assign(socket, control: :unavailable, waiting: [], busy: %{}, again: MapSet.new())

  defp traded(socket, "busy"),
    do: assign(socket, control: :busy, waiting: [], busy: %{}, again: MapSet.new())

  defp traded(socket, _signed_out),
    do: assign(socket, control: :ended, waiting: [], busy: %{}, again: MapSet.new())

  defp settled(socket, op), do: update(socket, :again, &MapSet.delete(&1, op))

  defp landed(socket, :company),
    do: if(known_company?(socket.assigns), do: run_page(socket), else: socket)

  # Agents go into the stream and out of the read, so the page keeps none of them.
  defp landed(%{assigns: %{agents: %Read{value: %{rows: rows} = page} = read}} = socket, :agents) do
    socket
    |> assign(agents: %{read | value: nil}, next: page.next, names: page.names)
    |> stream(:agents, rows, reset: true)
  end

  defp landed(
         %{assigns: %{more_agents: %Read{value: %{rows: rows} = page} = read}} = socket,
         :more_agents
       ) do
    socket
    |> assign(more_agents: %{read | value: nil}, next: page.next, names: page.names)
    |> stream(:agents, rows)
  end

  defp landed(%{assigns: %{sites: %Read{value: sites}}} = socket, :sites) when is_list(sites) do
    updated = Map.new(sites, &{&1["id"], &1["name"]})
    update(socket, :names, &Map.merge(&1, updated))
  end

  defp landed(
         %{assigns: %{site: %Read{value: %{site: %{"id" => id, "name" => name}}}}} = socket,
         :site
       ) do
    update(socket, :names, &Map.put(&1, id, name))
  end

  # Invoices go the same way, the first page in place of any before; billing off
  # at SIWA shows as billing off.
  defp landed(socket, name) when name in [:invoices, :more_invoices] do
    case Map.fetch!(socket.assigns, name) do
      %Read{value: {:refused, %Refusal{code: "billing_not_configured"}}} ->
        billing_off(socket)

      %Read{value: %{rows: rows, next: next}} = read ->
        socket
        |> assign(name, %{read | value: nil})
        |> assign(invoices_next: next)
        |> stream(:invoices, rows, reset: name == :invoices)

      %Read{} ->
        socket
    end
  end

  defp landed(socket, _name), do: socket

  defp wrote(socket, op, {:ok, {:ok, answer}}), do: done(socket, op, answer)

  defp wrote(
         socket,
         {:create_company, _params},
         {:ok, {:error, %Refusal{code: "customer_exists"}}}
       ),
       do: run(socket, :company)

  # The service says why a cap is too low in its own words; the page says it in
  # its own, with the amounts that apply now.
  defp wrote(
         socket,
         {:set_cap, _cap_cents},
         {:ok,
          {:error,
           %Refusal{status: 422, code: "control_fields_invalid", fields: %{"capCents" => _}}}}
       ),
       do: cap_error(socket, too_low(socket.assigns.company))

  defp wrote(socket, _op, {:ok, {:error, %Refusal{code: "billing_not_configured"}}}),
    do: billing_off(socket)

  # The only field Subscribe and Manage send is this page's own address.
  defp wrote(socket, op, {:ok, {:error, %Refusal{status: 422}}}) when op in [:checkout, :portal],
    do: notice(socket, "billing", :error, "Billing can't open from this site right now.")

  defp wrote(socket, op, {:ok, {:error, %Refusal{status: 422, fields: fields}}})
       when map_size(fields) > 0,
       do: refused_fields(socket, section(op), fields)

  defp wrote(socket, op, {:ok, {:error, %Refusal{status: status} = refusal}}) when status != 503,
    do: notice(socket, section(op), :error, refusal_words(refusal))

  defp wrote(socket, op, _unavailable), do: notice(socket, section(op), :error, @unavailable)

  defp done(socket, {:create_company, _params}, customer) do
    socket =
      socket
      |> update(:drafts, &Map.delete(&1, "company"))
      |> put_company(%{"customer" => customer})

    if socket.assigns.page == :siwa_sites,
      do: run_page(socket),
      else: push_patch(socket, to: ~p"/siwa/sites")
  end

  defp done(socket, {:update_company, _params}, customer) do
    socket
    |> update(:drafts, &Map.delete(&1, "company"))
    |> put_company(%{"customer" => customer})
    |> notice("company", :success, "Saved.")
  end

  defp done(socket, {:set_cap, cap_cents}, company) do
    socket
    |> update(:drafts, &Map.delete(&1, "cap"))
    |> put_company(company)
    |> notice("cap", :success, if(cap_cents, do: "Saved.", else: "Cap removed."))
    |> push_event("siwa-halo:pulse", %{id: "siwa-usage", tone: "success"})
  end

  defp done(socket, {:create_site, _params}, site) do
    socket
    |> assign(adding: false, practice: false)
    |> update(:drafts, &Map.delete(&1, "site"))
    |> update(:names, &Map.put(&1, site["id"], site["name"]))
    |> push_patch(to: ~p"/siwa/sites/#{site["id"]}")
  end

  defp done(socket, {:update_site, id, _params}, site) do
    socket
    |> update(:drafts, &Map.delete(&1, "details"))
    |> update(:names, &if(is_binary(site["name"]), do: Map.put(&1, id, site["name"]), else: &1))
    |> put_site(
      id,
      &merge_site_fields(
        &1,
        site,
        ~w(name origins verifiedOrigins pendingOrigins originProof updatedAt)
      )
    )
    |> notice("details", :success, "Saved.")
  end

  defp done(socket, {:update_policies, id, _policies}, site) do
    socket
    |> put_site(id, &merge_site_fields(&1, site, ~w(policies updatedAt)))
    |> notice("policies", :success, "Trust policies saved.")
    |> push_event("siwa-halo:pulse", %{id: "siwa-policies", tone: "success"})
  end

  defp done(socket, {:block_agent, id, _params}, entry) do
    socket
    |> update(:drafts, &Map.delete(&1, "block"))
    |> update(:errors, &Map.delete(&1, "block"))
    |> put_site(id, fn shown ->
      rest = Enum.reject(shown.blocked, &(&1["id"] == entry["id"]))
      shown |> Map.put(:blocked, [entry | rest]) |> clear_section_error(:blocked)
    end)
    |> notice("block", :success, "Added to site denylist.")
  end

  defp done(socket, {:unblock_agent, id, block_id}, _removed) do
    socket
    |> put_site(id, fn shown ->
      shown
      |> Map.put(:blocked, Enum.reject(shown.blocked, &(&1["id"] == block_id)))
      |> clear_section_error(:blocked)
    end)
    |> notice("block", :success, "Removed from site denylist.")
  end

  defp done(socket, {:refresh_events, id}, %{"events" => events}) when is_list(events) do
    socket
    |> put_site(id, &(&1 |> Map.put(:events, events) |> clear_section_error(:events)))
  end

  defp done(socket, {:refresh_events, _id}, _other), do: socket

  defp done(socket, {:refresh_site_agents, id}, %{"agents" => agents}) when is_list(agents) do
    put_site(
      socket,
      id,
      &(&1 |> Map.put(:site_agents, agents) |> clear_section_error(:site_agents))
    )
  end

  defp done(socket, {:refresh_site_agents, _id}, _other), do: socket

  defp done(socket, {:load_site_stats, id, days}, %{"series" => _} = stats) do
    if days == socket.assigns.stats_days do
      put_site(socket, id, &(&1 |> Map.put(:stats, stats) |> clear_section_error(:stats)))
    else
      socket
    end
  end

  defp done(socket, {:load_site_stats, _id, _days}, _other), do: socket

  # The key itself goes to the browser and nowhere else.
  defp done(socket, {:make_key, id}, %{"key" => %Secret{value: secret}} = made) do
    key = Map.delete(made, "key")

    socket
    |> assign(revealed: Map.take(key, ["id", "prefix"]))
    |> put_site(id, &%{&1 | keys: [key | &1.keys]})
    |> push_event("siwa-key:reveal", %{key: secret})
    |> push_event("siwa-halo:pulse", %{id: "siwa-summary", tone: "success"})
  end

  defp done(socket, {:revoke_key, id, key_id}, revoked) do
    socket
    |> update(:revealed, &if(&1 && &1["id"] == key_id, do: nil, else: &1))
    |> put_site(id, fn shown ->
      %{shown | keys: Enum.map(shown.keys, &if(&1["id"] == key_id, do: revoked, else: &1))}
    end)
  end

  defp done(socket, {:archive, id}, _archived) do
    socket
    |> update(:names, &Map.delete(&1, id))
    |> push_patch(to: ~p"/siwa/sites")
  end

  # The site after the check, proven or with why it isn't.
  defp done(socket, {:check_proof, id}, site) do
    tone = if get_in(site, ["originProof", "state"]) == "verified", do: "success", else: "warning"

    socket
    |> put_site(
      id,
      &merge_site_fields(&1, site, ~w(originProof verifiedOrigins pendingOrigins updatedAt))
    )
    |> push_event("siwa-halo:pulse", %{id: "siwa-summary", tone: tone})
  end

  # Stripe's own page, which sends the person back to Billing.
  defp done(socket, op, %{"url" => url}) when op in [:checkout, :portal],
    do: redirect(socket, external: url)

  # What a change answered is what a read would show now.
  defp put_read(socket, name, owner, value),
    do: Read.now(socket, name, owner, fn -> {:ok, value} end)

  defp put_company(socket, company) do
    account_id = socket.assigns.account.id

    case socket.assigns.company do
      %Read{owner: ^account_id, value: %{"customer" => _} = shown} ->
        put_read(socket, :company, account_id, Map.merge(shown, company))

      _moved_on ->
        socket
    end
  end

  # A billing route that says billing is off says what the account would say now.
  defp billing_off(%{assigns: %{company: %Read{value: %{"billing" => billing}}}} = socket),
    do: put_company(socket, %{"billing" => %{billing | "configured" => false}})

  defp billing_off(socket), do: socket

  defp put_site(socket, id, change) do
    case socket.assigns.site do
      %Read{owner: {account_id, ^id} = owner, value: %{site: _, keys: _} = shown} ->
        if account_id == socket.assigns.account.id,
          do: put_read(socket, :site, owner, change.(shown)),
          else: socket

      _moved_on ->
        socket
    end
  end

  # Merge only the fields owned by a given mutation so concurrent Details,
  # Trust policies, and Proof checks never clobber one another in the UI.
  defp merge_site_fields(shown, incoming, keys) when is_map(incoming) do
    %{shown | site: Map.merge(shown.site, Map.take(incoming, keys))}
  end

  defp merge_site_fields(shown, _incoming, _keys), do: shown

  defp clear_section_error(shown, key) do
    Map.update(shown, :section_errors, %{}, &Map.delete(&1, key))
  end

  defp refused_fields(socket, form, fields) do
    {known, other} = Map.split(fields, Map.get(@fields, form, []))
    socket = update(socket, :errors, &Map.put(&1, form, known))

    if other == %{},
      do: socket,
      else: notice(socket, form, :error, Enum.map_join(other, " ", &field_words/1))
  end

  defp notice(socket, section, tone, words),
    do: update(socket, :notices, &Map.put(&1, section, {tone, words}))

  defp cap_error(socket, words),
    do: update(socket, :errors, &Map.put(&1, "cap", %{"capCents" => [words]}))

  # A cap covers at least the fee this period has reached, rounded up to a whole
  # cent; with no period, the service's least.
  defp too_low(%Read{value: %{"usage" => %{} = usage}}),
    do:
      "Set a cap of at least #{money(least_cap(usage))}, the fee this period has reached so far."

  defp too_low(_no_period), do: "Set a cap of at least #{money(@least_cap)}."

  defp least_cap(nil), do: @least_cap

  defp least_cap(%{"feeCents" => nil}), do: @least_cap

  defp least_cap(%{"feeCents" => fee}) do
    fee
    |> to_decimal()
    |> Decimal.round(0, :ceiling)
    |> Decimal.to_integer()
  end

  defp least_cap(_usage), do: @least_cap

  defp section({:set_cap, _cap_cents}), do: "cap"
  defp section({:create_company, _params}), do: "company"
  defp section({:update_company, _params}), do: "company"
  defp section({:create_site, _params}), do: "site"
  defp section({:update_site, _id, _params}), do: "details"
  defp section({:update_policies, _id, _policies}), do: "policies"
  defp section({:block_agent, _id, _params}), do: "block"
  defp section({:unblock_agent, _id, _block_id}), do: "block"
  defp section({:refresh_events, _id}), do: "events"
  defp section({:refresh_site_agents, _id}), do: "site_agents"
  defp section({:load_site_stats, _id, _days}), do: "stats"
  defp section({:make_key, _id}), do: "keys"
  defp section({:revoke_key, _id, _key_id}), do: "keys"
  defp section({:archive, _id}), do: "archive"
  defp section({:check_proof, _id}), do: "proof"
  defp section(op) when op in [:checkout, :portal], do: "billing"

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        screen: screen(assigns),
        pending: pending(assigns)
      )

    ~H"""
    <article id="siwa-page" class="account-page siwa-page rg-utility" phx-hook="SiwaControl">
      <P.breadcrumb
        :if={match?({:site, _data}, @screen)}
        id="siwa-crumbs"
        crumbs={[
          %{label: "Sites", icon: "key-round", patch: ~p"/siwa/sites"},
          %{label: title(@page, @screen), icon: "globe"}
        ]}
      />
      <.page_head title={title(@page, @screen)}>
        <:tip>{tip(@page)}</:tip>
        <:actions :if={@page == :siwa_sites and not @adding}>
          <P.button
            id="siwa-add-site"
            class={unless match?({:sites, [_ | _]}, @screen), do: "siwa-pending-action"}
            type="button"
            variant="secondary"
            arrow={false}
            phx-click="add_site"
            phx-target={@myself}
          >
            New site
          </P.button>
        </:actions>
      </.page_head>

      <%= case @screen do %>
        <% :signed_out -> %>
          <Regent.Account.signed_out id="siwa-signed-out" reason={@signed_out_reason}>
            <:sign_in>
              <P.button type="button" data-account-target="sign-in">Sign in</P.button>
            </:sign_in>
          </Regent.Account.signed_out>
        <% :ended -> %>
          <P.empty_state id="siwa-ended" title="Sign in" class="siwa-state">
            Your SIWA sign-in has ended. Sign in again to keep working on your sites.
            <:action>
              <div class="siwa-actions">
                <P.button type="button" data-account-target="sign-in">Sign in</P.button>
                <.retry myself={@myself} />
              </div>
            </:action>
          </P.empty_state>
        <% :unavailable -> %>
          <P.empty_state id="siwa-unavailable" title="Unavailable" class="siwa-state">
            SIWA isn't available right now. Try again later.
            <:action><.retry myself={@myself} /></:action>
          </P.empty_state>
        <% :busy -> %>
          <P.empty_state id="siwa-busy" title="Busy" class="siwa-state">
            Too many tries in a short time. Wait a moment, then try again.
            <:action><.retry myself={@myself} /></:action>
          </P.empty_state>
        <% :loading -> %>
          <P.waiting id="siwa-loading" class="siwa-waiting"><span></span></P.waiting>
        <% {:refused, refusal} -> %>
          <P.empty_state id="siwa-refused" title={refusal_title(refusal)} class="siwa-state">
            {refusal_words(refusal)}
            <:action :if={@page == :siwa_site}>
              <.link patch={~p"/siwa/sites"} class="siwa-link">All sites</.link>
            </:action>
          </P.empty_state>
        <% :setup -> %>
          <section class="account-panel" aria-labelledby="siwa-company-title">
            <h2 id="siwa-company-title">Company</h2>
            <p class="rg-muted">Name your company to start adding sites.</p>
            <.company_form
              form={form(@drafts, "company", %{"name" => ""})}
              errors={@errors["company"]}
              notice={@notices["company"]}
              event="create_company"
              busy={pending?(@pending, :create_company)}
              myself={@myself}
            >
              Continue
            </.company_form>
          </section>
        <% {:overview, customer, usage} -> %>
          <.overview
            customer={customer}
            usage={usage}
            agents={@agents}
            more={@more_agents}
            rows={@streams.agents}
            next={@next}
            drafts={@drafts}
            errors={@errors}
            notices={@notices}
            pending={@pending}
            myself={@myself}
          />
        <% {:billing, plan} -> %>
          <.billing
            plan={plan}
            invoices={@invoices}
            more={@more_invoices}
            rows={@streams.invoices}
            next={@invoices_next}
            notice={@notices["billing"]}
            pending={@pending}
            myself={@myself}
          />
        <% {:settings, customer} -> %>
          <.settings
            customer={customer}
            owner={owner_summary(@account)}
            drafts={@drafts}
            errors={@errors}
            notices={@notices}
            pending={@pending}
            myself={@myself}
          />
        <% {:sites, sites} -> %>
          <.sites
            sites={sites}
            adding={@adding}
            practice={@practice}
            drafts={@drafts}
            errors={@errors}
            notices={@notices}
            pending={@pending}
            myself={@myself}
          />
        <% {:site, data} -> %>
          <.site
            site={data.site}
            keys={data.keys}
            blocked={Map.get(data, :blocked, [])}
            events={Map.get(data, :events, [])}
            site_agents={Map.get(data, :site_agents, [])}
            stats={Map.get(data, :stats)}
            section_errors={Map.get(data, :section_errors, %{})}
            stats_days={@stats_days}
            selected_agent={@selected_agent}
            revealed={@revealed}
            drafts={@drafts}
            errors={@errors}
            notices={@notices}
            pending={@pending}
            myself={@myself}
          />
      <% end %>
    </article>
    """
  end

  # What the page shows, from the sign-in, the trade and its reads.
  defp screen(%{account: nil}), do: :signed_out
  defp screen(%{control: :ended}), do: :ended
  defp screen(%{control: :unavailable}), do: :unavailable
  defp screen(%{control: :busy}), do: :busy

  defp screen(assigns) do
    case view(assigns.company) do
      {:ready, %{"customer" => nil}} -> :setup
      {:ready, company} -> page_screen(assigns, company)
      other -> other
    end
  end

  defp page_screen(%{page: :siwa_overview}, %{"customer" => customer, "usage" => usage}),
    do: {:overview, customer, usage}

  defp page_screen(%{page: :siwa_settings}, %{"customer" => customer}),
    do: {:settings, customer}

  defp page_screen(%{page: :siwa_billing}, company), do: {:billing, plan(company)}

  defp page_screen(%{page: :siwa_sites, sites: sites}, _customer) do
    case view(sites) do
      {:ready, sites} -> {:sites, sites}
      other -> other
    end
  end

  defp page_screen(%{page: :siwa_site, site: site}, _customer) do
    case view(site) do
      {:ready, %{site: _, keys: _} = data} -> {:site, data}
      other -> other
    end
  end

  # A read shows its value once it has one, also while it is read again.
  defp view(%Read{value: {:refused, refusal}}), do: {:refused, refusal}
  defp view(%Read{state: :error}), do: :unavailable
  defp view(%Read{read_at: nil}), do: :loading
  defp view(%Read{value: value}), do: {:ready, value}

  defp title(:siwa_overview, _screen), do: "Overview"
  defp title(:siwa_sites, _screen), do: "Sites"
  defp title(:siwa_settings, _screen), do: "Settings"
  defp title(:siwa_billing, _screen), do: "Billing"
  defp title(:siwa_site, {:site, %{site: site}}), do: site["name"]
  defp title(:siwa_site, _screen), do: "Site"

  defp tip(:siwa_overview),
    do: "Your company's billing period: the agents counted, the fee so far and your cap."

  defp tip(:siwa_settings), do: "Your company's name, its owner and where to get help."
  defp tip(:siwa_billing), do: "Your company's plan and its invoices."

  defp tip(:siwa_site),
    do: "This site's handle, addresses, proof and keys, and how to check an agent."

  defp tip(_sites),
    do: "The sites where agents sign in with SIWA. Each has its own handle, addresses and keys."

  attr :myself, :any, required: true

  defp retry(assigns) do
    ~H"""
    <P.button type="button" variant="secondary" arrow={false} phx-click="retry" phx-target={@myself}>
      Try again
    </P.button>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :errors, :map, default: nil
  attr :notice, :any, default: nil
  attr :event, :string, required: true
  attr :busy, :boolean, required: true
  attr :myself, :any, required: true
  slot :inner_block, required: true

  defp company_form(assigns) do
    ~H"""
    <.form
      for={@form}
      id="siwa-company-form"
      class="siwa-form"
      phx-change="draft"
      phx-submit={@event}
      phx-target={@myself}
    >
      <P.field
        :let={field}
        id="siwa-company-name"
        label="Name"
        errors={field_errors(@errors, "name")}
      >
        <input
          id={field.id}
          name={@form[:name].name}
          value={@form[:name].value}
          maxlength="100"
          autocomplete="organization"
          phx-debounce="blur"
          aria-invalid={field.aria_invalid}
          aria-describedby={field.described_by}
        />
        <:hint>Up to 100 characters.</:hint>
      </P.field>
      <div class="siwa-actions">
        <P.button type="submit" disabled={@busy} phx-disable-with="Saving…">
          {render_slot(@inner_block)}
        </P.button>
      </div>
      <.notice id="siwa-company-notice" notice={@notice} />
    </.form>
    """
  end

  attr :customer, :map, required: true

  attr :usage, :map,
    default: nil,
    doc: "the billing period running now; nil before billing starts"

  attr :agents, Read, required: true
  attr :more, Read, required: true
  attr :rows, :any, required: true, doc: "the agents stream"
  attr :next, :string, default: nil
  attr :drafts, :map, required: true
  attr :errors, :map, required: true
  attr :notices, :map, required: true
  attr :pending, :list, required: true
  attr :myself, :any, required: true

  defp overview(assigns) do
    ~H"""
    <section
      :if={is_nil(@usage)}
      id="siwa-period-panel"
      class="account-panel"
      aria-labelledby="siwa-period-title"
    >
      <div class="siwa-head">
        <h2 id="siwa-period-title">Period</h2>
        <P.status>Not started</P.status>
      </div>
      <p class="rg-muted">
        Practice sites are never counted or billed. Once billing starts, each agent that signs in
        to one of your production sites counts once a period, and this page shows the period, its
        agents and the fee so far.
      </p>
      <div class="siwa-actions">
        <.link
          id="siwa-period-billing"
          patch={~p"/siwa/billing"}
          class="rg-button rg-button--secondary rg-button--no-arrow"
        >
          <span class="rg-button__label">Billing</span>
        </.link>
        <.link patch={~p"/siwa/sites"} class="rg-button rg-button--secondary rg-button--no-arrow">
          <span class="rg-button__label">View sites</span>
        </.link>
      </div>
    </section>

    <section
      :if={@usage}
      id="siwa-usage"
      class="account-panel siwa-usage siwa-halo"
      aria-labelledby="siwa-usage-title"
      phx-hook="SiwaHalo"
      phx-mounted={JS.ignore_attributes(["data-siwa-halo-ready"])}
      data-halo-tone={usage_halo_tone(@customer, @usage)}
      data-halo-energy={usage_halo_energy(@usage)}
    >
      <.halo_stage id="siwa-usage-halo" />
      <div class="siwa-title-row">
        <h2 id="siwa-usage-title">Usage</h2>
        <P.tip id="siwa-tip-usage" label="About monthly usage">
          Unique agents verified on production sites this UTC period. The first 500/mo are free;
          practice sites never count.
        </P.tip>
      </div>
      <p class="rg-muted">
        This period runs <span id="siwa-period" class="siwa-period">{period(@usage)}</span>.
        Dates are in UTC.
      </p>
      <dl
        id="siwa-stats"
        class="siwa-stats"
        phx-hook="MotionCount"
        data-variant={Motion.standard("count")}
      >
        <div class="siwa-stat siwa-stat--wide">
          <dt>Agents</dt>
          <dd>
            <P.figure
              id="siwa-agents-count"
              class="siwa-stat__value"
              value={count(@usage["activeAgents"])}
            />
            <span class="siwa-stat__note">{included(@usage)}</span>
            <span class="siwa-meter" aria-hidden="true">
              <span class="siwa-meter__fill" style={"--siwa-used: #{used(@usage) / 100}"}></span>
            </span>
          </dd>
        </div>
        <div class="siwa-stat">
          <dt>Fee</dt>
          <dd>
            <P.figure id="siwa-fee" class="siwa-stat__value" value={money(@usage["feeCents"])} />
            <span class="siwa-stat__note">So far, before tax</span>
          </dd>
        </div>
        <div class="siwa-stat">
          <dt>Cap</dt>
          <dd>
            <P.figure
              :if={@customer["capCents"]}
              id="siwa-cap"
              class="siwa-stat__value"
              value={money(@customer["capCents"])}
            />
            <span :if={is_nil(@customer["capCents"])} id="siwa-cap" class="siwa-stat__value">
              None
            </span>
            <span class="siwa-stat__note">{reach(@customer, @usage)}</span>
          </dd>
        </div>
      </dl>
    </section>

    <section id="siwa-cap-panel" class="account-panel" aria-labelledby="siwa-cap-title">
      <div class="siwa-title-row">
        <h2 id="siwa-cap-title">Cap</h2>
        <P.tip id="siwa-tip-cap" label="About spend caps">
          Hard stop before tax. Once reached, new agents are refused while already-counted agents
          keep signing in until the next period.
        </P.tip>
      </div>
      <p class="rg-muted">
        The most your SIWA fees can reach in one billing period, before tax. Once they reach it, new
        agents can't sign in to your production sites until the next period. Agents already counted
        still can.
      </p>
      <.form
        :let={cap}
        for={form(@drafts, "cap", %{"amount" => dollars(@customer["capCents"])})}
        id="siwa-cap-form"
        class="siwa-form"
        phx-change="draft"
        phx-submit="set_cap"
        phx-target={@myself}
      >
        <P.field :let={field} id="siwa-cap-amount" label="Amount" errors={cap_errors(@errors)}>
          <span class="siwa-money">
            <span class="siwa-money__sign" aria-hidden="true">$</span>
            <input
              id={field.id}
              name={cap[:amount].name}
              value={cap[:amount].value}
              maxlength="24"
              inputmode="decimal"
              autocomplete="off"
              placeholder="No cap"
              phx-debounce="blur"
              aria-invalid={field.aria_invalid}
              aria-describedby={field.described_by}
            />
          </span>
          <:hint>
            In US dollars, at least {money(least_cap(@usage))}. Set 0 to cap at the 500 free agents.
          </:hint>
        </P.field>
        <div class="siwa-actions">
          <P.button type="submit" disabled={pending?(@pending, :set_cap)} phx-disable-with="Saving…">
            Save
          </P.button>
          <P.button
            :if={@customer["capCents"]}
            id="siwa-cap-remove"
            type="button"
            variant="quiet"
            arrow={false}
            disabled={pending?(@pending, :set_cap)}
            phx-click="remove_cap"
            phx-target={@myself}
            data-confirm="Remove the cap? Your SIWA fees then have no limit in a period."
            data-confirm-action="Remove"
          >
            Remove cap
          </P.button>
        </div>
        <.notice id="siwa-cap-notice" notice={@notices["cap"]} />
      </.form>
    </section>

    <section
      :if={@usage}
      id="siwa-agents-panel"
      class="account-panel"
      aria-labelledby="siwa-agents-title"
    >
      <h2 id="siwa-agents-title">Agents</h2>
      <p class="rg-muted">
        Each agent counts once a period, from its first sign-in to one of your production sites.
      </p>
      <p :if={@usage["activeAgents"] == 0} id="siwa-agents-none" class="rg-muted">
        No agents yet this period.
      </p>
      <.agent_list
        :if={@usage["activeAgents"] > 0}
        agents={@agents}
        more={@more}
        rows={@rows}
        next={@next}
        myself={@myself}
      />
    </section>
    """
  end

  attr :agents, Read, required: true
  attr :more, Read, required: true
  attr :rows, :any, required: true
  attr :next, :string, default: nil
  attr :myself, :any, required: true

  defp agent_list(assigns) do
    ~H"""
    <P.waiting id="siwa-agents-box" state={box(@agents)} class="siwa-agents-box">
      <div class="siwa-agents__head" aria-hidden="true">
        <span>Agent</span>
        <span>Chain</span>
        <span>Site</span>
        <span>First seen</span>
      </div>
      <ul id="siwa-agents" class="siwa-agents" phx-update="stream">
        <li :for={{dom_id, agent} <- @rows} id={dom_id} class="siwa-agents__row">
          <P.address
            id={"#{dom_id}-wallet"}
            class="siwa-agents__agent"
            address={agent.address}
            chain={agent.chain}
          />
          <span class="siwa-agents__cell">
            <span class="visually-hidden">Chain</span>
            {agent.chain_name}
          </span>
          <span class="siwa-agents__cell">
            <span class="visually-hidden">Site</span>
            <bdi :if={agent.site}>{agent.site}</bdi>
            <span :if={is_nil(agent.site)} class="rg-muted">Archived site</span>
          </span>
          <span class="siwa-agents__cell">
            <span class="visually-hidden">First seen</span>
            <time datetime={DateTime.to_iso8601(agent.at)}>{date(agent.at)}</time>
            <span
              :if={is_integer(agent.verified_requests) and agent.verified_requests > 0}
              class="siwa-agents__meta"
            >
              · {req_count(agent.verified_requests)}
            </span>
          </span>
          <div :if={agent_signals?(agent)} class="siwa-agents__signals">
            <P.status :if={agent.effective_policy in ["hybrid_both", "pq_only"]} tone="info">
              {if agent.effective_policy == "pq_only", do: "PQ-only", else: "PQ hybrid"}
            </P.status>
            <P.status
              :if={agent.agent_book}
              tone="success"
              title={agent.agent_book["humanId"]}
            >
              AgentBook · {short_id(agent.agent_book["humanId"])}
            </P.status>
            <P.status
              :if={agent.erc8004}
              tone="info"
              title={"ERC-8004 · #{agent.erc8004["agentId"]}"}
            >
              ERC-8004 · {agent.erc8004["agentId"]}
            </P.status>
            <P.status
              :if={agent.hello_card}
              tone="info"
              title={hello_card_label(agent.hello_card)}
            >
              {hello_card_label(agent.hello_card)}
            </P.status>
          </div>
        </li>
      </ul>
      <:retry>
        <P.button
          type="button"
          variant="secondary"
          arrow={false}
          phx-click="list_agents"
          phx-target={@myself}
        >
          Try again
        </P.button>
      </:retry>
    </P.waiting>
    <div :if={@next && box(@agents) == :ready} class="siwa-actions">
      <P.button
        id="siwa-agents-more"
        type="button"
        variant="secondary"
        arrow={false}
        disabled={@more.state == :loading}
        phx-click="more_agents"
        phx-target={@myself}
      >
        More
      </P.button>
    </div>
    <P.notice :if={@more.state in [:error, :stale]} id="siwa-agents-failed" tone="error">
      The next agents couldn't be loaded. Press More to try again.
    </P.notice>
    <.notice id="siwa-agents-notice" notice={refusal(@agents) || refusal(@more)} />
    """
  end

  # The list's box waits for the first page, and says when it couldn't be read,
  # with Try again in place of rows from before.
  defp box(%Read{state: state}) when state in [:idle, :loading], do: :loading
  defp box(%Read{state: state}) when state in [:error, :stale], do: :error
  defp box(%Read{}), do: :ready

  defp refusal(%Read{value: {:refused, refusal}}), do: {:error, refusal_words(refusal)}
  defp refusal(%Read{}), do: nil

  attr :plan, :any, required: true, doc: "the Billing state, `plan/1`"
  attr :invoices, Read, required: true
  attr :more, Read, required: true
  attr :rows, :any, required: true, doc: "the invoices stream"
  attr :next, :string, default: nil
  attr :notice, :any, default: nil
  attr :pending, :list, default: []
  attr :myself, :any, required: true

  defp billing(assigns) do
    ~H"""
    <section
      id="siwa-plan"
      class="account-panel siwa-halo"
      aria-labelledby="siwa-plan-title"
      data-plan={plan_name(@plan)}
      phx-hook="SiwaHalo"
      phx-mounted={JS.ignore_attributes(["data-siwa-halo-ready"])}
      data-halo-tone={plan_halo_tone(@plan)}
      data-halo-energy={if match?({:running, _}, @plan), do: "0.45", else: "0.2"}
    >
      <.halo_stage id="siwa-plan-halo" />
      <div class="siwa-head">
        <h2 id="siwa-plan-title">Plan</h2>
        <.plan_status plan={@plan} />
      </div>
      <%= case @plan do %>
        <% :off -> %>
          <p class="rg-muted">Billing is unavailable.</p>
        <% :internal -> %>
          <p class="rg-muted">Your company isn't billed.</p>
        <% :subscribe -> %>
          <.price />
          <p class="rg-muted">
            Production sites take no agents until you subscribe. Practice sites are never billed.
          </p>
          <div class="siwa-actions">
            <P.button
              id="siwa-subscribe"
              type="button"
              disabled={pending?(@pending, :checkout)}
              phx-click="subscribe"
              phx-target={@myself}
              phx-disable-with="Opening…"
            >
              Subscribe
            </P.button>
            <span class="rg-muted">You'll pay on Stripe.</span>
          </div>
        <% {:running, status} -> %>
          <.price />
          <P.notice :if={status == "past_due"} id="siwa-past-due" tone="warning">
            Your last payment failed. Press Manage to update your card.
          </P.notice>
          <div class="siwa-actions">
            <P.button
              id="siwa-manage"
              type="button"
              variant="secondary"
              disabled={pending?(@pending, :portal)}
              phx-click="manage"
              phx-target={@myself}
              phx-disable-with="Opening…"
            >
              Manage
            </P.button>
            <span class="rg-muted">Opens Stripe.</span>
          </div>
      <% end %>
      <.notice id="siwa-billing-notice" notice={@notice} />
    </section>

    <section
      :if={match?({:running, _status}, @plan)}
      id="siwa-invoices-panel"
      class="account-panel"
      aria-labelledby="siwa-invoices-title"
    >
      <h2 id="siwa-invoices-title">Invoices</h2>
      <p :if={@invoices.state == :empty} id="siwa-invoices-none" class="rg-muted">
        No invoices yet.
      </p>
      <.invoice_list
        :if={@invoices.state != :empty}
        invoices={@invoices}
        more={@more}
        rows={@rows}
        next={@next}
        myself={@myself}
      />
    </section>
    """
  end

  defp plan_name({:running, status}), do: status
  defp plan_name(plan), do: Atom.to_string(plan)

  attr :plan, :any, required: true

  defp plan_status(%{plan: {:running, "active"}} = assigns),
    do: ~H|<P.status tone="success">Active</P.status>|

  defp plan_status(%{plan: {:running, "trialing"}} = assigns),
    do: ~H|<P.status tone="info">Trial</P.status>|

  defp plan_status(%{plan: {:running, "past_due"}} = assigns),
    do: ~H|<P.status tone="warning">Past due</P.status>|

  defp plan_status(assigns), do: ~H""

  # The one SIWA price, in one figure and one line.
  defp price(assigns) do
    assigns =
      assign(assigns,
        base: money(@least_cap),
        included: count(@included_agents),
        each: money(@agent_cents)
      )

    ~H"""
    <p>
      <span id="siwa-price" class="siwa-stat__value">{@base}</span>
      <span class="siwa-stat__note">first {@included} active agents / month</span>
    </p>
    <p class="rg-muted">
      Free up to {@included} active agents a month with a card on file, then {@each} for each active
      agent after. Set a $0.00 spend cap on Overview to never pay past the free tier.
    </p>
    """
  end

  attr :invoices, Read, required: true
  attr :more, Read, required: true
  attr :rows, :any, required: true
  attr :next, :string, default: nil
  attr :myself, :any, required: true

  defp invoice_list(assigns) do
    ~H"""
    <P.waiting id="siwa-invoices-box" state={box(@invoices)} class="siwa-invoices-box">
      <div class="siwa-invoices__head" aria-hidden="true">
        <span>Date</span>
        <span>Agents</span>
        <span>Total</span>
        <span>Invoice</span>
      </div>
      <ul id="siwa-invoices" class="siwa-invoices" phx-update="stream">
        <li :for={{dom_id, invoice} <- @rows} id={dom_id} class="siwa-invoices__row">
          <time class="siwa-invoices__date" datetime={DateTime.to_iso8601(invoice.at)}>
            {date(invoice.at)}
          </time>
          <span class="siwa-invoices__cell">{agent_count(invoice.agents)}</span>
          <span class="siwa-invoices__cell">
            <span class="visually-hidden">Total</span>
            {money(invoice.total)}
          </span>
          <span :if={invoice.url} class="siwa-invoices__cell">
            <a
              id={"#{dom_id}-link"}
              class="siwa-link"
              href={invoice.url}
              target="_blank"
              rel="noopener noreferrer"
              aria-label={"View the invoice of #{date(invoice.at)}"}
            >
              View
            </a>
          </span>
        </li>
      </ul>
      <:retry>
        <P.button
          type="button"
          variant="secondary"
          arrow={false}
          phx-click="list_invoices"
          phx-target={@myself}
        >
          Try again
        </P.button>
      </:retry>
    </P.waiting>
    <div :if={@next && box(@invoices) == :ready} class="siwa-actions">
      <P.button
        id="siwa-invoices-more"
        type="button"
        variant="secondary"
        arrow={false}
        disabled={@more.state == :loading}
        phx-click="more_invoices"
        phx-target={@myself}
      >
        More
      </P.button>
    </div>
    <P.notice :if={@more.state in [:error, :stale]} id="siwa-invoices-failed" tone="error">
      The next invoices couldn't be loaded. Press More to try again.
    </P.notice>
    <.notice id="siwa-invoices-notice" notice={refusal(@invoices) || refusal(@more)} />
    """
  end

  attr :customer, :map, required: true
  attr :owner, :map, required: true, doc: "`owner_summary/1`"
  attr :drafts, :map, required: true
  attr :errors, :map, required: true
  attr :notices, :map, required: true
  attr :pending, :list, required: true
  attr :myself, :any, required: true

  defp settings(assigns) do
    ~H"""
    <section class="account-panel" aria-labelledby="siwa-company-title">
      <h2 id="siwa-company-title">Company</h2>
      <.company_form
        form={form(@drafts, "company", %{"name" => @customer["name"]})}
        errors={@errors["company"]}
        notice={@notices["company"]}
        event="update_company"
        busy={pending?(@pending, :update_company)}
        myself={@myself}
      >
        Save
      </.company_form>
    </section>

    <section class="account-panel account-details" aria-labelledby="siwa-owner-title">
      <h2 id="siwa-owner-title">Owner</h2>
      <dl>
        <div :if={@owner.name}>
          <dt>Name</dt>
          <dd id="siwa-owner-name"><bdi>{@owner.name}</bdi></dd>
        </div>
        <div :if={@owner.wallet}>
          <dt>Wallet</dt>
          <dd>
            <P.address id="siwa-owner-wallet" address={@owner.wallet} label={@owner.ens_name} />
          </dd>
        </div>
      </dl>
    </section>

    <section class="account-panel" aria-labelledby="siwa-support-title">
      <h2 id="siwa-support-title">Support</h2>
      <p>
        Questions about SIWA? Write to <a
          id="siwa-support"
          class="siwa-link"
          href="mailto:build@regents.sh"
        >build@regents.sh</a>.
      </p>
    </section>
    """
  end

  attr :sites, :list, required: true
  attr :adding, :boolean, required: true
  attr :practice, :boolean, required: true, doc: "the New site form makes a practice site"
  attr :drafts, :map, required: true
  attr :errors, :map, required: true
  attr :notices, :map, required: true
  attr :pending, :list, required: true
  attr :myself, :any, required: true

  defp sites(assigns) do
    ~H"""
    <section :if={@sites != []} class="account-panel" aria-labelledby="page-title">
      <ul id="siwa-sites" class="siwa-sites">
        <li class="siwa-sites__head" aria-hidden="true">
          <span>Name</span>
          <span>Handle</span>
          <span>Proof</span>
        </li>
        <li :for={site <- @sites} id={"siwa-site-#{site["id"]}"}>
          <.link patch={~p"/siwa/sites/#{site["id"]}"} class="siwa-sites__row">
            <span class="siwa-sites__site">
              <bdi class="siwa-sites__name">{site["name"]}</bdi>
              <P.status :if={practice?(site)} id={"siwa-site-#{site["id"]}-practice"}>
                Practice
              </P.status>
            </span>
            <span class="siwa-sites__cell">
              <span class="siwa-sites__label">Handle</span>
              <code>{site["audience"]}</code>
            </span>
            <span class="siwa-sites__cell">
              <span class="siwa-sites__label">Proof</span>
              <.proof site={site} />
            </span>
          </.link>
        </li>
      </ul>
    </section>

    <section
      :if={@adding or @sites == []}
      id="siwa-new-site"
      class="account-panel"
      aria-labelledby="siwa-new-site-title"
      data-kind={if @practice, do: "practice", else: "live"}
    >
      <h2 id="siwa-new-site-title">{if @practice, do: "Practice site", else: "New site"}</h2>
      <div
        :if={@sites == []}
        id="siwa-mode-tabs"
        class="siwa-segment siwa-mode-tabs"
        role="group"
        aria-label="Site environment"
        phx-hook="SiwaSegment"
        phx-mounted={JS.ignore_attributes(["data-segment-ready"])}
        data-active={if @practice, do: "practice", else: "live"}
      >
        <span
          id="siwa-mode-segment-indicator"
          class="siwa-segment__indicator"
          data-segment-indicator
          aria-hidden="true"
        ></span>
        <button
          id="siwa-start-practice"
          type="button"
          class="siwa-segment__btn"
          data-segment-item
          data-active={@practice && "true"}
          aria-pressed={to_string(@practice)}
          phx-click="practice_site"
          phx-target={@myself}
        >
          Start free on localhost
        </button>
        <button
          id="siwa-start-live"
          type="button"
          class="siwa-segment__btn"
          data-segment-item
          data-active={!@practice && "true"}
          aria-pressed={to_string(!@practice)}
          phx-click="live_site"
          phx-target={@myself}
        >
          Production https:// site
        </button>
      </div>
      <p class="rg-muted">
        <%= cond do %>
          <% @practice -> %>
            Test SIWA locally on <code>http://localhost</code> in two minutes — instant test server
            key, no domain proof file, and no card needed.
          <% @sites == [] -> %>
            Add your first production site (first 500 active agents/month free with a card on file),
            or switch to a localhost Practice site to test immediately without a card.
          <% true -> %>
            Agents sign in to it with SIWA.
        <% end %>
      </p>
      <.site_form
        form={form(@drafts, "site", %{})}
        practice={@practice}
        errors={@errors["site"]}
        notice={@notices["site"]}
        busy={pending?(@pending, :create_site)}
        cancel={@sites != []}
        myself={@myself}
      />
      <p class="siwa-switch">
        <P.button
          id="siwa-site-kind"
          type="button"
          variant="quiet"
          arrow={false}
          phx-click={if @practice, do: "live_site", else: "practice_site"}
          phx-target={@myself}
        >
          {if @practice, do: "Production site", else: "Practice site"}
        </P.button>
      </p>
    </section>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :practice, :boolean, required: true
  attr :errors, :map, default: nil
  attr :notice, :any, default: nil
  attr :busy, :boolean, required: true
  attr :cancel, :boolean, required: true
  attr :myself, :any, required: true

  defp site_form(assigns) do
    ~H"""
    <.form
      for={@form}
      id="siwa-site-form"
      class="siwa-form"
      phx-change="draft"
      phx-submit="create_site"
      phx-target={@myself}
    >
      <P.field :let={field} id="siwa-site-name" label="Name" errors={field_errors(@errors, "name")}>
        <input
          id={field.id}
          name={@form[:name].name}
          value={@form[:name].value}
          maxlength="100"
          autocomplete="off"
          phx-debounce="200"
          aria-invalid={field.aria_invalid}
          aria-describedby={field.described_by}
        />
        <:hint>What your team calls it, up to 100 characters.</:hint>
      </P.field>
      <P.field
        :let={field}
        id="siwa-site-origins"
        label="Address"
        errors={field_errors(@errors, "origins")}
      >
        <input
          id={field.id}
          name={@form[:origins].name}
          value={@form[:origins].value}
          maxlength="255"
          inputmode="url"
          autocomplete="url"
          autocapitalize="none"
          spellcheck="false"
          phx-debounce="blur"
          aria-invalid={field.aria_invalid}
          aria-describedby={field.described_by}
        />
        <:hint :if={@practice}>Such as http://localhost:4000.</:hint>
        <:hint :if={!@practice}>Such as https://example.com.</:hint>
      </P.field>
      <P.field
        :let={field}
        id="siwa-site-audience"
        label="Handle"
        errors={field_errors(@errors, "audience")}
      >
        <input
          id={field.id}
          name={@form[:audience].name}
          value={@form[:audience].value}
          maxlength="64"
          autocomplete="off"
          autocapitalize="none"
          spellcheck="false"
          phx-debounce="blur"
          aria-invalid={field.aria_invalid}
          aria-describedby={field.described_by}
        />
        <:hint>The site's short name. It can never change or be used again.</:hint>
      </P.field>
      <div class="siwa-actions">
        <P.button id="siwa-site-submit" type="submit" disabled={@busy} phx-disable-with="Adding…">
          Add site
        </P.button>
        <P.button
          :if={@cancel}
          id="siwa-site-cancel"
          type="button"
          variant="quiet"
          arrow={false}
          phx-click="cancel_site"
          phx-target={@myself}
        >
          Cancel
        </P.button>
      </div>
      <.notice id="siwa-site-notice" notice={@notice} />
    </.form>
    """
  end

  attr :site, :map, required: true
  attr :keys, :list, required: true
  attr :blocked, :list, default: []
  attr :events, :list, default: []
  attr :site_agents, :list, default: []
  attr :stats, :map, default: nil
  attr :section_errors, :map, default: %{}
  attr :stats_days, :integer, default: 30
  attr :selected_agent, :string, default: nil
  attr :revealed, :map, default: nil
  attr :drafts, :map, required: true
  attr :errors, :map, required: true
  attr :notices, :map, required: true
  attr :pending, :list, required: true
  attr :myself, :any, required: true

  defp site(assigns) do
    assigns =
      assign(assigns,
        policies: assigns.site["policies"] || %{},
        blocked_subjects: blocked_set(assigns.blocked, ["subject"]),
        blocked_humans: blocked_set(assigns.blocked, ["human", "human_id"])
      )

    ~H"""
    <section
      id="siwa-summary"
      class="account-panel account-details siwa-halo"
      aria-labelledby="siwa-summary-title"
      phx-hook="SiwaHalo"
      phx-mounted={JS.ignore_attributes(["data-siwa-halo-ready"])}
      data-halo-tone={site_halo_tone(@site)}
      data-halo-energy="0.35"
    >
      <.halo_stage id="siwa-summary-halo" />
      <div class="siwa-head">
        <h2 id="siwa-summary-title">Summary</h2>
        <P.status :if={practice?(@site)} id="siwa-practice">Practice</P.status>
      </div>
      <dl>
        <div>
          <dt>Handle</dt>
          <dd class="siwa-inline">
            <code id="siwa-audience">{@site["audience"]}</code>
            <P.copy_icon
              :if={present?(@site["audience"])}
              id="siwa-audience-copy"
              text={@site["audience"]}
              label="Copy the handle"
            />
          </dd>
        </div>
        <div :if={practice?(@site)}>
          <dt>Agent request</dt>
          <dd class="siwa-inline">
            <code id="siwa-agent-request">{agent_request(@site)}</code>
            <P.copy_icon
              id="siwa-agent-request-copy"
              target="siwa-agent-request"
              label="Copy the command"
            />
          </dd>
        </div>
        <div>
          <dt>Proof</dt>
          <dd><.proof site={@site} /></dd>
        </div>
        <div :if={present?(day(@site["createdAt"]))}>
          <dt>Made</dt>
          <dd>{day(@site["createdAt"])}</dd>
        </div>
      </dl>
    </section>

    <.site_stats_panel
      :if={@stats || @section_errors[:stats]}
      stats={@stats}
      load_error={@section_errors[:stats]}
      days={@stats_days}
      notice={@notices["stats"]}
      busy={pending?(@pending, :load_site_stats)}
      myself={@myself}
    />

    <.site_agents_panel
      agents={@site_agents}
      load_error={@section_errors[:site_agents]}
      selected={@selected_agent}
      blocked_subjects={@blocked_subjects}
      blocked_humans={@blocked_humans}
      notice={@notices["site_agents"]}
      busy={pending?(@pending, :refresh_site_agents)}
      block_busy={pending?(@pending, :block_agent)}
      myself={@myself}
    />

    <.origin_proof
      :if={@site["originProof"]}
      proof={@site["originProof"]}
      origins={@site["origins"]}
      notice={@notices["proof"]}
      busy={pending?(@pending, :check_proof)}
      myself={@myself}
    />

    <section class="account-panel" aria-labelledby="siwa-details-title">
      <h2 id="siwa-details-title">Details</h2>
      <.form
        :let={details}
        for={form(@drafts, "details", %{"name" => @site["name"], "origins" => lines(@site)})}
        id="siwa-details-form"
        class="siwa-form"
        phx-change="draft"
        phx-submit="update_site"
        phx-target={@myself}
      >
        <P.field
          :let={field}
          id="siwa-details-name"
          label="Name"
          errors={field_errors(@errors["details"], "name")}
        >
          <input
            id={field.id}
            name={details[:name].name}
            value={details[:name].value}
            maxlength="100"
            autocomplete="off"
            phx-debounce="blur"
            aria-invalid={field.aria_invalid}
            aria-describedby={field.described_by}
          />
        </P.field>
        <P.field
          :let={field}
          id="siwa-details-origins"
          label="Addresses"
          errors={field_errors(@errors["details"], "origins")}
        >
          <textarea
            id={field.id}
            name={details[:origins].name}
            rows="3"
            maxlength="2600"
            autocapitalize="none"
            spellcheck="false"
            phx-debounce="blur"
            aria-invalid={field.aria_invalid}
            aria-describedby={field.described_by}
          >{Phoenix.HTML.Form.normalize_value("textarea", details[:origins].value)}</textarea>
          <:hint :if={practice?(@site)}>
            One a line, up to 10, each http://localhost and a port.
          </:hint>
          <:hint :if={!practice?(@site)}>One a line, up to 10, each starting with https://.</:hint>
        </P.field>
        <P.notice :if={!practice?(@site)} id="siwa-proof-warning" tone="info">
          Already-proven addresses stay live when you add, remove, or reorder addresses. Only newly
          added addresses require a proof check.
        </P.notice>
        <div class="siwa-actions">
          <P.button
            type="submit"
            disabled={pending?(@pending, :update_site)}
            phx-disable-with="Saving…"
          >
            Save
          </P.button>
        </div>
        <.notice id="siwa-details-notice" notice={@notices["details"]} />
      </.form>
    </section>

    <section
      id="siwa-policies"
      class="account-panel siwa-halo"
      aria-labelledby="siwa-policies-title"
      phx-hook="SiwaHalo"
      phx-mounted={JS.ignore_attributes(["data-siwa-halo-ready"])}
      data-halo-tone={if active_policy_count(@policies) > 0, do: "success", else: "default"}
      data-halo-energy={policy_energy(@policies)}
    >
      <.halo_stage id="siwa-policies-halo" />
      <div class="siwa-title-row">
        <h2 id="siwa-policies-title">Trust policies</h2>
        <P.tip id="siwa-tip-policies" label="About trust policies">
          Evaluated strictly before replay checks or monthly active-agent counting (blocked automatically on denial).
        </P.tip>
      </div>
      <p class="rg-muted">
        Server-enforced gates checked before replay or billing counts. Requests failing an active
        policy receive <code>403</code> with an explicit policy error code.
      </p>
      <ul class="siwa-policies">
        <li
          :for={item <- policy_rows(@policies)}
          id={"siwa-policy-#{item.key}"}
          class="siwa-policies__row"
          data-enabled={item.enabled && "true"}
        >
          <div class="siwa-policies__copy">
            <div class="siwa-policies__title">
              <strong>{item.title}</strong>
              <P.status :if={item.enabled} tone="success">Required</P.status>
              <P.status :if={!item.enabled}>Optional</P.status>
            </div>
            <p class="rg-muted">{item.desc}</p>
          </div>
          <button
            id={"siwa-policy-toggle-#{item.key}"}
            type="button"
            class="siwa-toggle"
            aria-pressed={to_string(item.enabled)}
            data-checked={item.enabled && "true"}
            disabled={pending?(@pending, :update_policies)}
            phx-click="toggle_policy"
            phx-value-policy={item.key}
            phx-target={@myself}
          >
            <span class="siwa-toggle__track" aria-hidden="true">
              <span class="siwa-toggle__thumb"></span>
            </span>
            <span class="siwa-toggle__label">
              {if item.enabled, do: "Disable", else: "Require"}
            </span>
          </button>
        </li>
      </ul>
      <.notice id="siwa-policies-notice" notice={@notices["policies"]} />
    </section>

    <section id="siwa-denylist" class="account-panel" aria-labelledby="siwa-denylist-title">
      <h2 id="siwa-denylist-title">Blocked agents &amp; humans</h2>
      <p class="rg-muted">
        Block a specific agent signing key (<code>eip155:&lt;chain&gt;:&lt;0x…&gt;</code>) or a
        World AgentBook <code>humanId</code>. Blocked callers receive <code>403 agent_blocked</code>
        before replay or monthly active-agent counting.
      </p>
      <.form
        :let={blk}
        for={form(@drafts, "block", %{"kind" => "subject", "value" => "", "reason" => ""})}
        id="siwa-block-form"
        class="siwa-form"
        phx-change="draft"
        phx-submit="block_agent"
        phx-target={@myself}
      >
        <div class="siwa-block-grid">
          <P.field
            :let={field}
            id="siwa-block-kind"
            label="Type"
            errors={field_errors(@errors["block"], "kind")}
          >
            <select
              id={field.id}
              name={blk[:kind].name}
              aria-invalid={field.aria_invalid}
              aria-describedby={field.described_by}
            >
              <option value="subject" selected={blk[:kind].value not in ["human", "human_id"]}>
                Agent subject (eip155:…)
              </option>
              <option value="human" selected={blk[:kind].value in ["human", "human_id"]}>
                World AgentBook humanId
              </option>
            </select>
          </P.field>
          <P.field
            :let={field}
            id="siwa-block-value"
            label="Identifier"
            errors={field_errors(@errors["block"], "value")}
          >
            <input
              id={field.id}
              name={blk[:value].name}
              value={blk[:value].value}
              maxlength="128"
              placeholder="eip155:8453:0x…"
              autocomplete="off"
              autocapitalize="none"
              spellcheck="false"
              aria-invalid={field.aria_invalid}
              aria-describedby={field.described_by}
            />
          </P.field>
        </div>
        <P.field
          :let={field}
          id="siwa-block-reason"
          label="Reason (optional)"
          errors={field_errors(@errors["block"], "reason")}
        >
          <input
            id={field.id}
            name={blk[:reason].name}
            value={blk[:reason].value}
            maxlength="200"
            placeholder="Abusive scraping, compromised key, etc."
            autocomplete="off"
            aria-invalid={field.aria_invalid}
            aria-describedby={field.described_by}
          />
        </P.field>
        <div class="siwa-actions">
          <P.button
            id="siwa-block-submit"
            type="submit"
            variant="secondary"
            arrow={false}
            disabled={pending?(@pending, :block_agent)}
            phx-disable-with="Blocking…"
          >
            Block
          </P.button>
        </div>
        <.notice id="siwa-block-notice" notice={@notices["block"]} />
      </.form>

      <ul :if={@blocked != []} id="siwa-blocked-list" class="siwa-keys">
        <li :for={entry <- @blocked} id={"siwa-blocked-#{entry["id"]}"} class="siwa-keys__row">
          <P.status tone="warning">
            {if entry["kind"] in ["human", "human_id"], do: "Human ID", else: "Agent"}
          </P.status>
          <code class="siwa-blocked__value">{entry["value"]}</code>
          <span
            :if={present?(entry["reason"]) or present?(day(entry["createdAt"]))}
            class="siwa-keys__dates rg-muted"
          >
            <bdi :if={present?(entry["reason"])}>{entry["reason"]}</bdi><span :if={
              present?(entry["reason"]) and present?(day(entry["createdAt"]))
            }> · </span><span :if={present?(day(entry["createdAt"]))}>Added {day(entry["createdAt"])}</span>
          </span>
          <P.button
            id={"siwa-unblock-#{entry["id"]}"}
            type="button"
            variant="quiet"
            arrow={false}
            disabled={{:unblock_agent, @site["id"], entry["id"]} in @pending}
            phx-click="unblock_agent"
            phx-value-id={entry["id"]}
            phx-target={@myself}
          >
            Unblock
          </P.button>
        </li>
      </ul>
      <P.notice
        :if={@blocked == [] && @section_errors[:blocked]}
        id="siwa-blocked-load-error"
        tone="error"
      >
        {@section_errors[:blocked]}
      </P.notice>
      <p :if={@blocked == [] && !@section_errors[:blocked]} class="rg-muted">
        No blocked agents or human IDs on this site.
      </p>
    </section>

    <section id="siwa-events" class="account-panel" aria-labelledby="siwa-events-title">
      <div class="siwa-head">
        <div class="siwa-title-row">
          <h2 id="siwa-events-title">Live Request Inspector</h2>
          <P.tip id="siwa-tip-events" label="About request metadata">
            Metadata only — query strings, request bodies, and raw signatures are never persisted;
            rows auto-prune after 7 days.
          </P.tip>
        </div>
        <P.button
          id="siwa-events-refresh"
          type="button"
          variant="secondary"
          arrow={false}
          disabled={pending?(@pending, :refresh_events)}
          phx-click="refresh_events"
          phx-target={@myself}
        >
          Refresh
        </P.button>
      </div>
      <p class="rg-muted">
        Recent verification attempts for this site (last 25; metadata only — query strings, bodies,
        and raw signatures are never stored; auto-pruned after 7 days).
      </p>
      <ul
        :if={@events != []}
        id="siwa-events-list"
        class="siwa-events"
        phx-hook="SiwaRefreshList"
      >
        <li
          :for={ev <- @events}
          id={"siwa-event-#{ev["id"]}"}
          class="siwa-events__row"
          data-outcome={event_kind_name(ev)}
        >
          <div class="siwa-events__top">
            <P.status tone={event_tone(ev)} class="siwa-events__badge">
              <Icons.icon name={event_icon(ev)} class="siwa-events__icon" />
              <span>{ev["httpStatus"]} {event_label(ev)}</span>
            </P.status>
            <code class="siwa-events__req">
              {ev["method"]} {ev["path"]}
            </code>
            <span :if={ev["errorCode"]} class="siwa-events__code">
              <code>{ev["errorCode"]}</code>
            </span>
            <span
              :if={is_integer(ev["latencyMs"]) or present?(short_time(ev["recordedAt"]))}
              class="siwa-events__meta rg-muted"
            >
              <span :if={is_integer(ev["latencyMs"])}>{count(ev["latencyMs"])} ms</span><span :if={
                is_integer(ev["latencyMs"]) and present?(short_time(ev["recordedAt"]))
              }> · </span>{short_time(ev["recordedAt"])}
            </span>
          </div>
          <div class="siwa-events__sub">
            <code :if={ev["subject"]} class="siwa-events__subject">{ev["subject"]}</code>
            <span :if={is_nil(ev["subject"])} class="rg-muted">Unauthenticated caller</span>
            <span class="siwa-events__tags">
              <P.status :if={ev["effectivePolicy"] in ["hybrid_both", "pq_only"]} tone="info">
                {if ev["effectivePolicy"] == "pq_only", do: "PQ-only", else: "PQ hybrid"}
              </P.status>
              <P.status
                :if={ev["hasAgentBook"]}
                tone="success"
                title={ev["agentBookHumanId"]}
              >
                {if present?(ev["agentBookHumanId"]),
                  do: "AgentBook · #{short_id(ev["agentBookHumanId"])}",
                  else: "AgentBook"}
              </P.status>
              <P.status
                :if={ev["hasErc8004"]}
                tone="info"
                title={
                  if present?(ev["erc8004AgentId"]),
                    do: "ERC-8004 · #{ev["erc8004AgentId"]}",
                    else: "ERC-8004"
                }
              >
                {if present?(ev["erc8004AgentId"]),
                  do: "ERC-8004 · #{ev["erc8004AgentId"]}",
                  else: "ERC-8004"}
              </P.status>
              <P.status
                :if={ev["helloCard"]}
                tone="info"
                title={hello_card_label(ev["helloCard"])}
              >
                {hello_card_label(ev["helloCard"])}
              </P.status>
            </span>
            <P.button
              :if={is_binary(ev["subject"]) and not blocked_member?(@blocked_subjects, ev["subject"])}
              id={"siwa-event-block-#{ev["id"]}"}
              type="button"
              variant="quiet"
              arrow={false}
              disabled={pending?(@pending, :block_agent)}
              phx-click="quick_block_subject"
              phx-value-subject={ev["subject"]}
              phx-target={@myself}
            >
              Block agent
            </P.button>
            <P.button
              :if={
                is_binary(ev["agentBookHumanId"]) and
                  not blocked_member?(@blocked_humans, ev["agentBookHumanId"])
              }
              id={"siwa-event-block-human-#{ev["id"]}"}
              type="button"
              variant="quiet"
              arrow={false}
              disabled={pending?(@pending, :block_agent)}
              phx-click="quick_block_human"
              phx-value-human={ev["agentBookHumanId"]}
              phx-target={@myself}
            >
              Block human
            </P.button>
          </div>
        </li>
      </ul>
      <P.notice
        :if={@events == [] && @section_errors[:events]}
        id="siwa-events-load-error"
        tone="error"
      >
        {@section_errors[:events]}
      </P.notice>
      <p :if={@events == [] && !@section_errors[:events]} class="rg-muted">
        No verification events recorded yet. Send a signed request to this site and press Refresh.
      </p>
      <.notice id="siwa-events-notice" notice={@notices["events"]} />
    </section>

    <section class="account-panel" aria-labelledby="siwa-keys-title">
      <div class="siwa-head">
        <h2 id="siwa-keys-title">Keys</h2>
        <P.button
          id="siwa-make-key"
          type="button"
          variant="secondary"
          arrow={false}
          disabled={pending?(@pending, :make_key)}
          phx-click="make_key"
          phx-target={@myself}
        >
          New key
        </P.button>
      </div>
      <p class="rg-muted">Keys let your site's server talk to SIWA. Up to 5 can be in use at once.</p>
      <div :if={@revealed} id="siwa-key-reveal" class="siwa-reveal" phx-hook="SiwaReveal">
        <P.notice tone="warning">Copy this key now. You won't see it again.</P.notice>
        <code id="siwa-key-value" class="siwa-reveal__key" phx-update="ignore"></code>
        <div class="siwa-actions">
          <P.copy_button id="siwa-key-copy" target="siwa-key-value">Copy key</P.copy_button>
          <P.button
            id="siwa-key-done"
            type="button"
            variant="quiet"
            arrow={false}
            phx-click="hide_key"
            phx-target={@myself}
          >
            Done
          </P.button>
        </div>
      </div>
      <ul :if={@keys != []} id="siwa-keys" class="siwa-keys">
        <li :for={key <- @keys} id={"siwa-key-#{key["id"]}"} class="siwa-keys__row">
          <code class="siwa-keys__prefix">{key["prefix"]}…</code>
          <span
            :if={present?(day(key["createdAt"])) or present?(day(key["revokedAt"]))}
            class="siwa-keys__dates rg-muted"
          >
            <span :if={present?(day(key["createdAt"]))}>Made {day(key["createdAt"])}</span><span :if={
              present?(day(key["createdAt"])) and present?(day(key["revokedAt"]))
            }>, </span><span :if={present?(day(key["revokedAt"]))}>revoked {day(key["revokedAt"])}</span>
          </span>
          <P.status :if={key["revokedAt"]}>Revoked</P.status>
          <P.status :if={is_nil(key["revokedAt"])} tone="success">In use</P.status>
          <P.button
            :if={is_nil(key["revokedAt"])}
            id={"siwa-revoke-#{key["id"]}"}
            type="button"
            variant="quiet"
            arrow={false}
            disabled={{:revoke_key, @site["id"], key["id"]} in @pending}
            phx-click="revoke_key"
            phx-value-id={key["id"]}
            phx-target={@myself}
            aria-label={"Revoke the key #{key["prefix"]}"}
            data-confirm={"Revoke the key #{key["prefix"]}…? Your server can't use it again."}
            data-confirm-action="Revoke"
          >
            Revoke
          </P.button>
        </li>
      </ul>
      <p :if={@keys == []} class="rg-muted">No keys yet.</p>
      <.notice id="siwa-keys-notice" notice={@notices["keys"]} />
    </section>

    <section class="account-panel" aria-labelledby="siwa-setup-title">
      <h2 id="siwa-setup-title">Setup</h2>
      <p class="rg-muted">
        When an agent signs a request to your site, send its parts to SIWA, with each header copied
        from the agent's request. SIWA answers with the agent's wallet once the signature checks out.
        Send one of this site's keys with it. The key stays on your server: never give it to a
        browser or an agent.
      </p>
      <pre class="siwa-code" tabindex="0" aria-label="Setup example"><code id="siwa-setup-code">{example(@site)}</code></pre>
      <div class="siwa-actions">
        <P.copy_button id="siwa-setup-copy" target="siwa-setup-code">Copy example</P.copy_button>
        <a
          id="siwa-site-guide"
          class="siwa-link"
          href="https://siwa.regents.sh/websites.md"
          target="_blank"
          rel="noopener"
        >
          Website guide
        </a>
        <a class="siwa-link" href="/siwa/security">Security model</a>
        <a class="siwa-link" href="/siwa/pq">PQ spec</a>
      </div>
    </section>

    <section class="account-panel" aria-labelledby="siwa-archive-title">
      <h2 id="siwa-archive-title">Archive</h2>
      <p class="rg-muted">
        Archiving removes this site and stops its keys at once. Its handle, <code>{@site["audience"]}</code>, stays taken: no site can use it again.
      </p>
      <div class="siwa-actions">
        <P.button
          id="siwa-archive"
          type="button"
          variant="secondary"
          arrow={false}
          disabled={pending?(@pending, :archive)}
          phx-click="archive"
          phx-target={@myself}
          data-confirm={"Archive #{@site["name"]}? Its keys stop working at once, and its handle #{@site["audience"]} stays taken for good."}
          data-confirm-action="Archive"
        >
          Archive site
        </P.button>
      </div>
      <.notice id="siwa-archive-notice" notice={@notices["archive"]} />
    </section>
    """
  end

  attr :site, :map, required: true

  defp proof(assigns) do
    verified =
      case assigns.site["originProof"] do
        %{"verifiedOrigins" => list} when is_list(list) -> list
        %{"state" => "verified"} -> assigns.site["origins"] || []
        _ -> []
      end

    assigns =
      assign(assigns,
        verified_count: length(verified),
        total_count: length(assigns.site["origins"] || [])
      )

    ~H"""
    <%= case @site["originProof"] do %>
      <% %{"state" => "verified"} -> %>
        <P.status tone="success">Proven</P.status>
      <% %{"state" => "unverified"} when @verified_count > 0 -> %>
        <P.status tone="info">Partial ({@verified_count}/{@total_count})</P.status>
      <% %{"state" => "unverified"} -> %>
        <P.status tone="warning">Not proven</P.status>
      <% nil -> %>
        <span class="rg-muted">Not needed</span>
    <% end %>
    """
  end

  attr :proof, :map, required: true, doc: "a production site's `originProof`"
  attr :origins, :list, default: []
  attr :notice, :any, default: nil
  attr :busy, :boolean, required: true
  attr :myself, :any, required: true

  defp origin_proof(assigns) do
    assigns = assign(assigns, origin_rows: origin_proof_rows(assigns.proof, assigns.origins))

    ~H"""
    <section
      id="siwa-proof"
      class="account-panel account-details"
      aria-labelledby="siwa-proof-title"
      data-state={@proof["state"]}
    >
      <div class="siwa-head">
        <div class="siwa-title-row">
          <h2 id="siwa-proof-title">Proof</h2>
          <P.tip id="siwa-tip-proof" label="About per-origin proof">
            Tracked per origin: proven addresses keep serving live traffic while new origins wait
            for a proof check.
          </P.tip>
        </div>
        <P.button
          id="siwa-proof-check"
          type="button"
          variant="secondary"
          arrow={false}
          disabled={@busy}
          phx-click="check_proof"
          phx-target={@myself}
        >
          Check
        </P.button>
      </div>
      <p class="rg-muted">
        Proof is tracked per address: already-proven addresses keep serving live agent traffic while
        you add or verify new ones. Publish a file at each address below containing only the token.
      </p>
      <dl>
        <div :if={present?(@proof["token"])}>
          <dt>Token</dt>
          <dd class="siwa-proof-value">
            <code id="siwa-proof-token">{@proof["token"]}</code>
            <P.copy_icon id="siwa-proof-token-copy" text={@proof["token"]} label="Copy the token" />
          </dd>
        </div>
        <div :if={@origin_rows != []}>
          <dt>Files</dt>
          <dd>
            <ul id="siwa-proof-files" class="siwa-proof-files">
              <li
                :for={row <- @origin_rows}
                id={"siwa-proof-file-#{row.index}"}
                class="siwa-proof-value"
              >
                <P.status :if={row.status == :verified} tone="success">Proven</P.status>
                <P.status :if={row.status == :pending}>Pending</P.status>
                <P.status
                  :if={match?({:failed, _}, row.status)}
                  tone="warning"
                  title={failure(elem(row.status, 1), row.origin)}
                >
                  Failed
                </P.status>
                <code>{row.url}</code>
                <P.copy_icon
                  :if={present?(row.url)}
                  id={"siwa-proof-file-#{row.index}-copy"}
                  text={row.url}
                  label="Copy the file address"
                />
              </li>
            </ul>
          </dd>
        </div>
        <div :if={@proof["checkedAt"]}>
          <dt>Checked</dt>
          <dd>
            <time id="siwa-proof-checked" datetime={@proof["checkedAt"]}>
              {day(@proof["checkedAt"])}
            </time>
          </dd>
        </div>
        <div :if={@proof["verifiedAt"]}>
          <dt>Proven</dt>
          <dd>
            <time id="siwa-proof-proven" datetime={@proof["verifiedAt"]}>
              {day(@proof["verifiedAt"])}
            </time>
          </dd>
        </div>
      </dl>
      <P.notice
        :if={@proof["failureReason"]}
        id="siwa-proof-failure"
        tone="warning"
        data-reason={@proof["failureReason"]}
      >
        {failure(@proof["failureReason"], @proof["failedOrigin"])}
      </P.notice>
      <.notice id="siwa-proof-notice" notice={@notice} />
    </section>
    """
  end

  # Why the last check failed, at the first origin it failed at, and what to do.
  defp failure("not_https", origin), do: "#{origin} must start with https://."

  defp failure("address_not_allowed", origin),
    do: "#{origin} must point to a public address, not a private network."

  defp failure("unreachable", origin),
    do: "#{origin} didn't answer, so make sure the site is online and check again."

  defp failure("redirected", origin),
    do: "#{origin} redirected the check, so serve the file at its exact address instead."

  defp failure("not_found", origin),
    do: "#{origin} doesn't have the file yet, so publish it and check again."

  defp failure("too_large", origin),
    do: "The file on #{origin} is too large, so make it hold only the token."

  defp failure("wrong_token", origin),
    do:
      "The file on #{origin} doesn't hold this site's token, so replace what it holds with the token above."

  defp failure(other, origin), do: "#{origin} failed origin proof (#{other})."

  defp origin_proof_rows(proof, origins) do
    origins = origins || []
    file_urls = proof["fileUrls"] || []
    verified_set = verified_origin_set(proof, origins)
    results = Map.get(proof, "results") || %{}

    origins
    |> Enum.with_index()
    |> Enum.map(fn {origin, index} ->
      url = Enum.at(file_urls, index) || "#{origin}/.well-known/siwa-site.txt"

      %{
        index: index,
        origin: origin,
        url: url,
        status: origin_row_status(origin, verified_set, results)
      }
    end)
  end

  defp verified_origin_set(%{"verifiedOrigins" => list}, _origins) when is_list(list),
    do: MapSet.new(list)

  defp verified_origin_set(%{"state" => "verified"}, origins), do: MapSet.new(origins)
  defp verified_origin_set(_proof, _origins), do: MapSet.new()

  defp origin_row_status(origin, verified_set, results) do
    cond do
      MapSet.member?(verified_set, origin) ->
        :verified

      match?(%{"state" => "verified"}, results[origin]) ->
        :verified

      match?(%{"state" => "failed"}, results[origin]) ->
        {:failed, results[origin]["failureReason"] || "failed"}

      is_binary(results[origin]) and results[origin] != "ok" ->
        {:failed, results[origin]}

      true ->
        :pending
    end
  end

  defp policy_rows(policies) do
    [
      %{
        key: "requirePqHybrid",
        title: "Require SIWA v3 Post-Quantum (ML-DSA-65)",
        desc: "Refuse classical-only SIWA v2 callers unless FIPS 204 ML-DSA-65 is enrolled.",
        enabled: Map.get(policies, "requirePqHybrid", false) == true
      },
      %{
        key: "requireAgentBook",
        title: "Require World AgentBook anonymous human-grouping signal",
        desc:
          "Refuse agents without a verified World ID AgentBook grouping link (grouping evidence only — separate from consent to a specific action).",
        enabled: Map.get(policies, "requireAgentBook", false) == true
      },
      %{
        key: "requireErc8004",
        title: "Require Base ERC-8004 registry listing",
        desc: "Refuse agents without an active Base ERC-8004 identity registration.",
        enabled: Map.get(policies, "requireErc8004", false) == true
      }
    ]
  end

  defp event_kind(%{"outcome" => "verified"}), do: :verified
  defp event_kind(%{"outcome" => "blocked"}), do: :blocked
  defp event_kind(%{"outcome" => "policy_refused"}), do: :policy_refused
  defp event_kind(%{"outcome" => "billing_refused"}), do: :billing_refused

  defp event_kind(%{"errorCode" => code}) when is_binary(code) do
    cond do
      code == "agent_blocked" ->
        :blocked

      String.starts_with?(code, "site_policy_") or
          code in ["algorithm_downgrade_refused", "pq_signature_required"] ->
        :policy_refused

      code in ["billing_required", "agent_cap_reached"] ->
        :billing_refused

      true ->
        :refused
    end
  end

  defp event_kind(_event), do: :refused

  defp event_kind_name(event), do: event |> event_kind() |> Atom.to_string()

  defp event_tone(event) do
    case event_kind(event) do
      :verified -> "success"
      kind when kind in [:blocked, :policy_refused] -> "warning"
      _other -> "error"
    end
  end

  defp event_label(event) do
    case event_kind(event) do
      :verified -> "Verified"
      :blocked -> "Blocked"
      :policy_refused -> "Policy"
      :billing_refused -> "Billing"
      :refused -> "Refused"
    end
  end

  defp event_icon(event) do
    case event_kind(event) do
      :verified -> "check"
      kind when kind in [:blocked, :policy_refused] -> "shield-alert"
      _other -> "x"
    end
  end

  attr :id, :string, required: true

  defp halo_stage(assigns) do
    ~H"""
    <div id={@id} class="siwa-halo__stage" aria-hidden="true" phx-update="ignore">
      <canvas class="siwa-halo__canvas" data-siwa-halo-canvas></canvas>
    </div>
    """
  end

  defp usage_halo_tone(%{"capCents" => cap}, %{} = usage) when is_integer(cap) do
    reached_by_agents? =
      is_integer(usage["maxAgents"]) and is_integer(usage["activeAgents"]) and
        usage["activeAgents"] >= usage["maxAgents"]

    reached_by_fee? =
      cap > 0 and not is_nil(usage["feeCents"]) and
        Decimal.compare(to_decimal(usage["feeCents"]), Decimal.new(cap)) != :lt

    if reached_by_agents? or reached_by_fee?, do: "warning", else: "default"
  end

  defp usage_halo_tone(_customer, _usage), do: "default"

  defp usage_halo_energy(%{"activeAgents" => counted, "includedAgents" => included})
       when is_integer(counted) and is_integer(included) and included > 0 do
    ratio = min(1.0, max(0.18, counted / included))
    Float.round(ratio, 2) |> Float.to_string()
  end

  defp usage_halo_energy(_usage), do: "0.25"

  defp plan_halo_tone({:running, "active"}), do: "success"
  defp plan_halo_tone({:running, "past_due"}), do: "warning"
  defp plan_halo_tone(_plan), do: "default"

  defp site_halo_tone(%{"originProof" => %{"state" => "verified"}}), do: "success"
  defp site_halo_tone(%{"originProof" => %{"state" => "unverified"}}), do: "warning"
  defp site_halo_tone(_site), do: "default"

  defp active_policy_count(policies) when is_map(policies) do
    ~w(requirePqHybrid requireAgentBook requireErc8004)
    |> Enum.count(&(Map.get(policies, &1, false) == true))
  end

  defp active_policy_count(_policies), do: 0

  defp policy_energy(policies) do
    ratio = 0.2 + active_policy_count(policies) * 0.25
    Float.round(min(1.0, ratio), 2) |> Float.to_string()
  end

  defp short_time(nil), do: ""

  defp short_time(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, at, _offset} -> Calendar.strftime(at, "%-d %b %H:%M:%S UTC")
      _ -> iso
    end
  end

  attr :stats, :map, default: nil
  attr :load_error, :string, default: nil
  attr :days, :integer, required: true
  attr :notice, :any, default: nil
  attr :busy, :boolean, required: true
  attr :myself, :any, required: true

  defp site_stats_panel(assigns) do
    totals = (assigns.stats && assigns.stats["totals"]) || %{}
    bars = if assigns.stats, do: chart_bars(assigns.stats["series"] || []), else: []
    assigns = assign(assigns, totals: totals, bars: bars)

    ~H"""
    <section id="siwa-site-stats" class="account-panel siwa-usage" aria-labelledby="siwa-stats-title">
      <div class="siwa-head">
        <div class="siwa-title-row">
          <h2 id="siwa-stats-title">Daily activity</h2>
          <P.tip id="siwa-tip-stats" label="About daily activity">
            Hover or focus any day bar to inspect exact verified requests, refusals, and unique
            agents in UTC.
          </P.tip>
        </div>
        <div
          id="siwa-stats-window"
          class="siwa-segment"
          role="group"
          aria-label="Activity window"
          phx-hook="SiwaSegment"
          phx-mounted={JS.ignore_attributes(["data-segment-ready"])}
          data-active={to_string(@days)}
        >
          <span
            id="siwa-stats-segment-indicator"
            class="siwa-segment__indicator"
            data-segment-indicator
            aria-hidden="true"
          ></span>
          <button
            id="siwa-stats-30d"
            type="button"
            class="siwa-segment__btn"
            data-segment-item
            data-active={@days == 30 && "true"}
            aria-pressed={to_string(@days == 30)}
            disabled={@busy}
            phx-click="change_stats_days"
            phx-value-days="30"
            phx-target={@myself}
          >
            30 days
          </button>
          <button
            id="siwa-stats-90d"
            type="button"
            class="siwa-segment__btn"
            data-segment-item
            data-active={@days == 90 && "true"}
            aria-pressed={to_string(@days == 90)}
            disabled={@busy}
            phx-click="change_stats_days"
            phx-value-days="90"
            phx-target={@myself}
          >
            90 days
          </button>
        </div>
      </div>

      <P.notice :if={is_nil(@stats) && @load_error} id="siwa-stats-load-error" tone="error">
        {@load_error}
      </P.notice>

      <dl
        :if={@stats}
        id="siwa-site-stats-figures"
        class="siwa-stats"
        phx-hook="MotionCount"
        data-variant={Motion.standard("count")}
      >
        <div class="siwa-stat">
          <dt>Verified ({@days}d)</dt>
          <dd>
            <P.figure
              id="siwa-stats-verified"
              class="siwa-stat__value"
              value={count(@totals["verifiedRequests"] || 0)}
            />
            <span class="siwa-stat__note">Signed requests accepted</span>
          </dd>
        </div>
        <div class="siwa-stat">
          <dt>Refused ({@days}d)</dt>
          <dd>
            <P.figure
              id="siwa-stats-refused"
              class="siwa-stat__value"
              value={count(@totals["refusedRequests"] || 0)}
            />
            <span class="siwa-stat__note">
              {count(@totals["policyRefusals"] || 0)} policy · {count(@totals["blockedRefusals"] || 0)} blocked
            </span>
          </dd>
        </div>
        <div class="siwa-stat">
          <dt>Unique agents</dt>
          <dd>
            <P.figure
              id="siwa-stats-agents"
              class="siwa-stat__value"
              value={count(@totals["distinctAgents"] || 0)}
            />
            <span class="siwa-stat__note">
              Peak {count(@totals["peakDailyAgents"] || 0)} / day
            </span>
          </dd>
        </div>
      </dl>

      <p :if={@stats && @bars == []} id="siwa-activity-chart-empty" class="rg-muted">
        No daily activity recorded in this window yet.
      </p>

      <div
        :if={@stats && @bars != []}
        id="siwa-activity-chart"
        class="siwa-chart"
        data-days={@days}
        role="img"
        aria-label={"Daily verified and refused requests over #{@days} days"}
        phx-hook="SiwaActivityChart"
        phx-mounted={JS.ignore_attributes(["data-siwa-chart-ready"])}
      >
        <div class="siwa-chart__plot">
          <div class="siwa-chart__bars">
            <div
              :for={{bar, idx} <- Enum.with_index(@bars)}
              class="siwa-chart__col"
              tabindex="0"
              data-index={idx}
              data-day={bar.day}
              data-verified={bar.verified}
              data-refused={bar.refused}
              data-agents={bar.agents}
              data-verified-pct={bar.verified_pct}
              data-refused-pct={bar.refused_pct}
              title={"#{bar.day}: #{count(bar.verified)} verified, #{count(bar.refused)} refused, #{unique_agent_count(bar.agents)}"}
            >
              <span
                :if={bar.refused_pct > 0}
                class="siwa-chart__seg siwa-chart__seg--refused"
                style={"block-size: #{bar.refused_pct}%"}
              ></span>
              <span
                :if={bar.verified_pct > 0}
                class="siwa-chart__seg siwa-chart__seg--verified"
                style={"block-size: #{bar.verified_pct}%"}
              ></span>
            </div>
          </div>
          <div
            id="siwa-activity-chart-stage"
            class="siwa-chart__gpu"
            aria-hidden="true"
            phx-update="ignore"
          >
            <canvas class="siwa-chart__canvas" data-siwa-chart-canvas></canvas>
          </div>
        </div>
        <div class="siwa-chart__legend rg-muted">
          <span
            class="siwa-chart__readout"
            data-chart-readout
            data-chart-span={chart_span(@bars)}
          >
            {chart_span(@bars)}
          </span>
          <span class="siwa-chart__keys">
            <span class="siwa-chart__dot siwa-chart__dot--verified"></span>Verified <span class="siwa-chart__dot siwa-chart__dot--refused"></span>Refused
          </span>
        </div>
      </div>
      <.notice id="siwa-stats-notice" notice={@notice} />
    </section>
    """
  end

  attr :agents, :list, required: true
  attr :load_error, :string, default: nil
  attr :selected, :string, default: nil
  attr :blocked_subjects, :any, required: true
  attr :blocked_humans, :any, required: true
  attr :notice, :any, default: nil
  attr :busy, :boolean, required: true
  attr :block_busy, :boolean, required: true
  attr :myself, :any, required: true

  defp site_agents_panel(assigns) do
    ~H"""
    <section id="siwa-site-agents" class="account-panel" aria-labelledby="siwa-site-agents-title">
      <div class="siwa-head">
        <h2 id="siwa-site-agents-title">Site agent roster</h2>
        <P.button
          id="siwa-site-agents-refresh"
          type="button"
          variant="secondary"
          arrow={false}
          disabled={@busy}
          phx-click="refresh_site_agents"
          phx-target={@myself}
        >
          Refresh
        </P.button>
      </div>
      <p class="rg-muted">
        Every individual agent observed on this site, ordered by most recent request — with lifetime
        counts, PQ policy, World AgentBook human grouping, Base ERC-8004 listing, and verified Hello Card.
      </p>
      <ul
        :if={@agents != []}
        id="siwa-site-agents-list"
        class="siwa-roster"
        phx-hook="SiwaRefreshList"
      >
        <li
          :for={ag <- @agents}
          id={"siwa-roster-#{ag["id"]}"}
          class="siwa-roster__row"
          data-selected={@selected == ag["subject"] && "true"}
        >
          <div class="siwa-roster__top">
            <code class="siwa-roster__subject">{ag["subject"]}</code>
            <span class="siwa-roster__counts rg-muted">
              {count(ag["verifiedRequests"] || 0)} verified · {count(ag["refusedRequests"] || 0)} refused<span :if={
                present?(short_time(ag["lastSeenAt"]))
              }> · last {short_time(ag["lastSeenAt"])}</span>
            </span>
          </div>
          <div class="siwa-roster__sub">
            <span class="siwa-events__tags">
              <P.status :if={ag["effectivePolicy"] in ["hybrid_both", "pq_only"]} tone="info">
                {if ag["effectivePolicy"] == "pq_only", do: "PQ-only", else: "PQ hybrid"}
              </P.status>
              <P.status :if={ag["agentBook"]} tone="success" title={ag["agentBook"]["humanId"]}>
                AgentBook · {short_id(ag["agentBook"]["humanId"])}
              </P.status>
              <P.status
                :if={ag["erc8004"]}
                tone="info"
                title={"ERC-8004 · #{ag["erc8004"]["agentId"]}"}
              >
                ERC-8004 · {ag["erc8004"]["agentId"]}
              </P.status>
              <P.status
                :if={ag["helloCard"]}
                tone="info"
                title={hello_card_label(ag["helloCard"])}
              >
                {hello_card_label(ag["helloCard"])}
              </P.status>
            </span>
            <div class="siwa-actions">
              <P.button
                id={"siwa-roster-toggle-#{ag["id"]}"}
                type="button"
                variant="quiet"
                arrow={false}
                phx-click="select_agent"
                phx-value-subject={ag["subject"]}
                phx-target={@myself}
              >
                {if @selected == ag["subject"], do: "Hide details", else: "Details"}
              </P.button>
              <P.button
                :if={not blocked_member?(@blocked_subjects, ag["subject"])}
                id={"siwa-roster-block-#{ag["id"]}"}
                type="button"
                variant="quiet"
                arrow={false}
                disabled={@block_busy}
                phx-click="quick_block_subject"
                phx-value-subject={ag["subject"]}
                phx-target={@myself}
              >
                Block agent
              </P.button>
              <P.button
                :if={
                  ag["agentBook"] &&
                    not blocked_member?(@blocked_humans, ag["agentBook"]["humanId"])
                }
                id={"siwa-roster-block-human-#{ag["id"]}"}
                type="button"
                variant="quiet"
                arrow={false}
                disabled={@block_busy}
                phx-click="quick_block_human"
                phx-value-human={ag["agentBook"]["humanId"]}
                phx-target={@myself}
              >
                Block human
              </P.button>
            </div>
          </div>
          <.roster_detail :if={@selected == ag["subject"]} agent={ag} />
        </li>
      </ul>
      <P.notice :if={@agents == [] && @load_error} id="siwa-site-agents-load-error" tone="error">
        {@load_error}
      </P.notice>
      <p :if={@agents == [] && !@load_error} class="rg-muted">
        No agents recorded for this site yet. Verified and refused calls appear here automatically.
      </p>
      <.notice id="siwa-site-agents-notice" notice={@notice} />
    </section>
    """
  end

  attr :agent, :map, required: true

  defp roster_detail(assigns) do
    ~H"""
    <dl
      id={"siwa-roster-detail-#{@agent["id"]}"}
      class="siwa-roster__detail"
      phx-hook="SiwaReveal"
    >
      <div :if={present?(seen_range(@agent["firstSeenAt"], @agent["lastSeenAt"]))}>
        <dt>First / Last seen</dt>
        <dd>{seen_range(@agent["firstSeenAt"], @agent["lastSeenAt"])}</dd>
      </div>
      <div>
        <dt>Signature policy</dt>
        <dd>
          <code>{@agent["effectivePolicy"] || "ecc_only"}</code>
          <span :if={@agent["pqKeyId"]} class="rg-muted">
            · <code>{@agent["pqKeyId"]}</code>
          </span>
        </dd>
      </div>
      <div :if={@agent["agentBook"]}>
        <dt>World AgentBook humanId</dt>
        <dd>
          <code>{@agent["agentBook"]["humanId"]}</code>
          <span :if={is_integer(@agent["agentBook"]["agentCount"])} class="rg-muted">
            ({linked_agent_count(@agent["agentBook"]["agentCount"])})
          </span>
        </dd>
      </div>
      <div :if={@agent["erc8004"]}>
        <dt>Base ERC-8004</dt>
        <dd>
          <code>{@agent["erc8004"]["agentId"]}</code>
          <a
            :if={safe_https_url?(@agent["erc8004"]["profileUrl"])}
            class="siwa-link"
            href={@agent["erc8004"]["profileUrl"]}
            target="_blank"
            rel="noopener noreferrer"
          >
            Profile
          </a>
        </dd>
      </div>
      <div :if={@agent["helloCard"]}>
        <dt>Paired with a Regents account (Hello Card)</dt>
        <dd>
          Paired on <code>{@agent["helloCard"]["pairedOn"]}</code>
          <span :if={present?(@agent["helloCard"]["name"])}>
            as <strong><bdi>{@agent["helloCard"]["name"]}</bdi></strong>
          </span>
          (<span :if={present?(@agent["helloCard"]["person"])}>profile <code><bdi>{@agent["helloCard"]["person"]}</bdi></code> · </span>pairing evidence, not approval of this action)
        </dd>
      </div>
    </dl>
    """
  end

  defp blocked_set(entries, kinds) do
    entries
    |> Enum.filter(&(&1["kind"] in kinds and is_binary(&1["value"])))
    |> MapSet.new(&(&1["value"] |> String.trim() |> String.downcase()))
  end

  defp blocked_member?(set, value) when is_binary(value) do
    MapSet.member?(set, value |> String.trim() |> String.downcase())
  end

  defp blocked_member?(_set, _value), do: false

  defp agent_signals?(agent) do
    agent.effective_policy in ["hybrid_both", "pq_only"] or
      not is_nil(agent.agent_book) or
      not is_nil(agent.erc8004) or
      not is_nil(agent.hello_card)
  end

  defp short_id(nil), do: ""

  defp short_id(value) when is_binary(value) do
    if String.length(value) > 14,
      do: String.slice(value, 0, 8) <> "…" <> String.slice(value, -4, 4),
      else: value
  end

  defp chart_bars(series) do
    peak =
      Enum.reduce(series, 1, fn row, acc ->
        max(acc, (row["verifiedRequests"] || 0) + (row["refusedRequests"] || 0))
      end)

    Enum.map(series, fn row ->
      verified = row["verifiedRequests"] || 0
      refused = row["refusedRequests"] || 0
      {verified_pct, refused_pct} = stacked_pcts(verified, refused, peak)

      %{
        day: row["day"],
        verified: verified,
        refused: refused,
        agents: row["uniqueAgents"] || 0,
        verified_pct: verified_pct,
        refused_pct: refused_pct
      }
    end)
  end

  defp stacked_pcts(verified, refused, peak) do
    v = pct_height(verified, peak)
    r = pct_height(refused, peak)

    if v + r > 100 do
      excess = v + r - 100
      if v >= r, do: {max(6, v - excess), r}, else: {v, max(6, r - excess)}
    else
      {v, r}
    end
  end

  defp pct_height(val, _peak) when not is_integer(val) or val <= 0, do: 0
  defp pct_height(val, peak), do: min(100, max(6, round(val * 100 / max(peak, 1))))

  defp chart_span([only]), do: only.day
  defp chart_span([first | _] = bars), do: "#{first.day} → #{List.last(bars).day} (UTC)"

  attr :id, :string, required: true
  attr :notice, :any, default: nil

  defp notice(%{notice: nil} = assigns), do: ~H""

  defp notice(%{notice: {tone, words}} = assigns) do
    assigns = assign(assigns, tone: Atom.to_string(tone), words: words)

    ~H"""
    <P.notice id={@id} tone={@tone}>{@words}</P.notice>
    """
  end

  # The person's own typing while they have any, otherwise what is saved.
  defp form(drafts, name, saved), do: to_form(Map.get(drafts, name, saved), as: name)

  defp lines(site), do: Enum.join(site["origins"] || [], "\n")

  # A sandbox site, which the page calls a practice site.
  defp practice?(site), do: site["environment"] == "sandbox"

  # How the developer's agent sends a request to their practice site, at its first
  # address, by its handle (siwa-server v100, agent clients 2.13).
  defp agent_request(%{"origins" => [address | _], "audience" => handle}),
    do: "uv run siwa_agent.py request GET #{address}/ --handle #{handle}"

  defp agent_request(%{"audience" => handle}),
    do: "uv run siwa_agent.py request GET http://localhost:4000/ --handle #{handle}"

  defp agent_request(_site), do: ""

  defp pending(assigns),
    do: Map.values(Map.get(assigns, :busy, %{})) ++ Map.get(assigns, :waiting, [])

  defp pending?(pending, kind),
    do: Enum.any?(pending, &(&1 == kind or (is_tuple(&1) and elem(&1, 0) == kind)))

  defp field_errors(nil, _field), do: []

  defp field_errors(errors, field),
    do: Enum.map(Map.get(errors, field, []), &"#{@labels[field]} #{&1}.")

  defp field_words({field, reasons}),
    do: Enum.map_join(reasons, " ", &"#{String.capitalize(field)} #{&1}.")

  defp refusal_title(%Refusal{status: 404}), do: "Not found"
  defp refusal_title(_refusal), do: "Not allowed"

  defp refusal_words(%Refusal{code: code, message: message, hint: hint}) do
    Map.get_lazy(@refusals, code, fn ->
      [message, hint]
      |> Enum.filter(&present?/1)
      |> Enum.map_join(" ", &sentence/1)
    end)
  end

  defp sentence(words) when is_binary(words) do
    case String.trim(words) do
      "" ->
        ""

      trimmed ->
        {first, rest} = String.split_at(trimmed, 1)
        text = String.upcase(first) <> rest
        if String.ends_with?(text, [".", "!", "?"]), do: text, else: text <> "."
    end
  end

  defp sentence(_other), do: ""

  defp seen_range(first_iso, last_iso) do
    case {short_time(first_iso), short_time(last_iso)} do
      {"", ""} -> ""
      {first, ""} -> first
      {"", last} -> last
      {first, last} -> "#{first} → #{last}"
    end
  end

  defp day(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, at, _offset} -> date(at)
      _invalid -> ""
    end
  end

  defp day(_other), do: ""

  defp date(at), do: Calendar.strftime(at, "%-d %b %Y")

  # A period's first and last days; it ends the moment its last day does.
  defp period(%{"periodStartsAt" => starts, "periodEndsAt" => ends})
       when is_binary(starts) and is_binary(ends) do
    with {:ok, starts, _offset} <- DateTime.from_iso8601(starts),
         {:ok, ends, _offset} <- DateTime.from_iso8601(ends) do
      last = DateTime.add(ends, -1, :second)

      cond do
        {starts.year, starts.month} == {last.year, last.month} -> "#{starts.day}–#{date(last)}"
        starts.year == last.year -> "#{Calendar.strftime(starts, "%-d %b")} – #{date(last)}"
        true -> "#{date(starts)} – #{date(last)}"
      end
    else
      _invalid -> ""
    end
  end

  defp period(_usage), do: ""

  defp count(number) when is_integer(number),
    do: number |> Integer.to_string() |> RegentFormat.add_delimiters()

  defp count(_other), do: "0"

  defp agent_count(1), do: "1 agent"
  defp agent_count(agents), do: "#{count(agents)} agents"

  defp req_count(1), do: "1 req"
  defp req_count(n), do: "#{count(n)} reqs"

  defp linked_agent_count(1), do: "1 linked agent"
  defp linked_agent_count(n), do: "#{count(n)} linked agents"

  defp unique_agent_count(1), do: "1 unique agent"
  defp unique_agent_count(n), do: "#{count(n)} unique agents"

  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_other), do: false

  defp safe_https_url?(url) when is_binary(url), do: String.starts_with?(url, "https://")
  defp safe_https_url?(_other), do: false

  defp hello_card_label(%{"pairedOn" => paired_on} = card) do
    if present?(card["name"]),
      do: "Card · #{paired_on} (#{card["name"]})",
      else: "Card · #{paired_on}"
  end

  defp hello_card_label(_other), do: "Card"

  defp included(%{"activeAgents" => counted, "includedAgents" => included})
       when is_integer(counted) and is_integer(included) and counted > included,
       do: "#{count(counted - included)} past the #{count(included)} included"

  defp included(%{"includedAgents" => included}) when is_integer(included),
    do: "Of #{count(included)} included"

  defp included(_usage), do: ""

  defp used(%{"activeAgents" => counted, "includedAgents" => included})
       when is_integer(counted) and is_integer(included) and included > 0,
       do: min(100, div(max(counted, 0) * 100, included))

  defp used(%{"activeAgents" => counted}) when is_integer(counted) and counted > 0, do: 100
  defp used(_usage), do: 0

  defp reach(%{"capCents" => nil}, _usage), do: "No limit on fees"

  defp reach(_customer, %{"maxAgents" => most}) when is_integer(most),
    do: "Up to #{count(most)} agents"

  defp reach(_customer, _usage), do: "Cap active"

  # Dollars from cents, exactly: a fee with a tenth of a cent shows all three places.
  defp money(nil), do: "$0.00"
  defp money(cents) when is_integer(cents), do: money(Decimal.new(cents))

  defp money(cents) do
    cents = to_decimal(cents)
    places = if Decimal.integer?(cents), do: 2, else: 3

    "$" <>
      (cents
       |> Decimal.div(100)
       |> RegentFormat.decimal_to_string(places)
       |> RegentFormat.add_delimiters())
  end

  defp to_decimal(%Decimal{} = value), do: value
  defp to_decimal(value) when is_integer(value), do: Decimal.new(value)

  defp to_decimal(value) when is_binary(value) do
    case Decimal.parse(value) do
      {dec, ""} -> dec
      _other -> Decimal.new(0)
    end
  end

  defp to_decimal(_other), do: Decimal.new(0)

  defp dollars(nil), do: ""

  defp dollars(cents),
    do: cents |> to_decimal() |> Decimal.div(100) |> RegentFormat.decimal_to_string(2)

  defp cap_errors(%{"cap" => %{"capCents" => words}}), do: words
  defp cap_errors(_errors), do: []

  # What a site's server sends SIWA to check a signed request, with one of its keys, for the host of
  # the site's first origin.
  defp example(site) do
    authority =
      case site["origins"] do
        [first | _] when is_binary(first) -> first |> String.split("://", parts: 2) |> List.last()
        _none -> "your-site.example"
      end

    """
    POST #{SiwaControl.url()}/api/shared/siwa/http-verify
    content-type: application/json
    authorization: Bearer #{key_shape(site)}

    {
      "method": "GET",
      "path": "/api/example",
      "authority": "#{authority}",
      "headers": {
        "x-siwa-receipt": "…",
        "x-siwa-signature": "…",
        "x-siwa-signature-input": "…",
        "x-key-id": "…",
        "x-timestamp": "…",
        "x-agent-wallet-address": "…",
        "x-agent-chain-id": "…",
        "x-siwa-pq-key-id": "… (forward if present)",
        "x-siwa-hello-card": "… (forward if present)"
      }
    }\
    """
  end

  defp owner_summary(account) do
    %{
      name: PublicIdentity.listed_name(account),
      wallet: PublicIdentity.wallet(account),
      ens_name: PublicIdentity.ens_name(account)
    }
  end

  # Where one of the site's server keys goes: the key names the site.
  defp key_shape(%{"environment" => "production"}), do: "siwa_sk_live_…"
  defp key_shape(_site), do: "siwa_sk_test_…"
end
