defmodule Regents.Security.P1PaymentsAndSsrfTest do
  use ExUnit.Case, async: false

  alias RegentPayments.{PaymentReceipt, Purchase, ReceiptVerifier, USDC}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Patchbay.{Escrow, Forum}
  alias Regents.Patchbay.Forum.TakeSitePicture
  alias Regents.Test.GoldenPathDB

  defmodule TestOffer do
    @behaviour RegentPayments.Offer

    @impl true
    def kind, do: :test_sec_offer

    @impl true
    def target_type, do: :test_target

    @impl true
    def resumes?, do: true

    @impl true
    def payer?(%{id: id}) when is_binary(id), do: true
    def payer?(_), do: false

    @impl true
    def freeze(%{target_id: target_id, amount_atomic: amount, pay_to: pay_to}, _actor) do
      {:ok,
       %{
         target_id: target_id,
         amount_atomic: amount,
         pay_to_address: pay_to,
         payload: %{"pay_to_address" => pay_to},
         recipient_snapshot: [%{"address" => pay_to}],
         effect_summary: "Security regression test offer"
       }}
    end

    @impl true
    def carry_out(intent, receipt, _actor, _context) do
      if pid = Process.get(:test_offer_listener),
        do: send(pid, {:carried_out, intent.id, receipt})

      {:ok, :complete}
    end
  end

  defmodule StubFacilitator do
    def verify(_payment, _requirement), do: {:ok, %{status: 200, body: %{"isValid" => true}}}

    def settle(_payment, _requirement) do
      {:ok, %{status: 200, body: Process.get(:stub_facilitator_settle_body)}}
    end
  end

  @transfer_topic "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
  @payer "0x1111111111111111111111111111111111111111"
  @pay_to "0x9999999999999999999999999999999999999999"
  @attacker "0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  @valid_tx "0x" <> String.duplicate("ab", 32)

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  defp padded_topic("0x" <> hex) do
    "0x" <> String.duplicate("0", 24) <> String.downcase(hex)
  end

  defp amount_hex(amount) do
    "0x" <> (amount |> Integer.to_string(16) |> String.pad_leading(64, "0"))
  end

  defp valid_receipt(opts \\ []) do
    tx = Keyword.get(opts, :tx_hash, @valid_tx)
    status = Keyword.get(opts, :status, "0x1")
    asset = Keyword.get(opts, :asset, USDC.asset())
    from = Keyword.get(opts, :from, @payer)
    to = Keyword.get(opts, :to, @pay_to)
    amount = Keyword.get(opts, :amount, 2_000_000)
    removed = Keyword.get(opts, :removed, false)

    %{
      "transactionHash" => tx,
      "status" => status,
      "logs" => [
        %{
          "address" => asset,
          "topics" => [@transfer_topic, padded_topic(from), padded_topic(to)],
          "data" => amount_hex(amount),
          "removed" => removed
        }
      ]
    }
  end

  defp base_request(overrides) do
    Map.merge(
      %{
        tx_hash: @valid_tx,
        network: USDC.network(),
        asset: USDC.asset(),
        payer: @payer,
        pay_to: @pay_to,
        amount_atomic: 2_000_000,
        rpc_url: "https://rpc.test.local",
        poll_attempts: 2,
        poll_interval_ms: 0
      },
      overrides
    )
  end

  describe "P1-4: RegentPayments.ReceiptVerifier independent on-chain verification" do
    test "rejects nil and malformed transaction hashes before calling RPC" do
      assert {:error, :invalid_transaction_hash} = ReceiptVerifier.normalize_tx_hash(nil)
      assert {:error, :invalid_transaction_hash} = ReceiptVerifier.normalize_tx_hash("")
      assert {:error, :invalid_transaction_hash} = ReceiptVerifier.normalize_tx_hash("0x1234")

      assert {:error, :invalid_transaction_hash} =
               ReceiptVerifier.normalize_tx_hash("0x" <> String.duplicate("g", 64))

      upper = "0x" <> String.duplicate("AB", 32)
      assert {:ok, @valid_tx} = ReceiptVerifier.normalize_tx_hash("  #{upper}  ")
    end

    test "rejects reverted 0x0 receipt" do
      rpc_client = fn _url, "eth_getTransactionReceipt", [@valid_tx] ->
        {:ok, valid_receipt(status: "0x0")}
      end

      assert {:error, :transaction_reverted} =
               ReceiptVerifier.Rpc.verify_transfer(base_request(%{rpc_client: rpc_client}))
    end

    test "rejects mismatched Transfer recipient, payer, insufficient amount, wrong contract, and removed log" do
      for {label, receipt_opts} <- [
            {:wrong_recipient, [to: @attacker]},
            {:wrong_payer, [from: @attacker]},
            {:insufficient_amount, [amount: 1_999_999]},
            {:wrong_token_contract, [asset: @attacker]},
            {:removed_log, [removed: true]}
          ] do
        rpc_client = fn _url, "eth_getTransactionReceipt", [@valid_tx] ->
          {:ok, valid_receipt(receipt_opts)}
        end

        assert {:error, :transfer_mismatch} =
                 ReceiptVerifier.Rpc.verify_transfer(base_request(%{rpc_client: rpc_client})),
               "expected :transfer_mismatch for #{label}"
      end
    end

    test "accepts valid 0x1 receipt with matching USDC Transfer log and retries transient nil receipt" do
      {:ok, counter} = Agent.start_link(fn -> 0 end)

      rpc_client = fn _url, "eth_getTransactionReceipt", [@valid_tx] ->
        attempt = Agent.get_and_update(counter, fn n -> {n + 1, n + 1} end)
        if attempt == 1, do: {:ok, nil}, else: {:ok, valid_receipt()}
      end

      assert :ok =
               ReceiptVerifier.Rpc.verify_transfer(
                 base_request(%{rpc_client: rpc_client, poll_attempts: 3})
               )

      assert Agent.get(counter, & &1) == 2
      Agent.stop(counter)
    end

    test "fails closed with :receipt_not_found when receipt never appears" do
      rpc_client = fn _url, "eth_getTransactionReceipt", [@valid_tx] -> {:ok, nil} end

      assert {:error, :receipt_not_found} =
               ReceiptVerifier.Rpc.verify_transfer(
                 base_request(%{rpc_client: rpc_client, poll_attempts: 2})
               )
    end
  end

  describe "P1-4: PaymentReceipt enforces non-nullable lowercase 32-byte transaction_hash" do
    test "rejects nil and invalid hex transaction_hash at the resource changeset layer" do
      base_attrs = %{
        payment_intent_id: Ash.UUID.generate(),
        payer_address: @payer,
        network: USDC.network(),
        asset: USDC.asset(),
        amount_atomic: 2_000_000,
        facilitator: "https://x402.org/facilitator",
        payment_response: %{"success" => true},
        settled_at: DateTime.utc_now()
      }

      # Direct attribute validation unit test; receipt policies are enforced separately.
      cs_nil =
        PaymentReceipt
        |> Ash.Changeset.for_create(:record, Map.put(base_attrs, :transaction_hash, nil),
          authorize?: false
        )

      refute cs_nil.valid?

      # Direct attribute validation unit test; receipt policies are enforced separately.
      cs_bad =
        PaymentReceipt
        |> Ash.Changeset.for_create(:record, Map.put(base_attrs, :transaction_hash, "0xnothex"),
          authorize?: false
        )

      refute cs_bad.valid?

      # Direct attribute validation unit test; receipt policies are enforced separately.
      cs_upper =
        PaymentReceipt
        |> Ash.Changeset.for_create(
          :record,
          Map.put(base_attrs, :transaction_hash, "0x" <> String.duplicate("AB", 32)),
          authorize?: false
        )

      assert Ash.Changeset.get_attribute(cs_upper, :transaction_hash) == @valid_tx
      assert cs_upper.valid?
    end
  end

  describe "P1-4: Escrow.check_landed/1 verifies receipt status == 0x1" do
    test "accepts status 0x1 and rejects reverted status 0x0" do
      {:ok, listen} =
        :gen_tcp.listen(0, [:binary, {:active, false}, {:ip, {127, 0, 0, 1}}, {:reuseaddr, true}])

      {:ok, port} = :inet.port(listen)

      server =
        Task.async(fn ->
          for status <- ["0x1", "0x0"] do
            {:ok, sock} = :gen_tcp.accept(listen, 5_000)
            {:ok, _req} = :gen_tcp.recv(sock, 0, 5_000)

            body =
              Jason.encode!(%{
                "jsonrpc" => "2.0",
                "id" => 1,
                "result" => %{
                  "transactionHash" => @valid_tx,
                  "status" => status,
                  "blockNumber" => "0x10"
                }
              })

            resp =
              "HTTP/1.1 200 OK\r\n" <>
                "content-type: application/json\r\n" <>
                "content-length: #{byte_size(body)}\r\n" <>
                "connection: close\r\n\r\n" <> body

            :ok = :gen_tcp.send(sock, resp)
            :gen_tcp.close(sock)
          end

          :gen_tcp.close(listen)
        end)

      prev_escrow = Application.get_env(:regents, :escrow)

      Application.put_env(:regents, :escrow,
        contract_address: "0x1111111111111111111111111111111111111111",
        operator_private_key: "0x" <> String.duplicate("1", 64),
        rpc_url: "http://127.0.0.1:#{port}"
      )

      on_exit(fn ->
        if is_nil(prev_escrow),
          do: Application.delete_env(:regents, :escrow),
          else: Application.put_env(:regents, :escrow, prev_escrow)
      end)

      assert :ok = Escrow.check_landed(@valid_tx)
      assert {:error, :reverted} = Escrow.check_landed(@valid_tx)
      Task.await(server, 5_000)
    end
  end

  describe "P1-4: Purchase.execute/3 end-to-end on-chain verification gate" do
    setup do
      prev_offers = Application.get_env(:regent_payments, :offers, [])
      prev_fac = Application.fetch_env(:regent_payments, :facilitator_client)
      prev_verifier = Application.fetch_env(:regent_payments, :receipt_verifier)
      prev_rpc = Application.fetch_env(:regent_payments, :base_rpc_url)
      prev_attempts = Application.fetch_env(:regent_payments, :receipt_poll_attempts)
      prev_interval = Application.fetch_env(:regent_payments, :receipt_poll_interval_ms)

      Application.put_env(:regent_payments, :offers, [TestOffer | prev_offers])
      Application.put_env(:regent_payments, :facilitator_client, StubFacilitator)
      Application.put_env(:regent_payments, :receipt_verifier, ReceiptVerifier.Rpc)
      Application.put_env(:regent_payments, :receipt_poll_attempts, 1)
      Application.put_env(:regent_payments, :receipt_poll_interval_ms, 0)

      on_exit(fn ->
        Application.put_env(:regent_payments, :offers, prev_offers)

        for {k, prev} <- [
              {:facilitator_client, prev_fac},
              {:receipt_verifier, prev_verifier},
              {:base_rpc_url, prev_rpc},
              {:receipt_poll_attempts, prev_attempts},
              {:receipt_poll_interval_ms, prev_interval}
            ] do
          case prev do
            {:ok, old} -> Application.put_env(:regent_payments, k, old)
            :error -> Application.delete_env(:regent_payments, k)
          end
        end

        Process.delete(:stub_facilitator_settle_body)
        Process.delete(:test_offer_listener)
      end)

      :ok
    end

    defp start_rpc_server(receipt_body) do
      {:ok, listen} =
        :gen_tcp.listen(0, [:binary, {:active, false}, {:ip, {127, 0, 0, 1}}, {:reuseaddr, true}])

      {:ok, port} = :inet.port(listen)

      task =
        Task.async(fn ->
          case :gen_tcp.accept(listen, 5_000) do
            {:ok, sock} ->
              {:ok, _req} = :gen_tcp.recv(sock, 0, 5_000)
              body = Jason.encode!(%{"jsonrpc" => "2.0", "id" => 1, "result" => receipt_body})

              resp =
                "HTTP/1.1 200 OK\r\n" <>
                  "content-type: application/json\r\n" <>
                  "content-length: #{byte_size(body)}\r\n" <>
                  "connection: close\r\n\r\n" <> body

              :ok = :gen_tcp.send(sock, resp)
              :gen_tcp.close(sock)

            _ ->
              :ok
          end

          :gen_tcp.close(listen)
        end)

      {"http://127.0.0.1:#{port}", task}
    end

    defp signed_payment(requirement, from) do
      now = System.os_time(:second)

      %{
        "x402Version" => 2,
        "accepted" => requirement,
        "payload" => %{
          "signature" => "0x" <> String.duplicate("11", 65),
          "authorization" => %{
            "from" => from,
            "to" => requirement["payTo"],
            "value" => requirement["amount"],
            "validAfter" => Integer.to_string(now - 60),
            "validBefore" => Integer.to_string(now + 300),
            "nonce" => "0x" <> String.duplicate("22", 32)
          }
        }
      }
    end

    test "rejects nil tx_hash, reverted 0x0 receipt, and mismatched Transfer without carrying out offer; accepts verified 0x1 receipt" do
      GoldenPathDB.in_rollback(fn ->
      actor = %{id: Ash.UUID.generate()}
      Process.put(:test_offer_listener, self())

      # 1. Nil transaction hash from facilitator -> rejected, carry_out never runs.
      {:ok, intent_nil} =
        Purchase.prepare(
          TestOffer,
          %{target_id: Ash.UUID.generate(), amount_atomic: 2_000_000, pay_to: @pay_to},
          actor
        )

      Process.put(:stub_facilitator_settle_body, %{"success" => true})

      assert {:payment_rejected, failed_nil, _msg} =
               Purchase.execute(actor, intent_nil.id, %{
                 payment: signed_payment(Purchase.requirement(intent_nil), @payer),
                 payer: @payer,
                 context: %{}
               })

      assert failed_nil.status == :failed
      refute_received {:carried_out, _, _}

      # 2. Reverted 0x0 on-chain receipt -> rejected, carry_out never runs.
      tx_reverted = "0x" <> String.duplicate("1a", 32)

      {rpc_url_rev, task_rev} =
        start_rpc_server(valid_receipt(tx_hash: tx_reverted, status: "0x0"))

      Application.put_env(:regent_payments, :base_rpc_url, rpc_url_rev)

      {:ok, intent_rev} =
        Purchase.prepare(
          TestOffer,
          %{target_id: Ash.UUID.generate(), amount_atomic: 2_000_000, pay_to: @pay_to},
          actor
        )

      Process.put(:stub_facilitator_settle_body, %{
        "success" => true,
        "transaction" => tx_reverted
      })

      assert {:payment_rejected, failed_rev, _msg} =
               Purchase.execute(actor, intent_rev.id, %{
                 payment: signed_payment(Purchase.requirement(intent_rev), @payer),
                 payer: @payer,
                 context: %{}
               })

      assert failed_rev.status == :failed
      refute_received {:carried_out, _, _}
      Task.await(task_rev, 5_000)

      # 3. Mismatched Transfer recipient -> rejected, carry_out never runs.
      tx_mismatch = "0x" <> String.duplicate("2b", 32)

      {rpc_url_mis, task_mis} =
        start_rpc_server(valid_receipt(tx_hash: tx_mismatch, to: @attacker))

      Application.put_env(:regent_payments, :base_rpc_url, rpc_url_mis)

      {:ok, intent_mis} =
        Purchase.prepare(
          TestOffer,
          %{target_id: Ash.UUID.generate(), amount_atomic: 2_000_000, pay_to: @pay_to},
          actor
        )

      Process.put(:stub_facilitator_settle_body, %{
        "success" => true,
        "transaction" => tx_mismatch
      })

      assert {:payment_rejected, failed_mis, _msg} =
               Purchase.execute(actor, intent_mis.id, %{
                 payment: signed_payment(Purchase.requirement(intent_mis), @payer),
                 payer: @payer,
                 context: %{}
               })

      assert failed_mis.status == :failed
      refute_received {:carried_out, _, _}
      Task.await(task_mis, 5_000)

      # 4. Valid 0x1 receipt with matching Base USDC Transfer -> applied with lowercase tx_hash!
      tx_ok_upper = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :upper)
      tx_ok_lower = String.downcase(tx_ok_upper)
      {rpc_url_ok, task_ok} = start_rpc_server(valid_receipt(tx_hash: tx_ok_lower))
      Application.put_env(:regent_payments, :base_rpc_url, rpc_url_ok)

      {:ok, intent_ok} =
        Purchase.prepare(
          TestOffer,
          %{target_id: Ash.UUID.generate(), amount_atomic: 2_000_000, pay_to: @pay_to},
          actor
        )

      Process.put(:stub_facilitator_settle_body, %{
        "success" => true,
        "transaction" => tx_ok_upper
      })

      assert {:applied, applied, receipt} =
               Purchase.execute(actor, intent_ok.id, %{
                 payment: signed_payment(Purchase.requirement(intent_ok), @payer),
                 payer: @payer,
                 context: %{}
               })

      assert applied.status == :applied
      assert receipt.transaction_hash == tx_ok_lower
      assert_received {:carried_out, carried_id, _receipt}
      assert carried_id == intent_ok.id
      Task.await(task_ok, 5_000)
      end)
    end
  end

  describe "P2: Site :upsert_catalog_entry fail-closed policy" do
    test "forbids anonymous actor and allows System actor" do
      GoldenPathDB.in_rollback(fn ->
        uniq = System.unique_integer([:positive, :monotonic])
        origin = "sec-catalog-#{uniq}.com"

        assert {:error, %Ash.Error.Forbidden{}} =
                 Forum.upsert_catalog_entry(origin, %{display_name: "Injected"})

        assert {:ok, site} =
                 Forum.upsert_catalog_entry(
                   origin,
                   %{display_name: "Verified Catalog Entry"},
                   actor: %SystemActor{}
                 )

        assert site.origin == origin
        assert site.display_name == "Verified Catalog Entry"
      end)
    end
  end

  describe "P2: TakeSitePicture pre-SSRF guard and x-shots-token header" do
    test "rejects private, loopback, metadata, and non-HTTPS URLs before contacting patchbay-shots" do
      for bad_url <- [
            "http://example.com",
            "https://127.0.0.1/secret",
            "https://[::1]/secret",
            "https://169.254.169.254/latest/meta-data",
            "https://10.0.0.1/internal",
            "https://192.168.1.1/admin",
            "https://localhost/admin",
            "file:///etc/passwd"
          ] do
        assert {:error, reason} = TakeSitePicture.shoot(bad_url)
        assert reason in [:invalid_url, :non_public_address, :dns_error]
      end
    end

    test "attaches x-shots-token header when :shots_token is configured" do
      {:ok, listen} =
        :gen_tcp.listen(0, [
          :binary,
          {:active, false},
          {:ip, {0, 0, 0, 0, 0, 0, 0, 1}},
          :inet6,
          {:reuseaddr, true}
        ])

      {:ok, port} = :inet.port(listen)

      server =
        Task.async(fn ->
          {:ok, sock} = :gen_tcp.accept(listen, 5_000)
          {:ok, req} = :gen_tcp.recv(sock, 0, 5_000)
          body = ~s({"page_status":404})

          resp =
            "HTTP/1.1 422 Unprocessable Entity\r\n" <>
              "content-type: application/json\r\n" <>
              "content-length: #{byte_size(body)}\r\n" <>
              "connection: close\r\n\r\n" <> body

          :ok = :gen_tcp.send(sock, resp)
          :gen_tcp.close(sock)
          :gen_tcp.close(listen)
          req
        end)

      prev_shots = Application.get_env(:regents, :shots_url)
      prev_token = Application.get_env(:regents, :shots_token)
      Application.put_env(:regents, :shots_url, "http://[::1]:#{port}")
      Application.put_env(:regents, :shots_token, "shots-shared-secret-test")

      on_exit(fn ->
        if is_nil(prev_shots),
          do: Application.delete_env(:regents, :shots_url),
          else: Application.put_env(:regents, :shots_url, prev_shots)

        if is_nil(prev_token),
          do: Application.delete_env(:regents, :shots_token),
          else: Application.put_env(:regents, :shots_token, prev_token)
      end)

      assert {:error, {:page_status, 404}} = TakeSitePicture.shoot("https://example.com")
      raw_request = Task.await(server, 5_000)
      assert String.downcase(raw_request) =~ "x-shots-token: shots-shared-secret-test"
    end
  end
end
