defmodule RegentsWeb.Keyfleet.Gateway do
  @moduledoc "The independent Keyfleet listener. Git and notebooks keep their own hosts."
  use Plug.Builder, init_mode: :runtime
  alias RegentsWeb.Keyfleet.Plugs.{CodeGateway, NotebookGateway}

  plug Plug.RequestId
  plug NotebookGateway
  plug CodeGateway
  plug :dispatch

  defp dispatch(%{method: method, request_path: "/healthz"} = conn, _)
       when method in ["GET", "HEAD"],
       do: send_resp(conn, 200, "")

  defp dispatch(%{method: method, request_path: "/.well-known/hub-jwks.json"} = conn, _)
       when method in ["GET", "HEAD"] do
    RegentsWeb.Keyfleet.HubJwksController.show(conn, %{})
  end

  defp dispatch(conn, _) do
    target =
      RegentsWeb.Endpoint.url() <>
        map_path(normalize_path(conn.request_path)) <> query_suffix(conn)

    status = if conn.method in ["GET", "HEAD"], do: 301, else: 308
    conn |> put_resp_header("location", target) |> send_resp(status, "")
  end

  defp normalize_path("/"), do: "/"

  defp normalize_path(path) do
    case String.trim_trailing(path, "/") do
      "" -> "/"
      trimmed -> trimmed
    end
  end

  defp map_path("/"), do: "/keyfleet"
  defp map_path("/account"), do: "/account"
  defp map_path("/account/" <> _rest = path), do: path
  defp map_path("/pair"), do: "/pair"
  defp map_path("/points"), do: "/account/points"
  defp map_path("/points/" <> _rest), do: "/account/points"
  defp map_path("/api/agents/v1"), do: "/api/agents/v1"
  defp map_path("/api/agents/v1/" <> _rest = path), do: path
  defp map_path("/api/v1/health"), do: "/api/v1/health"
  defp map_path("/api/v1/account"), do: "/api/v1/account"
  defp map_path("/api/v1/account/" <> _rest = path), do: path
  defp map_path("/api/v1/profile"), do: "/api/v1/profile"
  defp map_path("/api/v1/profile/" <> _rest = path), do: path
  defp map_path("/api/v1/messages/" <> _rest = path), do: path
  defp map_path("/api/v1"), do: "/api/v1/keyfleet"
  defp map_path("/api/v1/" <> rest), do: "/api/v1/keyfleet/" <> rest
  defp map_path(path), do: "/keyfleet" <> path

  defp query_suffix(%Plug.Conn{query_string: ""}), do: ""
  defp query_suffix(%Plug.Conn{query_string: query}), do: "?" <> query
end
