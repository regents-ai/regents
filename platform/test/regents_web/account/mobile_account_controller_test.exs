defmodule RegentsWeb.Account.MobileAccountControllerTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Account.MobileAccountController

  setup do
    original_privy = Application.get_env(:regents, :privy)

    on_exit(fn ->
      if original_privy == nil do
        Application.delete_env(:regents, :privy)
      else
        Application.put_env(:regents, :privy, original_privy)
      end
    end)

    :ok
  end

  test "mobile account and QR auth endpoints fail closed with 401 when unauthenticated" do
    Application.put_env(:regents, :privy, app_id: "test-app", verification_key: "test-key")

    for {method, path, action, params} <- [
          {:get, "/api/v1/mobile/account", :show, %{}},
          {:post, "/api/v1/mobile/qr-auth/challenges", :create_challenge,
           %{"target" => "regents_web", "origin" => "https://regents.sh"}},
          {:get, "/api/v1/mobile/qr-auth/qr_123456", :show_challenge,
           %{"challenge_id" => "qr_123456"}},
          {:post, "/api/v1/mobile/qr-auth/confirm", :confirm_challenge,
           %{
             "challengeId" => "qr_123456",
             "decision" => "approve",
             "biometricVerified" => true
           }}
        ] do
      conn =
        %{conn(method, path) | params: params}
        |> put_req_header("accept", "application/json")
        |> MobileAccountController.call(MobileAccountController.init(action))

      assert conn.status == 401
      assert get_resp_header(conn, "cache-control") == ["private, no-store"]
      assert get_resp_header(conn, "vary") == ["Authorization, Privy-Id-Token"]
      assert %{"error" => %{"code" => "authentication_required"}} = Jason.decode!(conn.resp_body)
    end
  end

  test "router dispatches all four /api/v1/mobile/* endpoints" do
    routes = RegentsWeb.Router.__routes__()

    expected = [
      {:get, "/api/v1/mobile/account", MobileAccountController, :show},
      {:post, "/api/v1/mobile/qr-auth/challenges", MobileAccountController, :create_challenge},
      {:get, "/api/v1/mobile/qr-auth/:challenge_id", MobileAccountController, :show_challenge},
      {:post, "/api/v1/mobile/qr-auth/confirm", MobileAccountController, :confirm_challenge}
    ]

    for {verb, path, plug, plug_opts} <- expected do
      assert Enum.any?(routes, fn route ->
               route.verb == verb and route.path == path and route.plug == plug and
                 route.plug_opts == plug_opts
             end),
             "expected route #{verb} #{path} -> #{inspect(plug)}.#{plug_opts}"
    end
  end
end
