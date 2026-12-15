defmodule RegentsWeb.PublicPagesController do
  @moduledoc "Public documentation and discovery; no account or database reads."
  use RegentsWeb, :controller
  import RegentsWeb.PublicResponse, only: [markdown_twin: 3, send_cached: 3, send_cached: 4]
  alias RegentsWeb.{AgentGuides, Changelog, Docs, McpConnectors, PublicDocuments}

  def show(conn, _params) do
    case PublicDocuments.document(conn.request_path) do
      nil ->
        raise RegentsWeb.NotFoundError

      document ->
        render(conn, :show, [document: document] ++ PublicDocuments.page(conn.request_path))
    end
  end

  def changelog(conn, _params) do
    slug = Map.get(conn.path_params, "product", "regents")

    case List.keyfind(Changelog.products(), slug, 0) do
      {^slug, label} ->
        if conn.request_path == Changelog.path(slug) do
          render(conn, :changelog,
            product: slug,
            page_title: if(slug == "ios", do: "iOS Changelog", else: "Changelog"),
            page_description: "Release notes, improvements, and fixes for #{label}."
          )
        else
          conn |> put_status(:moved_permanently) |> redirect(to: Changelog.path(slug))
        end

      nil ->
        raise RegentsWeb.NotFoundError
    end
  end

  def status(conn, _params) do
    feed = RegentsWeb.StatusFeed.read()
    payments = Regents.PaymentStream.snapshot()
    feedback_count = RegentsWeb.StatusFeedback.public_count()

    conn
    |> put_resp_header("cache-control", "public, max-age=15, stale-while-revalidate=60")
    |> render(
      :status,
      [feed: feed, payments: payments, feedback_count: feedback_count] ++
        PublicDocuments.page("/status")
    )
  end

  def status_feedback(conn, params) do
    render_status_feedback(conn, params, %{})
  end

  def submit_status_feedback(conn, params) do
    form = %{
      "kind" => params["kind"] || "feedback",
      "platform" => params["platform"] || "macos",
      "app_version" => params["app_version"] || "",
      "message" => params["message"] || ""
    }

    case RegentsWeb.StatusFeedback.submit(conn, params) do
      {:ok, receipt} ->
        render_status_feedback(conn, %{}, %{
          submit_receipt: receipt,
          submit_form: %{
            "kind" => "feedback",
            "platform" => form["platform"],
            "app_version" => "",
            "message" => ""
          },
          receipt_form: %{
            "receipt_id" => receipt.id || "",
            "status_token" => receipt.status_token || ""
          }
        })

      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render_status_feedback(%{}, %{submit_error: reason, submit_form: form})
    end
  end

  def check_status_feedback(conn, params) do
    receipt_form = %{
      "receipt_id" => params["receipt_id"] || "",
      "status_token" => params["status_token"] || ""
    }

    case RegentsWeb.StatusFeedback.check_receipt(conn, params) do
      {:ok, result} ->
        render_status_feedback(conn, %{}, %{
          receipt_result: result,
          receipt_form: receipt_form
        })

      {:error, reason} ->
        conn
        |> put_status(:unprocessable_entity)
        |> render_status_feedback(%{}, %{
          receipt_error: reason,
          receipt_form: receipt_form
        })
    end
  end

  defp render_status_feedback(conn, query_params, state) do
    feed = RegentsWeb.StatusFeed.read()
    board = RegentsWeb.StatusFeedback.load_board(query_params)
    feedback_count = board.total_count || RegentsWeb.StatusFeedback.public_count()

    assigns =
      [
        feed: feed,
        board: board,
        feedback_count: feedback_count,
        csrf_token: Phoenix.Controller.get_csrf_token(),
        submit_form:
          Map.get(state, :submit_form, %{
            "kind" => "feedback",
            "platform" => "macos",
            "app_version" => "",
            "message" => ""
          }),
        submit_receipt: Map.get(state, :submit_receipt),
        submit_error: Map.get(state, :submit_error),
        receipt_form: Map.get(state, :receipt_form, %{"receipt_id" => "", "status_token" => ""}),
        receipt_result: Map.get(state, :receipt_result),
        receipt_error: Map.get(state, :receipt_error)
      ] ++ PublicDocuments.page("/status/feedback")

    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> render(:status_feedback, assigns)
  end

  def product_metrics(conn, _params) do
    conn
    |> put_resp_header("cache-control", "public, max-age=300, stale-while-revalidate=600")
    |> json(Regents.StatusMetrics.snapshot())
  end

  def payments_feed(conn, _params) do
    conn
    |> put_resp_header("cache-control", "public, max-age=10, stale-while-revalidate=30")
    |> json(Regents.PaymentStream.snapshot())
  end

  @max_payment_sse_listeners 200
  @payment_sse_keepalive_ms 25_000
  @payment_sse_max_duration_ms 300_000

  def payments_stream(conn, _params) do
    registry = RegentsWeb.PaymentStreamListeners

    if Process.whereis(registry) &&
         Registry.count(registry) >= @max_payment_sse_listeners do
      conn
      |> put_resp_header("retry-after", "15")
      |> put_status(429)
      |> json(%{error: %{code: "too_many_streams", message: "Payment stream is at capacity."}})
    else
      if Process.whereis(registry) do
        {:ok, _} = Registry.register(registry, :listener, nil)
      end

      _ = Regents.PaymentStream.subscribe()
      deadline = System.monotonic_time(:millisecond) + @payment_sse_max_duration_ms
      initial = Regents.PaymentStream.snapshot()

      conn =
        conn
        |> put_resp_content_type("text/event-stream")
        |> put_resp_header("cache-control", "no-cache, no-store")
        |> put_resp_header("x-accel-buffering", "no")
        |> send_chunked(200)

      try do
        case chunk(conn, "event: snapshot\ndata: #{Jason.encode!(initial)}\n\n") do
          {:ok, conn} -> stream_payment_loop(conn, deadline)
          {:error, _reason} -> conn
        end
      after
        _ = Regents.PaymentStream.unsubscribe()
        if Process.whereis(registry), do: Registry.unregister(registry, :listener)
      end
    end
  end

  defp stream_payment_loop(conn, deadline) do
    remaining = deadline - System.monotonic_time(:millisecond)

    if remaining <= 0 do
      conn
    else
      wait_ms = min(@payment_sse_keepalive_ms, remaining)

      receive do
        {:payment_stream_event, event, summary} ->
          frame =
            "event: payment\ndata: #{Jason.encode!(%{"event" => event, "summary" => summary})}\n\n"

          case chunk(conn, frame) do
            {:ok, conn} -> stream_payment_loop(conn, deadline)
            {:error, _reason} -> conn
          end
      after
        wait_ms ->
          case chunk(conn, ": keepalive\n\n") do
            {:ok, conn} -> stream_payment_loop(conn, deadline)
            {:error, _reason} -> conn
          end
      end
    end
  end

  @static_page_paths %{
    "about" => "/about",
    "contact" => "/contact",
    "start" => "/start",
    "privacy" => "/privacy",
    "terms" => "/terms"
  }
  @advertised_cloak_keys ~w(cloak cloak/reference cloak/install cloak/wallets)
  @unadvertised_docs_keys ["iphone"]

  @doc "Canonical public page slugs accepted by `/api/v1/pages/:page` and `regents_about`."
  @spec page_names() :: [String.t()]
  def page_names do
    docs_names =
      for page <- Docs.Pages.all(),
          (page.product == "regents" or page.key == page.product or
             page.key in @advertised_cloak_keys) and
            page.key not in @unadvertised_docs_keys,
          do: docs_page_name(page)

    (Map.keys(@static_page_paths) ++ docs_names) |> Enum.sort()
  end

  @doc "Reads a named public page as `%{page, path, title, markdown}`."
  @spec read_page(String.t()) :: {:ok, map()} | :error
  def read_page(page) when is_binary(page) do
    with {:ok, path} <- Map.fetch(page_paths(), page),
         %{markdown: markdown} = doc <- PublicDocuments.document(path) do
      {:ok, %{page: page, path: path, title: Map.get(doc, :title), markdown: markdown}}
    else
      _ -> :error
    end
  end

  def read_page(_page), do: :error

  defp page_paths do
    docs_paths = Map.new(Docs.Pages.all(), &{docs_page_name(&1), &1.path})
    Map.merge(@static_page_paths, docs_paths)
  end

  defp docs_page_name(%{key: nil}), do: "docs"
  defp docs_page_name(%{key: key}), do: "docs-" <> String.replace(key, "/", "-")

  @doc "A public page as JSON, `{title, markdown}`."
  def document(conn, _params) do
    %{title: title, markdown: markdown} = PublicDocuments.document(conn.assigns.document)
    json(conn, %{title: title, markdown: markdown})
  end

  @doc "Any documented public page as JSON, `{page, path, title, markdown}`."
  def page(conn, %{"page" => page}) do
    case read_page(page) do
      {:ok, payload} ->
        json(conn, payload)

      :error ->
        conn
        |> put_status(404)
        |> json(%{
          error: %{
            code: "page_not_found",
            message: "There is no public page with that name.",
            hint: "Use one of: #{Enum.join(page_names(), ", ")}."
          }
        })
    end
  end

  def developers(conn, _params), do: conn |> put_status(301) |> redirect(to: "/docs")
  def redirect_blog(conn, _params), do: conn |> put_status(301) |> redirect(to: "/articles")

  def redirect_blog_post(conn, %{"slug" => slug}) do
    if byte_size(slug) in 1..63 and Regex.match?(~r/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/, slug) do
      conn |> put_status(301) |> redirect(to: "/articles/" <> slug)
    else
      raise RegentsWeb.NotFoundError
    end
  end

  def redirect_staking(conn, _params), do: conn |> put_status(301) |> redirect(to: "/stake")

  def redirect_products(conn, _params),
    do: conn |> put_status(301) |> redirect(to: "/docs/products")

  def redirect_security(conn, _params),
    do: conn |> put_status(301) |> redirect(to: "/.well-known/security.txt")

  def redirect_ios(conn, _params), do: conn |> put_status(301) |> redirect(to: "/mobile")

  def redirect_ios_md(conn, _params), do: conn |> put_status(301) |> redirect(to: "/mobile.md")

  def redirect_cloak_malibu(conn, _params),
    do: conn |> put_status(301) |> redirect(to: "/docs/cloak/work/malibu")

  def redirect_cloak_malibu_md(conn, _params),
    do: conn |> put_status(301) |> redirect(to: "/docs/cloak/work/malibu.md")

  def redirect_cloak_work_ecosystem(conn, _params),
    do: conn |> put_status(301) |> redirect(to: "/docs/cloak/work/arkhai")

  def redirect_cloak_work_ecosystem_md(conn, _params),
    do: conn |> put_status(301) |> redirect(to: "/docs/cloak/work/arkhai.md")

  def openapi(conn, _params) do
    conn
    |> RegentsWeb.Plugs.ContractHeaders.link_deprecation_policy()
    |> json(PublicDocuments.openapi())
  end

  def llms(conn, _params), do: send_cached(conn, "text/plain", PublicDocuments.llms())

  def home_markdown(conn, _params),
    do: markdown_twin(conn, "/", PublicDocuments.document("/").markdown)

  def docs_llms(conn, _params), do: send_cached(conn, "text/plain", PublicDocuments.docs_llms())

  def llms_full(conn, _params), do: send_cached(conn, "text/plain", PublicDocuments.llms_full())

  def capabilities(conn, _params), do: json(conn, PublicDocuments.capabilities())

  def auth(conn, _params), do: send_cached(conn, "text/markdown", PublicDocuments.auth())

  def sandbox(conn, _params), do: redirect(conn, to: "/docs/contracts#sandbox")

  def sandbox_account(conn, _params), do: json(conn, PublicDocuments.sandbox_account())

  def agents(conn, _params), do: send_cached(conn, "text/markdown", PublicDocuments.agents())

  def skill(conn, _params), do: send_cached(conn, "text/markdown", PublicDocuments.skill())

  def pricing(conn, _params) do
    conn
    |> put_public_cors()
    |> put_resp_header("content-disposition", ~s(inline; filename="pricing.md"))
    |> markdown_twin("/pricing", PublicDocuments.pricing())
  end

  def docs_search(conn, _params) do
    send_cached(conn, "application/json", Docs.search_index(), nil)
  end

  def docs_markdown(conn, _params) do
    path =
      case conn.assigns[:docs_key] do
        key when is_binary(key) -> "/docs/" <> key
        _ -> "/docs"
      end

    case Docs.Pages.page(path) do
      nil ->
        raise RegentsWeb.NotFoundError

      page ->
        conn
        |> put_public_cors()
        |> markdown_twin(page.path, Docs.markdown_file(page))
    end
  end

  @doc "One agent's skill: the agent guide with that agent's Set up section added."
  def agent_skill(conn, %{"agent" => slug}) do
    case AgentGuides.skill(slug) do
      nil -> raise RegentsWeb.NotFoundError
      skill -> send_cached(conn, "text/markdown", skill)
    end
  end

  @doc "The packaged ErrorTracker stylesheet, scoped to the dashboard inside the workspace."
  def error_dashboard_css(conn, _params) do
    send_cached(conn, "text/css", [
      "@scope (#error-dashboard) {",
      ErrorTracker.Web.Layouts.get_content(:css),
      "}"
    ])
  end

  def robots(conn, _params) do
    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(200, PublicDocuments.robots_txt())
  end

  def security(conn, _params),
    do:
      conn
      |> put_resp_content_type("text/plain")
      |> send_resp(200, PublicDocuments.security_txt())

  def apple_app_site_association(conn, _params) do
    send_cached(
      conn,
      "application/json",
      Jason.encode!(PublicDocuments.apple_app_site_association())
    )
  end

  def assetlinks(conn, _params) do
    send_cached(
      conn,
      "application/json",
      Jason.encode!(PublicDocuments.android_assetlinks())
    )
  end

  # The body is JSON built from this site's own addresses, sent as a linkset with
  # the RFC 9727 profile and RFC 8288 discovery Link headers.
  def api_catalog(conn, _params) do
    type = ~s(application/linkset+json; profile="https://www.rfc-editor.org/info/rfc9727")

    link =
      Enum.join(
        [
          ~s(<#{PublicDocuments.url("/.well-known/api-catalog")}>; rel="api-catalog"),
          ~s(<#{PublicDocuments.url("/api/v1")}>; rel="item"),
          ~s(<#{PublicDocuments.url("/openapi.json")}>; rel="service-desc"; type="application/vnd.oai.openapi+json")
        ],
        ", "
      )

    conn
    |> put_public_cors()
    |> put_resp_header("link", link)
    |> send_cached(type, Jason.encode!(PublicDocuments.api_catalog()), nil)
  end

  def ard_catalog(conn, _params) do
    conn
    |> put_public_cors()
    |> send_cached("application/json", Jason.encode!(PublicDocuments.ard_catalog()))
  end

  def ai_catalog(conn, _params) do
    conn
    |> put_public_cors(mcp: true)
    |> send_cached(
      "application/ai-catalog+json",
      Jason.encode!(PublicDocuments.ai_catalog())
    )
  end

  def mcp_server_card(conn, _params) do
    conn
    |> put_public_cors(mcp: true)
    |> send_cached(
      "application/mcp-server-card+json",
      Jason.encode!(PublicDocuments.mcp_server_card())
    )
  end

  def scoped_mcp_server_card(conn, %{"connector" => slug}) do
    case McpConnectors.fetch_by_slug(slug) do
      {:ok, spec} ->
        conn
        |> put_public_cors(mcp: true)
        |> send_cached(
          "application/mcp-server-card+json",
          Jason.encode!(McpConnectors.server_card(spec.id))
        )

      :error ->
        conn
        |> put_status(404)
        |> json(%{
          error: %{
            code: "connector_not_found",
            message: "There is no MCP connector with that name.",
            hint: "Use one of: #{Enum.map_join(McpConnectors.scoped(), ", ", & &1.slug)}."
          }
        })
    end
  end

  def server_registry(conn, _params) do
    conn
    |> put_public_cors(mcp: true)
    |> send_cached("application/json", Jason.encode!(PublicDocuments.mcp_server_registry()))
  end

  def agent_skills_index(conn, _params) do
    conn
    |> put_public_cors()
    |> send_cached("application/json", Jason.encode!(PublicDocuments.agent_skills_index()))
  end

  def agent_skills_regents(conn, _params) do
    conn
    |> put_public_cors()
    |> send_cached("text/markdown", PublicDocuments.skill())
  end

  defp put_public_cors(conn, opts \\ []) do
    conn =
      conn
      |> put_resp_header("access-control-allow-origin", "*")
      |> put_resp_header("access-control-allow-methods", "GET, HEAD, OPTIONS")

    if Keyword.get(opts, :mcp, false) do
      conn
      |> put_resp_header(
        "access-control-allow-headers",
        "Accept, Content-Type, If-None-Match, MCP-Protocol-Version"
      )
      |> put_resp_header("access-control-expose-headers", "ETag")
    else
      conn
    end
  end

  def math(conn, _params) do
    conn
    |> put_resp_header("cache-control", "public, max-age=300, stale-while-revalidate=600")
    |> render(:math, PublicDocuments.page("/math"))
  end

  # XML from public page paths and published reading records; PublicDocuments.sitemap/0 escapes every location.
  # sobelow_skip ["XSS.SendResp"]
  def sitemap(conn, _params),
    do:
      conn
      |> put_resp_content_type("application/xml")
      |> send_resp(200, PublicDocuments.sitemap())
end

defmodule RegentsWeb.PublicPagesHTML do
  @moduledoc false
  use RegentsWeb, :html

  alias RegentsWeb.Components.{AgentMessage, Shell}

  def changelog(assigns) do
    ~H"""
    <Shell.site_bar product="regents" current_path={@conn.request_path} />
    <RegentsWeb.ChangelogPage.page product={@product} />
    """
  end

  def status(assigns) do
    ~H"""
    <Shell.site_bar product="regents" current_path={@conn.request_path} />
    <RegentsWeb.StatusPage.page
      feed={@feed}
      payments={@payments}
      feedback_count={@feedback_count}
    />
    """
  end

  def status_feedback(assigns) do
    ~H"""
    <Shell.site_bar product="regents" current_path={@conn.request_path} />
    <RegentsWeb.StatusPage.feedback_page
      feed={@feed}
      board={@board}
      feedback_count={@feedback_count}
      csrf_token={@csrf_token}
      submit_form={@submit_form}
      submit_receipt={@submit_receipt}
      submit_error={@submit_error}
      receipt_form={@receipt_form}
      receipt_result={@receipt_result}
      receipt_error={@receipt_error}
    />
    """
  end

  def math(assigns) do
    ~H"""
    <Shell.site_bar product="regents" current_path={@conn.request_path} />
    <RegentsWeb.MathPage.page />
    """
  end

  # The bar holds the theme switch only: these pages read no account.
  def show(assigns) do
    ~H"""
    <Shell.site_bar product="regents" current_path={@conn.request_path} />
    <div class="rl-root legal-root rg-sheet rg-frame public-document">
      <header class="legal-header">
        <nav class="legal-nav" aria-label="Information">
          <a
            :for={
              {label, path} <- [
                {"Docs", "/docs"},
                {"About", "/about"},
                {"Contact", "/contact"},
                {"Changelog", "/changelog"}
              ]
            }
            href={path}
            aria-current={if(@conn.request_path == path, do: "page")}
          >
            {label}
          </a>
        </nav>
      </header>
      <main class="legal-page">
        {RegentsWeb.PublicDocuments.html(@document.markdown)}
        <AgentMessage.button
          :if={@conn.request_path == "/agents"}
          id="agents-message-button"
          dialog="agents-message"
        />
      </main>
    </div>
    <%!-- Outside the document, so its reading styles stay off the dialog. --%>
    <AgentMessage.dialog
      :if={@conn.request_path == "/agents"}
      id="agents-message"
      topic="agents"
      conn={@conn}
    />
    """
  end
end
