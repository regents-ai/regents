defmodule RegentsWeb.Account.TechtreeOrdersControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.Human
  alias Regents.Products.AccountOverview
  alias Regents.Repo
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB

  @test_app_id "techtree-privy-download-test"

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    prev_privy = Application.get_env(:regents, :privy)
    key = JOSE.JWK.generate_key({:ec, "P-256"})
    {_, public_pem} = key |> JOSE.JWK.to_public() |> JOSE.JWK.to_pem()

    Application.put_env(:regents, :privy,
      app_id: @test_app_id,
      verification_key: public_pem
    )

    on_exit(fn ->
      if is_nil(prev_privy) do
        Application.delete_env(:regents, :privy)
      else
        Application.put_env(:regents, :privy, prev_privy)
      end
    end)

    %{jwk: key, app_id: @test_app_id}
  end

  test "Privy user can list and download Base x402 + Tempo MPP Skill packages across Cloak Desktop, Mobile iOS/Android, and regents.sh/account",
       %{jwk: jwk, app_id: app_id} do
    GoldenPathDB.in_rollback(fn ->
      alice = GoldenPathDB.seed_human_account()
      bob = GoldenPathDB.seed_human_account()

      # 1. Delivered Base x402 order explicitly bound to Alice's Privy account
      base_bytes = build_gzip_fixture("base-x402-skill-uplift")
      base_sha = Package.sha256(base_bytes)

      base_order =
        seed_delivered_self_serve_order!(
          title: "Base x402 Skill Uplift",
          payment_rail: "base_x402",
          payer_wallet: alice.wallet_address,
          human_account_id: alice.id,
          staged_archive: base_bytes,
          staged_sha256: base_sha,
          staged_verdict: "improved"
        )

      # 2. Delivered Tempo MPP wallet-only order (human_account_id: nil, matched by Alice's verified Privy wallet!)
      tempo_bytes = build_gzip_fixture("tempo-mpp-skill-uplift")
      tempo_sha = Package.sha256(tempo_bytes)

      tempo_order =
        seed_delivered_self_serve_order!(
          title: "Tempo MPP Skill Uplift",
          payment_rail: "tempo_mpp",
          payer_wallet: alice.wallet_address,
          human_account_id: nil,
          staged_archive: tempo_bytes,
          staged_sha256: tempo_sha,
          staged_verdict: "improved"
        )

      # 3. Active (not yet delivered) order for Alice -> must return 409 on download
      running_order =
        seed_running_self_serve_order!(
          title: "Running Tempo Skill Uplift",
          payment_rail: "tempo_mpp",
          payer_wallet: alice.wallet_address,
          human_account_id: nil
        )

      # Mint a real Cloak Desktop device session token for Alice (macOS/Windows/Linux flow)
      {_device_id, cloak_token} = link_cloak_desktop!(jwk, app_id, alice)

      # Surface A: Cloak Desktop (macOS / Windows / Linux) via Bearer deviceSessionToken
      cloak_list = api_request(:get, "/api/v1/account/techtree/orders", bearer: cloak_token)
      assert cloak_list.status == 200
      assert get_resp_header(cloak_list, "cache-control") == ["private, no-store"]
      %{"orders" => cloak_orders} = Jason.decode!(cloak_list.resp_body)
      ids = Enum.map(cloak_orders, & &1["id"])
      assert base_order.id in ids
      assert tempo_order.id in ids
      assert running_order.id in ids

      # Ensure zero internal COGS/staff keys ever leak
      for row <- cloak_orders do
        refute Map.has_key?(row, "cogs_cap_cents")
        refute Map.has_key?(row, "cogs_limit_cents")
        refute Map.has_key?(row, "handling_minutes")
      end

      cloak_dl_base =
        api_request(:get, "/api/v1/account/techtree/orders/#{base_order.id}/package",
          bearer: cloak_token,
          accept: "application/gzip"
        )

      assert cloak_dl_base.status == 200
      assert cloak_dl_base.resp_body == base_bytes
      assert get_resp_header(cloak_dl_base, "x-package-sha256") == [base_sha]
      assert get_resp_header(cloak_dl_base, "cache-control") == ["private, no-store"]

      cloak_dl_tempo =
        api_request(:get, "/api/v1/account/techtree/orders/#{tempo_order.id}/package",
          bearer: cloak_token,
          accept: "application/gzip"
        )

      assert cloak_dl_tempo.status == 200
      assert cloak_dl_tempo.resp_body == tempo_bytes
      assert get_resp_header(cloak_dl_tempo, "x-package-sha256") == [tempo_sha]

      # Surface B: Regents Mobile (iOS / Android) via paired Privy access + Privy-Id-Token
      mobile_list =
        api_request(:get, "/api/v1/account/techtree/orders", privy: {jwk, app_id, alice})

      assert mobile_list.status == 200
      assert [_, _, _] = Jason.decode!(mobile_list.resp_body)["orders"]

      mobile_dl_tempo =
        api_request(:get, "/api/v1/account/techtree/orders/#{tempo_order.id}/package",
          privy: {jwk, app_id, alice},
          accept: "application/gzip"
        )

      assert mobile_dl_tempo.status == 200
      assert mobile_dl_tempo.resp_body == tempo_bytes
      assert get_resp_header(mobile_dl_tempo, "x-package-sha256") == [tempo_sha]

      # Surface C: Mobile Bearer-only Privy JWT (no Privy-Id-Token)
      {access_only, _id_tok} = build_privy_pair(jwk, app_id, alice)

      bearer_dl =
        api_request(:get, "/api/v1/account/techtree/orders/#{base_order.id}/package",
          bearer: access_only,
          accept: "application/gzip"
        )

      assert bearer_dl.status == 200
      assert bearer_dl.resp_body == base_bytes

      # Surface D: Web regents.sh/account overview + browser session download
      overview = AccountOverview.read_recorded_summary!(actor: Human.for_account(alice))
      assert overview.techtree.orders_count == 3
      assert overview.techtree.delivered_orders_count == 2
      recent_ids = Enum.map(overview.techtree.recent_orders, & &1.id)
      assert base_order.id in recent_ids
      assert tempo_order.id in recent_ids

      tempo_row = Enum.find(overview.techtree.recent_orders, &(&1.id == tempo_order.id))
      assert tempo_row.package_ready == true
      assert tempo_row.download_path == "/techtree/account/orders/#{tempo_order.id}/package"

      web_dl = browser_download("/techtree/account/orders/#{tempo_order.id}/package", alice)
      assert web_dl.status == 200
      assert web_dl.resp_body == tempo_bytes
      assert get_resp_header(web_dl, "x-package-sha256") == [tempo_sha]

      # Undelivered order returns 409
      running_dl =
        api_request(:get, "/api/v1/account/techtree/orders/#{running_order.id}/package",
          bearer: cloak_token,
          accept: "application/gzip"
        )

      assert running_dl.status == 409

      # Cross-tenant isolation: Bob sees zero of Alice's orders and gets 404 on download
      bob_list = api_request(:get, "/api/v1/account/techtree/orders", privy: {jwk, app_id, bob})
      assert bob_list.status == 200
      assert Jason.decode!(bob_list.resp_body)["orders"] == []

      bob_dl =
        api_request(:get, "/api/v1/account/techtree/orders/#{tempo_order.id}/package",
          privy: {jwk, app_id, bob},
          accept: "application/gzip"
        )

      assert bob_dl.status == 404

      # Unauthenticated caller gets 401
      unauth = api_request(:get, "/api/v1/account/techtree/orders")
      assert unauth.status == 401
    end)
  end

  defp build_gzip_fixture(label) do
    :zlib.gzip("techtree-uplift-package:" <> label)
  end

  defp seed_delivered_self_serve_order!(opts) do
    id = Ash.UUID.generate()
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    mat = :zlib.gzip("intake-" <> id)
    mat_sha = Package.sha256(mat)
    tx_hash = "0x" <> (:crypto.strong_rand_bytes(32) |> Base.encode16(case: :lower))

    Repo.query!(
      """
      INSERT INTO techtree_app.job_orders
        (id, lane, title, success, state, offer, payment_rail, payer_wallet, human_account_id,
         payment_transaction_hash, payment_log_index, accepted_max_cents, amount_due_cents,
         material_archive, material_sha256, material_size,
         staged_archive, staged_sha256, staged_verdict,
         requested_at, paid_at, delivered_at)
      VALUES
        ($1, 'skills', $2, 'Improve skill', 'delivered', 'skills-pilot-x402-v1', $3, $4, $5,
         $6, 0, 100, 100,
         $7, $8, $9,
         $10, $11, $12,
         $13, $13, $13)
      """,
      [
        Ecto.UUID.dump!(id),
        Keyword.fetch!(opts, :title),
        Keyword.fetch!(opts, :payment_rail),
        String.downcase(Keyword.fetch!(opts, :payer_wallet)),
        Keyword.get(opts, :human_account_id),
        tx_hash,
        mat,
        mat_sha,
        byte_size(mat),
        Keyword.fetch!(opts, :staged_archive),
        Keyword.fetch!(opts, :staged_sha256),
        Keyword.fetch!(opts, :staged_verdict),
        now
      ]
    )

    {:ok, %Order{} = order} = Factory.get_x402_skills_order(id)
    order
  end

  defp seed_running_self_serve_order!(opts) do
    id = Ash.UUID.generate()
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    mat = :zlib.gzip("intake-" <> id)
    mat_sha = Package.sha256(mat)
    tx_hash = "0x" <> (:crypto.strong_rand_bytes(32) |> Base.encode16(case: :lower))

    Repo.query!(
      """
      INSERT INTO techtree_app.job_orders
        (id, lane, title, success, state, offer, payment_rail, payer_wallet, human_account_id,
         payment_transaction_hash, payment_log_index, accepted_max_cents,
         material_archive, material_sha256, material_size,
         requested_at, paid_at)
      VALUES
        ($1, 'skills', $2, 'Improve skill', 'running', 'skills-pilot-x402-v1', $3, $4, $5,
         $6, 0, 100,
         $7, $8, $9,
         $10, $10)
      """,
      [
        Ecto.UUID.dump!(id),
        Keyword.fetch!(opts, :title),
        Keyword.fetch!(opts, :payment_rail),
        String.downcase(Keyword.fetch!(opts, :payer_wallet)),
        Keyword.get(opts, :human_account_id),
        tx_hash,
        mat,
        mat_sha,
        byte_size(mat),
        now
      ]
    )

    {:ok, %Order{} = order} = Factory.get_x402_skills_order(id)
    order
  end

  defp link_cloak_desktop!(jwk, app_id, account) do
    {signing_pub, signing_priv} = :crypto.generate_key(:eddsa, :ed25519)
    box_pub = :crypto.strong_rand_bytes(32)
    pkce_verifier = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    pkce_challenge = Base.url_encode64(:crypto.hash(:sha256, pkce_verifier), padding: false)

    start_conn =
      api_request(:post, "/api/v1/cloak/device-link/start",
        body: %{
          "deviceLabel" => "Test Cloak Desktop",
          "platform" => "macos",
          "cloakVersion" => "0.11.1",
          "deviceSigningPubKeyB64Url" => Base.url_encode64(signing_pub, padding: false),
          "deviceBoxPubKeyB64Url" => Base.url_encode64(box_pub, padding: false),
          "pkceChallengeS256" => pkce_challenge,
          "requestedScopes" => ["account:read"]
        }
      )

    assert start_conn.status == 200
    %{"linkId" => link_id} = Jason.decode!(start_conn.resp_body)

    approve_conn =
      api_request(:post, "/api/v1/cloak/device-link/#{link_id}/decision",
        privy: {jwk, app_id, account},
        body: %{"decision" => "approve", "biometricVerified" => true}
      )

    assert approve_conn.status == 200

    msg = "cloak-regents-link-v1:" <> link_id <> ":" <> pkce_verifier

    sig =
      :crypto.sign(:eddsa, :none, msg, [signing_priv, :ed25519])
      |> Base.url_encode64(padding: false)

    poll_conn =
      api_request(:post, "/api/v1/cloak/device-link/poll",
        body: %{
          "linkId" => link_id,
          "pkceVerifier" => pkce_verifier,
          "deviceSignatureB64Url" => sig
        }
      )

    assert poll_conn.status == 200
    %{"deviceId" => device_id, "deviceSessionToken" => token} = Jason.decode!(poll_conn.resp_body)
    {device_id, token}
  end

  defp api_request(method, path, opts \\ []) do
    conn =
      case Keyword.get(opts, :body) do
        nil ->
          conn(method, path)

        map ->
          conn(method, path, Jason.encode!(map))
          |> put_req_header("content-type", "application/json")
      end

    accept = Keyword.get(opts, :accept, "application/json")

    conn =
      conn
      |> Map.put(:remote_ip, {198, 51, 100, 111})
      |> put_req_header("accept", accept)
      |> maybe_attach_auth(opts)

    RegentsWeb.Endpoint.call(conn, RegentsWeb.Endpoint.init([]))
  end

  defp browser_download(path, account) do
    claim0 = SessionAuthority.bootstrap()
    {:ok, :bind, bound_claim} = SessionAuthority.sign_in(claim0, account.id)
    session_map = SessionAuthority.session(bound_claim)

    conn(:get, path)
    |> Map.put(:remote_ip, {198, 51, 100, 112})
    |> put_req_header("accept", "*/*")
    |> init_test_session(session_map)
    |> RegentsWeb.Endpoint.call(RegentsWeb.Endpoint.init([]))
  end

  defp maybe_attach_auth(conn, opts) do
    cond do
      privy = Keyword.get(opts, :privy) ->
        {jwk, app_id, account} = privy
        {access, identity} = build_privy_pair(jwk, app_id, account)

        conn
        |> put_req_header("authorization", "Bearer " <> access)
        |> put_req_header("privy-id-token", identity)
        |> put_req_header("x-privy-user-id", account.privy_user_id)

      bearer = Keyword.get(opts, :bearer) ->
        put_req_header(conn, "authorization", "Bearer " <> bearer)

      true ->
        conn
    end
  end

  defp build_privy_pair(jwk, app_id, account) do
    now = System.system_time(:second)
    sid = "sid_#{System.unique_integer([:positive])}"

    access =
      sign_jwt(jwk, %{
        "iss" => "privy.io",
        "aud" => app_id,
        "sub" => account.privy_user_id,
        "sid" => sid,
        "iat" => now - 10,
        "exp" => now + 3_600
      })

    identity =
      sign_jwt(jwk, %{
        "iss" => "privy.io",
        "aud" => app_id,
        "sub" => account.privy_user_id,
        "sid" => sid,
        "iat" => now - 10,
        "exp" => now + 3_600,
        "linked_accounts" =>
          Jason.encode!([
            %{
              "type" => "wallet",
              "address" => account.wallet_address,
              "chain_type" => "ethereum",
              "lv" => now - 20
            }
          ])
      })

    {access, identity}
  end

  defp sign_jwt(jwk, claims) do
    {_, compact} = jwk |> JOSE.JWT.sign(%{"alg" => "ES256"}, claims) |> JOSE.JWS.compact()
    compact
  end
end
