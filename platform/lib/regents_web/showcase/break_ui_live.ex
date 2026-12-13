defmodule RegentsWeb.Showcase.BreakUiLive do
  @moduledoc false
  use RegentsWeb, :live_view

  alias RegentsWeb.Showcase.BreakUi

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Break-UI Harness",
       page_description:
         "Dev-only Break-UI stress harness for Techtree, Patchbay, and Autolaunch.",
       mode: :demo,
       rtl?: false,
       apps: BreakUi.routes_by_app()
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, assign(socket, mode: BreakUi.mode(params), rtl?: BreakUi.rtl?(params))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main class="break-ui-hub">
      <header class="break-ui-hub__head">
        <h1>Break-UI Stress Harness (Dev Only)</h1>
        <p>
          Jump to any Techtree, Patchbay, or Autolaunch route with realistic worst-case, empty,
          single-item, or 1,000-row fixtures. Active mode: <code>{@mode}</code>
          ({if @rtl?, do: "RTL", else: "LTR"}).
        </p>
      </header>
      <div class="break-ui-hub__grid">
        <section :for={{app_name, routes} <- @apps} class="break-ui-hub__col">
          <h2>{app_name} ({length(routes)})</h2>
          <ul class="break-ui-hub__list">
            <li :for={{label, path} <- routes} class="break-ui-hub__row">
              <a href={with_mode(path, @mode, @rtl?)} class="break-ui-hub__name">{label}</a>
              <span class="break-ui-hub__pills">
                <a href={with_mode(path, :demo, @rtl?)}>Demo</a>
                <a href={with_mode(path, :worst, @rtl?)}>Worst</a>
                <a href={with_mode(path, :empty, @rtl?)}>Empty</a>
                <a href={with_mode(path, :one, @rtl?)}>One</a>
                <a href={with_mode(path, :huge, @rtl?)}>1k</a>
              </span>
            </li>
          </ul>
        </section>
      </div>
    </main>
    """
  end

  defp with_mode(path, mode, rtl?) do
    uri = URI.parse(path)
    base_query = URI.decode_query(uri.query || "")

    query =
      base_query
      |> put_if(mode != :demo, "data", Atom.to_string(mode))
      |> put_if(rtl?, "dir", "rtl")

    case URI.encode_query(query) do
      "" -> uri.path
      qs -> uri.path <> "?" <> qs
    end
  end

  defp put_if(map, true, key, value), do: Map.put(map, key, value)
  defp put_if(map, false, key, _value), do: Map.delete(map, key)
end
