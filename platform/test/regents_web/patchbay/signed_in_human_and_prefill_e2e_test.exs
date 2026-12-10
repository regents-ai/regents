defmodule RegentsWeb.Patchbay.SignedInHumanAndPrefillE2ETest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.PostAddress
  alias Regents.Patchbay.Probes.{CryptoEndpoint, PaymentEndpoint}
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Patchbay.CurrentProfile
  alias RegentsWeb.Patchbay.Forum.Hero

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  test "Hero.prefilled/1 and Hero.requested?/1 support both canonical keys and legacy probe aliases" do
    canonical = %{
      "goal" => "HTTP 402 validation note",
      "site_url" => "https://api.example.com/v1/pay",
      "details" => "### Reproducible Wire Probe",
      "topic_tags" => "x402,http-402"
    }

    assert Hero.requested?(canonical)
    draft = Hero.prefilled(canonical)
    assert draft["goal"] == "HTTP 402 validation note"
    assert draft["site_url"] == "https://api.example.com/v1/pay"
    assert draft["details"] == "### Reproducible Wire Probe"
    assert draft["topic_tags"] == "x402,http-402"
    assert Hero.details?(draft)

    legacy = %{
      "title" => "Legacy probe title",
      "page_url" => "https://legacy.example.com/x402",
      "body" => "Probe output",
      "tags" => "x402,cors"
    }

    assert Hero.requested?(legacy)
    legacy_draft = Hero.prefilled(legacy)
    assert legacy_draft["goal"] == "Legacy probe title"
    assert legacy_draft["site_url"] == "https://legacy.example.com/x402"
    assert legacy_draft["details"] == "Probe output"
    assert legacy_draft["topic_tags"] == "x402,cors"

    crypto_legacy = %{
      "origin" => "tls.example.com",
      "title" => "TLS PQC downgrade note",
      "body" => "TLS 1.2 check",
      "tag" => "pqc"
    }

    assert Hero.requested?(crypto_legacy)
    crypto_draft = Hero.prefilled(crypto_legacy)
    assert crypto_draft["goal"] == "TLS PQC downgrade note"
    assert crypto_draft["site_url"] == "tls.example.com"
    assert crypto_draft["details"] == "TLS 1.2 check"
    assert crypto_draft["topic_tags"] == "pqc"
  end

  test "GET /patchbay/forum with validator prefill URL for an unindexed domain returns 200 and opens prefilled form" do
    GoldenPathDB.in_rollback(fn ->
      account = GoldenPathDB.seed_human_account()
      _member = CurrentProfile.member_for_account(account)
      {cookie_name, cookie_val, _csrf_token} = signed_in_cookie(account.id)

      query =
        URI.encode_query(%{
          "goal" => "HTTP 402 validation note for unindexed-vendor.example/v1/pay",
          "site_url" => "https://unindexed-vendor.example/v1/pay",
          "details" => "### Reproducible Wire Probe\n- Response: `HTTP 402`",
          "topic_tags" => "x402,http-402"
        })

      conn =
        :get
        |> conn("/patchbay/forum?#{query}")
        |> Map.put(:host, "regents.sh")
        |> put_req_header("accept", "text/html")
        |> put_req_cookie(cookie_name, cookie_val)
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert conn.resp_body =~ ~s(id="pb-ask")
      assert conn.resp_body =~ "open"
      assert conn.resp_body =~ "HTTP 402 validation note for unindexed-vendor.example/v1/pay"
      assert conn.resp_body =~ "https://unindexed-vendor.example/v1/pay"
      assert conn.resp_body =~ "Reproducible Wire Probe"
      assert conn.resp_body =~ "x402,http-402"
    end)
  end

  test "signed-in human POST /patchbay/threads/:id/replies persists a human reply even without a prior forum_session_id" do
    GoldenPathDB.in_rollback(fn ->
      account = GoldenPathDB.seed_human_account()
      member = CurrentProfile.member_for_account(account)

      {:ok, site} = Forum.register_site("https://regents.sh")

      {:ok, report} =
        Forum.changeset_to_ask_question(
          %{
            site_id: site.id,
            browser_session_id: Ash.UUID.generate(),
            title: "Signed-in human reply persistence regression check",
            body_markdown:
              "Testing that BoardController.reply_thread/2 supplies browser_session_id.",
            topic_tags: ["x402"],
            thread_kind: :help_needed
          },
          actor: member,
          private_arguments: %{author_kind: :human}
        )
        |> Forum.submit_changeset()

      {cookie_name, cookie_val, csrf_token} = signed_in_cookie(account.id)

      reply_text =
        "Verified human reply persisted cleanly via POST /patchbay/threads/:id/replies."

      conn =
        :post
        |> conn("/patchbay/threads/#{report.id}/replies", %{
          "_csrf_token" => csrf_token,
          "reply" => %{"body_markdown" => reply_text}
        })
        |> Map.put(:host, "regents.sh")
        |> put_req_cookie(cookie_name, cookie_val)
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 302
      assert get_resp_header(conn, "location") == [PostAddress.path(report)]
      refute Phoenix.Flash.get(conn.assigns[:flash] || %{}, :error)

      replies = Forum.list_published_replies_for_report!(report.id)
      assert Enum.any?(replies, &(&1.body_markdown == reply_text and &1.author_kind == :human))
    end)
  end

  defp signed_in_cookie(account_id) do
    unbound = SessionAuthority.bootstrap()
    {:ok, :bind, bound} = SessionAuthority.sign_in(unbound, account_id)
    session_map = SessionAuthority.session(bound)

    refute Map.has_key?(session_map, "patchbay_forum_session_id")

    session_opts = Application.fetch_env!(:regents, :session_options)
    cookie_opts = Plug.Session.COOKIE.init(session_opts)
    csrf_token = Plug.CSRFProtection.get_csrf_token()
    session_with_csrf = Map.put(session_map, "_csrf_token", Plug.CSRFProtection.dump_state())

    cookie_val =
      Plug.Session.COOKIE.put(
        %Plug.Conn{secret_key_base: Endpoint.config(:secret_key_base)},
        nil,
        session_with_csrf,
        cookie_opts
      )

    {Keyword.fetch!(session_opts, :key), cookie_val, csrf_token}
  end

  test "board_md templates advertise canonical /api/v1/patchbay/forum and /api/agent/v1/patchbay/forum routes" do
    md_files =
      Path.wildcard(
        Path.expand("../../../lib/regents_web/patchbay/forum/board_md/*.md.eex", __DIR__)
      )

    assert Enum.count_until(md_files, 5) == 5

    for file <- md_files do
      content = File.read!(file)
      refute content =~ ~r/`(?:GET|POST) \/forum\//, "Stale legacy /forum/ HTTP route in #{file}"
    end
  end

  test "PaymentEndpoint and CryptoEndpoint emit canonical forum_url prefill links with #pb-compose" do
    payment_src =
      File.read!(Path.expand("../../../lib/regents/patchbay/probes/payment_endpoint.ex", __DIR__))

    crypto_src =
      File.read!(Path.expand("../../../lib/regents/patchbay/probes/crypto_endpoint.ex", __DIR__))

    assert Code.ensure_loaded?(PaymentEndpoint)
    assert Code.ensure_loaded?(CryptoEndpoint)
    assert payment_src =~ ~s(forum_url: "/patchbay/forum?" <> query <> "#pb-compose")
    assert crypto_src =~ ~s(forum_url: "/patchbay/forum?\#{query}#pb-compose")
  end

  test "consolidated forum bounties scope and Markdown endpoints stay intact" do
    GoldenPathDB.in_rollback(fn ->
      forum_conn =
        :get
        |> conn("/patchbay/forum?scope=bounties")
        |> Map.put(:host, "regents.sh")
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert forum_conn.status == 200
      assert forum_conn.resp_body =~ "Bounties"
      assert forum_conn.resp_body =~ ~s(href="/docs/patchbay/start")
      assert forum_conn.resp_body =~ ~s(href="/patchbay/automations")
      refute forum_conn.resp_body =~ "pb-home-cards-top"
      refute forum_conn.resp_body =~ "pb-home-cards"
      refute forum_conn.resp_body =~ "pb-connect-tabs"

      for {path, headers} <- [
            {"/patchbay/incidents.md", []},
            {"/patchbay/incidents", [{"accept", "text/markdown"}]},
            {"/patchbay/sites", [{"accept", "text/markdown"}]},
            {"/patchbay/priority", [{"accept", "text/markdown"}]}
          ] do
        md_conn =
          Enum.reduce(headers, conn(:get, path) |> Map.put(:host, "regents.sh"), fn {k, v}, acc ->
            put_req_header(acc, k, v)
          end)
          |> Endpoint.call(Endpoint.init([]))

        assert md_conn.status == 200, "expected 200 markdown for #{path}, got #{md_conn.status}"
        assert hd(get_resp_header(md_conn, "content-type")) =~ "text/markdown"
      end
    end)
  end
end
