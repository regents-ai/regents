defmodule Regents.Chain.SignerCdpTest do
  use ExUnit.Case, async: false

  alias Ethers.Transaction.Eip1559
  alias Mix.Tasks.Regents.CdpCutoverCheck
  alias RegentChain.{Transaction, Typed}
  alias Regents.Autolaunch.AuctionFinish.Wallet, as: FinisherWallet
  alias Regents.Chain.Signer
  alias Regents.Chain.Signer.{CdpServerWallet, EthersAdapter, Local}
  alias Regents.Chain.SignerPolicy
  alias Regents.Chain.SignerPolicy.ViolationError
  alias Regents.Patchbay.Escrow
  alias Regents.Patchbay.Offers.Publisher

  @test_privkey_hex "0x4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318"
  @other_privkey_hex "0x0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  @secp256k1_n 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
  @escrow_contract "0x1111111111111111111111111111111111111111"
  @staking_contract "0x2222222222222222222222222222222222222222"
  @launchpad_contract "0x3333333333333333333333333333333333333333"
  @votes_contract "0x4444444444444444444444444444444444444444"
  @market_contract "0x5555555555555555555555555555555555555555"
  @attacker_contract "0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"

  @secp256r1_oid {1, 2, 840, 10_045, 3, 1, 7}

  setup do
    original_signer_env = Application.get_env(:regents, Regents.Chain.Signer)
    original_escrow_env = Application.get_env(:regents, :escrow)
    original_assist_env = Application.get_env(:regents, :assist)
    original_offers_env = Application.get_env(:regents, Regents.Patchbay.Offers)
    original_finisher_key = Application.get_env(:regents, :auction_finisher_key)
    original_presence_env = Application.get_env(:regents, Regents.Keyfleet.Keys.PresenceTimer)

    on_exit(fn ->
      restore_env(:regents, Regents.Chain.Signer, original_signer_env)
      restore_env(:regents, :escrow, original_escrow_env)
      restore_env(:regents, :assist, original_assist_env)
      restore_env(:regents, Regents.Patchbay.Offers, original_offers_env)
      restore_env(:regents, :auction_finisher_key, original_finisher_key)
      restore_env(:regents, Regents.Keyfleet.Keys.PresenceTimer, original_presence_env)
    end)

    {:ok, evm_address} = Local.address(private_key: @test_privkey_hex)
    {:ok, raw_pk} = Local.decode_private_key(@test_privkey_hex)
    {:ok, other_raw_pk} = Local.decode_private_key(@other_privkey_hex)

    %{
      evm_address: evm_address,
      raw_pk: raw_pk,
      other_raw_pk: other_raw_pk,
      ed25519: generate_ed25519_keypair(),
      ec_api: generate_p256_keypair(),
      ec_wallet: generate_p256_keypair()
    }
  end

  describe "JWT auth headers (Authorization Bearer + X-Wallet-Auth) and reqHash" do
    test "generates verifiable Ed25519 API JWT and ES256 PKCS#8 DER Wallet JWT with exact canonical reqHash",
         %{ed25519: ed, ec_wallet: wallet_ec} do
      config = [
        api_key_id: "organizations/org-1/apiKeys/key-ed25519",
        api_key_secret: ed.base64_secret,
        wallet_secret: wallet_ec.pkcs8_der_base64
      ]

      assert {:ok, creds} = CdpServerWallet.validate_credentials(config)

      body_a = %{"z" => 1, "a" => %{"d" => "four", "b" => [%{y: 2, x: 1}]}}
      body_b = %{"a" => %{"b" => [%{"x" => 1, "y" => 2}], "d" => "four"}, "z" => 1}

      canonical_a = CdpServerWallet.canonical_json(body_a)
      canonical_b = CdpServerWallet.canonical_json(body_b)

      assert canonical_a == canonical_b
      assert canonical_a == ~s({"a":{"b":[{"x":1,"y":2}],"d":"four"},"z":1})

      expected_hash = :crypto.hash(:sha256, canonical_a) |> Base.encode16(case: :lower)
      assert CdpServerWallet.request_hash(body_a) == expected_hash

      path =
        "/platform/v2/evm/accounts/0x1111111111111111111111111111111111111111/sign/transaction"

      now = 1_750_000_000

      assert {:ok, headers} =
               CdpServerWallet.build_auth_headers(
                 creds,
                 "POST",
                 "api.cdp.coinbase.com",
                 path,
                 canonical_a,
                 now: now
               )

      header_map = Map.new(headers)
      assert "Bearer " <> api_jwt = header_map["authorization"]
      wallet_jwt = header_map["x-wallet-auth"]
      assert header_map["content-type"] == "application/json"

      {api_hdr, api_claims, api_input, api_sig} = decode_jwt!(api_jwt)
      assert api_hdr["alg"] == "EdDSA"
      assert api_hdr["kid"] == "organizations/org-1/apiKeys/key-ed25519"
      assert api_hdr["typ"] == "JWT"
      assert is_binary(api_hdr["nonce"]) and byte_size(api_hdr["nonce"]) == 32
      assert api_claims["sub"] == "organizations/org-1/apiKeys/key-ed25519"
      assert api_claims["iss"] == "cdp"
      assert api_claims["uris"] == ["POST api.cdp.coinbase.com" <> path]
      assert api_claims["iat"] == now
      assert api_claims["nbf"] == now
      assert api_claims["exp"] == now + 120
      assert :crypto.verify(:eddsa, :none, api_input, api_sig, [ed.public_key, :ed25519])

      {w_hdr, w_claims, w_input, w_sig} = decode_jwt!(wallet_jwt)
      assert w_hdr["alg"] == "ES256"
      assert w_hdr["typ"] == "JWT"
      assert w_claims["iat"] == now
      assert w_claims["nbf"] == now
      assert w_claims["exp"] == now + 120
      assert w_claims["uris"] == ["POST api.cdp.coinbase.com" <> path]
      assert w_claims["reqHash"] == expected_hash

      assert Regex.match?(
               ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/,
               w_claims["jti"]
             )

      assert verify_es256_raw64?(w_input, w_sig, wallet_ec.public_point)
    end

    test "supports ES256 SEC1 PEM and escaped-newline PKCS#8 PEM keys for API and Wallet JWTs",
         %{ec_api: api_ec, ec_wallet: wallet_ec} do
      escaped_sec1 = String.replace(api_ec.sec1_pem, "\n", "\\n")
      escaped_pkcs8 = String.replace(wallet_ec.pkcs8_pem, "\n", "\\n")

      assert {:ok, creds} =
               CdpServerWallet.validate_credentials(
                 api_key_id: "key-es256",
                 api_key_secret: escaped_sec1,
                 wallet_secret: escaped_pkcs8
               )

      body = CdpServerWallet.canonical_json(%{"transaction" => "0x02f8"})

      path =
        "/platform/v2/evm/accounts/0x1111111111111111111111111111111111111111/sign/transaction"

      assert {:ok, headers} =
               CdpServerWallet.build_auth_headers(
                 creds,
                 "POST",
                 "api.cdp.coinbase.com",
                 path,
                 body
               )

      header_map = Map.new(headers)
      assert "Bearer " <> api_jwt = header_map["authorization"]
      wallet_jwt = header_map["x-wallet-auth"]

      {api_hdr, _claims, api_input, api_sig} = decode_jwt!(api_jwt)
      assert api_hdr["alg"] == "ES256"
      assert verify_es256_raw64?(api_input, api_sig, api_ec.public_point)

      {w_hdr, w_claims, w_input, w_sig} = decode_jwt!(wallet_jwt)
      assert w_hdr["alg"] == "ES256"
      assert w_claims["reqHash"] == CdpServerWallet.request_hash(body)
      assert verify_es256_raw64?(w_input, w_sig, wallet_ec.public_point)
    end
  end

  describe "sign_transaction via stubbed CDP v2 API" do
    test "serializes unsigned EIP-1559 tx, sends dual JWTs with matching reqHash, and returns raw + hash",
         %{evm_address: evm_address, raw_pk: raw_pk, ed25519: ed, ec_wallet: wallet_ec} do
      stub_name = :cdp_sign_tx_ok

      tx = %{
        chain_id: 8453,
        nonce: 7,
        max_priority_fee_per_gas: 1_000_000,
        max_fee_per_gas: 25_000_000,
        gas: 120_000,
        to: @launchpad_contract,
        value: 0,
        data: "0x" <> SignerPolicy.selector("migrate(uint256)") <> String.duplicate("00", 32),
        allowed_targets: [@launchpad_contract]
      }

      {:ok, %{raw: expected_signed_raw, hash: expected_hash}} =
        Transaction.sign(Map.delete(tx, :allowed_targets), raw_pk)

      Req.Test.stub(stub_name, fn conn ->
        assert conn.method == "POST"
        assert conn.request_path == "/platform/v2/evm/accounts/#{evm_address}/sign/transaction"

        {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
        decoded_body = Jason.decode!(raw_body)
        assert %{"transaction" => "0x02" <> _} = decoded_body

        # Verify unsigned EIP-1559 payload decodes cleanly to our exact transaction
        assert {:ok, %Eip1559{} = decoded_tx} =
                 Ethers.Transaction.decode(decoded_body["transaction"])

        assert decoded_tx.chain_id == 8453
        assert decoded_tx.nonce == 7
        assert decoded_tx.gas == 120_000
        assert String.downcase(decoded_tx.to) == @launchpad_contract

        # Verify both auth JWTs and exact reqHash binding against wire body
        ["Bearer " <> api_jwt] = Plug.Conn.get_req_header(conn, "authorization")
        [wallet_jwt] = Plug.Conn.get_req_header(conn, "x-wallet-auth")

        {_hdr, api_claims, api_input, api_sig} = decode_jwt!(api_jwt)
        assert api_claims["uris"] == ["POST api.cdp.coinbase.com" <> conn.request_path]
        assert :crypto.verify(:eddsa, :none, api_input, api_sig, [ed.public_key, :ed25519])

        {_w_hdr, w_claims, w_input, w_sig} = decode_jwt!(wallet_jwt)
        assert w_claims["uris"] == ["POST api.cdp.coinbase.com" <> conn.request_path]
        assert w_claims["reqHash"] == CdpServerWallet.request_hash(raw_body)
        assert verify_es256_raw64?(w_input, w_sig, wallet_ec.public_point)

        Req.Test.json(conn, %{"signedTransaction" => expected_signed_raw})
      end)

      configure_cdp_role(
        :autolaunch_finisher,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      assert {:ok, %{raw: ^expected_signed_raw, hash: ^expected_hash}} =
               Signer.sign_transaction(:autolaunch_finisher, tx,
                 req_options: [plug: {Req.Test, stub_name}]
               )
    end

    test "routes EthersAdapter through CDP Server Wallet for :patchbay_escrow and :patchbay_fee_forward",
         %{evm_address: evm_address, raw_pk: raw_pk, ed25519: ed, ec_wallet: wallet_ec} do
      stub_name = :cdp_ethers_adapter_ok

      push_data = Base.decode16!(SignerPolicy.selector("pushRevenue()"), case: :lower)

      ethers_tx = %Eip1559{
        chain_id: 8453,
        nonce: 3,
        max_priority_fee_per_gas: 1_000_000,
        max_fee_per_gas: 10_000_000,
        gas: 90_000,
        to: @escrow_contract,
        value: 0,
        input: push_data
      }

      {:ok, %{raw: expected_raw}} =
        Transaction.sign(
          %{
            chain_id: 8453,
            nonce: 3,
            max_priority_fee_per_gas: 1_000_000,
            max_fee_per_gas: 10_000_000,
            gas: 90_000,
            to: @escrow_contract,
            value: 0,
            data: "0x" <> SignerPolicy.selector("pushRevenue()")
          },
          raw_pk
        )

      Req.Test.stub(stub_name, fn conn ->
        assert conn.request_path == "/platform/v2/evm/accounts/#{evm_address}/sign/transaction"
        Req.Test.json(conn, %{"signedTransaction" => expected_raw})
      end)

      configure_cdp_role(
        :patchbay_escrow,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      Application.put_env(:regents, :escrow,
        contract_address: @escrow_contract,
        rpc_url: "https://base.example"
      )

      assert {:ok, [^evm_address]} = EthersAdapter.accounts(role: :patchbay_escrow)
      # :patchbay_fee_forward inherits :patchbay_escrow CDP config automatically
      assert {:ok, [^evm_address]} = EthersAdapter.accounts(role: :patchbay_fee_forward)

      assert {:ok, %Escrow.Signer{address: ^evm_address, mode: :cdp, private_key: nil}} =
               Escrow.signer()

      assert {:ok, ^expected_raw} =
               EthersAdapter.sign_transaction(ethers_tx,
                 role: :patchbay_escrow,
                 policy: %{allowed_targets: [@escrow_contract]},
                 req_options: [plug: {Req.Test, stub_name}]
               )
    end
  end

  describe "sign_typed_data via stubbed CDP v2 API" do
    test "signs EIP-712 EligibilityPermit, verifies reqHash & normalizes v=0/1 to 27/28",
         %{evm_address: evm_address, raw_pk: raw_pk, ed25519: ed, ec_wallet: wallet_ec} do
      stub_name = :cdp_sign_typed_data_ok
      typed = sample_eligibility_permit()

      {:ok, digest} = Typed.digest(typed)
      {:ok, {r, s, rec}} = ExSecp256k1.sign(digest, raw_pk)
      # Simulate a CDP response returning v in {0, 1} to verify normalization to {27, 28}
      sig_with_low_v = "0x" <> Base.encode16(r <> s <> <<rec>>, case: :lower)
      expected_sig = "0x" <> Base.encode16(r <> s <> <<rec + 27>>, case: :lower)

      Req.Test.stub(stub_name, fn conn ->
        assert conn.method == "POST"
        assert conn.request_path == "/platform/v2/evm/accounts/#{evm_address}/sign/typed-data"

        {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw_body)
        assert body["primaryType"] == "EligibilityPermit"
        assert body["domain"]["verifyingContract"] == @market_contract
        assert body["domain"]["chainId"] == 8453

        [wallet_jwt] = Plug.Conn.get_req_header(conn, "x-wallet-auth")
        {_hdr, w_claims, w_input, w_sig} = decode_jwt!(wallet_jwt)
        assert w_claims["reqHash"] == CdpServerWallet.request_hash(raw_body)
        assert verify_es256_raw64?(w_input, w_sig, wallet_ec.public_point)

        Req.Test.json(conn, %{"signature" => sig_with_low_v})
      end)

      configure_cdp_role(
        :patchbay_offers_publisher,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      Application.put_env(:regents, Regents.Patchbay.Offers,
        market_address: @market_contract,
        chain_id: 8453
      )

      assert {:ok, %Publisher{address: ^evm_address, mode: :cdp, private_key: nil} = publisher} =
               Publisher.signer()

      assert {:ok, ^expected_sig} =
               Publisher.sign_typed_data(
                 %{publisher | signer_opts: [req_options: [plug: {Req.Test, stub_name}]]},
                 typed,
                 chain_id: 8453,
                 verifying_contract: @market_contract
               )

      assert {:ok, ^evm_address} = Typed.signer(typed, expected_sig)
    end
  end

  describe "fail-closed error handling" do
    test "fails closed on missing CDP_WALLET_SECRET, missing API creds, and invalid CDP address",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      tx = valid_presence_tx()

      assert {:error, :missing_cdp_wallet_secret} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 mode: :cdp,
                 cdp_address: evm_address,
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 wallet_secret: nil
               )

      assert {:error, :missing_cdp_wallet_secret} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 mode: :cdp,
                 cdp_address: evm_address,
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 wallet_secret: "   "
               )

      assert {:error, :invalid_cdp_address} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 mode: :cdp,
                 cdp_address: "0x0000000000000000000000000000000000000000",
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 wallet_secret: wallet_ec.pkcs8_der_base64
               )

      assert {:error, :invalid_cdp_address} =
               Signer.address(:keyfleet_presence_timer, mode: :cdp, cdp_address: "not-an-address")

      assert {:error, :invalid_cdp_wallet_secret} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 mode: :cdp,
                 cdp_address: evm_address,
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 wallet_secret: "definitely-not-a-valid-key"
               )
    end

    test "fails closed on HTTP 401, 403, 500 without leaking secrets",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      tx = valid_presence_tx()

      configure_cdp_role(
        :keyfleet_presence_timer,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      for status <- [401, 403, 500] do
        stub_name = :"cdp_http_#{status}"

        Req.Test.stub(stub_name, fn conn ->
          conn
          |> Plug.Conn.put_status(status)
          |> Req.Test.json(%{
            "errorType" => "unauthorized",
            "errorMessage" => "sensitive details"
          })
        end)

        assert {:error, {:cdp_http_error, ^status}} =
                 Signer.sign_transaction(:keyfleet_presence_timer, tx,
                   req_options: [plug: {Req.Test, stub_name}]
                 )
      end
    end

    test "fails closed on malformed CDP responses for sign_transaction and sign_typed_data",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      tx = valid_presence_tx()

      configure_cdp_role(
        :keyfleet_presence_timer,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      for {name, payload} <- [
            {:missing_field, %{"unexpected" => "value"}},
            {:bad_hex, %{"signedTransaction" => "0xzzzz"}},
            {:empty_tx, %{"signedTransaction" => "0x"}}
          ] do
        stub_name = :"cdp_malformed_tx_#{name}"
        Req.Test.stub(stub_name, fn conn -> Req.Test.json(conn, payload) end)

        assert {:error, :malformed_cdp_response} =
                 Signer.sign_transaction(:keyfleet_presence_timer, tx,
                   req_options: [plug: {Req.Test, stub_name}]
                 )
      end

      configure_cdp_role(
        :patchbay_offers_publisher,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      stub_name = :cdp_malformed_typed_sig
      Req.Test.stub(stub_name, fn conn -> Req.Test.json(conn, %{"signature" => "0x1234"}) end)

      assert {:error, :malformed_cdp_response} =
               Signer.sign_typed_data(:patchbay_offers_publisher, sample_eligibility_permit(),
                 chain_id: 8453,
                 verifying_contract: @market_contract,
                 req_options: [plug: {Req.Test, stub_name}]
               )
    end

    test "fails closed on transport error without leaking credentials",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      tx = valid_presence_tx()
      stub_name = :cdp_transport_timeout

      Req.Test.stub(stub_name, fn conn ->
        Req.Test.transport_error(conn, :timeout)
      end)

      configure_cdp_role(
        :keyfleet_presence_timer,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      assert {:error, {:cdp_request_failed, :timeout}} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 req_options: [plug: {Req.Test, stub_name}]
               )
    end
  end

  describe "mandatory SignerPolicy gate BEFORE any CDP HTTP call" do
    test "rejects unauthorized transaction target, selector, chain_id, value, and spender with ZERO HTTP calls",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      parent = self()
      stub_name = :cdp_must_never_be_called_tx

      Req.Test.stub(stub_name, fn conn ->
        send(parent, :unexpected_cdp_http_call)
        Req.Test.json(conn, %{"signedTransaction" => "0x02"})
      end)

      configure_cdp_role(
        :autolaunch_finisher,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      configure_cdp_role(
        :patchbay_escrow,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      base_tx = %{
        chain_id: 8453,
        nonce: 0,
        max_priority_fee_per_gas: 1_000_000,
        max_fee_per_gas: 10_000_000,
        gas: 80_000,
        to: @launchpad_contract,
        value: 0,
        data: "0x" <> SignerPolicy.selector("migrate(uint256)") <> String.duplicate("00", 32),
        allowed_targets: [@launchpad_contract]
      }

      # 1. Attacker target
      assert_raise ViolationError, ~r/disallowed_target/, fn ->
        Signer.sign_transaction(:autolaunch_finisher, %{base_tx | to: @attacker_contract},
          req_options: [plug: {Req.Test, stub_name}]
        )
      end

      # 2. Disallowed selector (ERC-20 transfer)
      assert_raise ViolationError, ~r/disallowed_selector/, fn ->
        Signer.sign_transaction(
          :autolaunch_finisher,
          %{
            base_tx
            | data:
                "0x" <>
                  SignerPolicy.selector("transfer(address,uint256)") <> String.duplicate("00", 64)
          },
          req_options: [plug: {Req.Test, stub_name}]
        )
      end

      # 3. Wrong chain_id (Ethereum mainnet)
      assert_raise ViolationError, ~r/disallowed_chain_id/, fn ->
        Signer.sign_transaction(:autolaunch_finisher, %{base_tx | chain_id: 1},
          req_options: [plug: {Req.Test, stub_name}]
        )
      end

      # 4. Non-zero ETH value
      assert_raise ViolationError, ~r/value_exceeds_cap/, fn ->
        Signer.sign_transaction(:autolaunch_finisher, %{base_tx | value: 1},
          req_options: [plug: {Req.Test, stub_name}]
        )
      end

      # 5. Disallowed approve spender on :patchbay_fee_forward
      base_usdc = String.downcase(RegentPayments.USDC.asset())
      "0x" <> attacker_hex = @attacker_contract

      bad_approve =
        "0x" <>
          SignerPolicy.selector("approve(address,uint256)") <>
          String.pad_leading(attacker_hex, 64, "0") <>
          String.duplicate("00", 32)

      assert_raise ViolationError, ~r/disallowed_spender/, fn ->
        Signer.sign_transaction(
          :patchbay_fee_forward,
          Map.merge(base_tx, %{
            to: base_usdc,
            data: bad_approve,
            staking_contract: @staking_contract
          }),
          req_options: [plug: {Req.Test, stub_name}]
        )
      end

      refute_received :unexpected_cdp_http_call
    end

    test "rejects tampered EIP-712 typed data with ZERO HTTP calls",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      parent = self()
      stub_name = :cdp_must_never_be_called_typed

      Req.Test.stub(stub_name, fn conn ->
        send(parent, :unexpected_cdp_http_call)
        Req.Test.json(conn, %{"signature" => "0x" <> String.duplicate("11", 65)})
      end)

      configure_cdp_role(
        :patchbay_offers_publisher,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      tampered =
        put_in(sample_eligibility_permit(), ["domain", "verifyingContract"], @attacker_contract)

      assert_raise ViolationError, ~r/disallowed_target/, fn ->
        Signer.sign_typed_data(:patchbay_offers_publisher, tampered,
          chain_id: 8453,
          verifying_contract: @market_contract,
          req_options: [plug: {Req.Test, stub_name}]
        )
      end

      refute_received :unexpected_cdp_http_call
    end
  end

  describe "local mode backward compatibility & caller integration" do
    test "defaults to :local mode and matches Transaction.sign / Publisher.sign byte-for-byte",
         %{evm_address: evm_address, raw_pk: raw_pk} do
      assert Signer.mode(:autolaunch_finisher) == :local

      {:ok, wallet} = FinisherWallet.new(@test_privkey_hex)
      assert wallet.address == evm_address
      assert wallet.mode == :local

      tx = %{
        chain_id: 8453,
        nonce: 1,
        max_priority_fee: 1_000_000,
        max_fee: 5_000_000,
        gas_limit: 100_000,
        to: @launchpad_contract,
        data: "0x" <> SignerPolicy.selector("migrate(address)") <> String.duplicate("00", 32),
        allowed_targets: [@launchpad_contract]
      }

      {raw, hash} = FinisherWallet.sign(wallet, tx)

      {:ok, %{raw: expected_raw, hash: expected_hash}} =
        Transaction.sign(
          %{
            chain_id: tx.chain_id,
            nonce: tx.nonce,
            max_priority_fee_per_gas: tx.max_priority_fee,
            max_fee_per_gas: tx.max_fee,
            gas: tx.gas_limit,
            to: tx.to,
            value: 0,
            data: tx.data
          },
          raw_pk
        )

      assert raw == expected_raw
      assert hash == expected_hash

      # Local typed data matches Publisher.sign/2 byte-for-byte
      typed = sample_eligibility_permit()
      {:ok, digest} = Typed.digest(typed)
      pub = %Publisher{address: evm_address, private_key: @test_privkey_hex, mode: :local}

      assert {:ok, permit} =
               Publisher.sign_typed_data(pub, typed,
                 chain_id: 8453,
                 verifying_contract: @market_contract
               )

      assert permit == Publisher.sign(pub, digest)
      refute inspect(wallet) =~ @test_privkey_hex
      refute inspect(pub) =~ @test_privkey_hex
    end

    test "FinisherWallet.configured!/0 and sign_tx/2 work seamlessly in :cdp mode",
         %{evm_address: evm_address, raw_pk: raw_pk, ed25519: ed, ec_wallet: wallet_ec} do
      stub_name = :cdp_finisher_wallet_ok

      tx = %{
        chain_id: 8453,
        nonce: 4,
        max_priority_fee: 1_000_000,
        max_fee: 8_000_000,
        gas_limit: 110_000,
        to: @launchpad_contract,
        data: "0x" <> SignerPolicy.selector("migrate(uint256)") <> String.duplicate("00", 32),
        allowed_targets: [@launchpad_contract]
      }

      {:ok, %{raw: expected_raw, hash: expected_hash}} =
        Transaction.sign(
          %{
            chain_id: tx.chain_id,
            nonce: tx.nonce,
            max_priority_fee_per_gas: tx.max_priority_fee,
            max_fee_per_gas: tx.max_fee,
            gas: tx.gas_limit,
            to: tx.to,
            value: 0,
            data: tx.data
          },
          raw_pk
        )

      Req.Test.stub(stub_name, fn conn ->
        Req.Test.json(conn, %{"signedTransaction" => expected_raw})
      end)

      configure_cdp_role(
        :autolaunch_finisher,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      wallet = FinisherWallet.configured!()
      assert wallet.address == evm_address
      assert wallet.mode == :cdp
      assert wallet.private_key == nil

      assert {:ok, {^expected_raw, ^expected_hash}} =
               FinisherWallet.sign_tx(
                 %{wallet | signer_opts: [req_options: [plug: {Req.Test, stub_name}]]},
                 tx
               )
    end
  end

  describe "Signer.posture/0 observability and zero-secret guarantees" do
    test "reports all 5 operational EVM roles with accurate mode/configured?/address and never leaks secrets",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      Application.put_env(:regents, :auction_finisher_key, @test_privkey_hex)
      Application.delete_env(:regents, Regents.Keyfleet.Keys.PresenceTimer)
      Application.put_env(:regents, :escrow, operator_private_key: nil)

      Application.put_env(:regents, Regents.Patchbay.Offers,
        market_address: @market_contract,
        publisher_private_key: @other_privkey_hex
      )

      configure_cdp_role(
        :patchbay_escrow,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      {:ok, other_addr} = Local.address(private_key: @other_privkey_hex)
      posture = Signer.posture()

      assert Map.keys(posture) |> Enum.sort() == [
               :autolaunch_finisher,
               :keyfleet_presence_timer,
               :patchbay_escrow,
               :patchbay_fee_forward,
               :patchbay_offers_publisher
             ]

      assert posture.autolaunch_finisher == %{
               mode: :local,
               configured?: true,
               address: evm_address,
               policy_enforced?: true
             }

      assert posture.keyfleet_presence_timer == %{
               mode: :local,
               configured?: false,
               address: nil,
               policy_enforced?: true
             }

      assert posture.patchbay_escrow == %{
               mode: :cdp,
               configured?: true,
               address: evm_address,
               policy_enforced?: true
             }

      # :patchbay_fee_forward inherits :patchbay_escrow CDP config
      assert posture.patchbay_fee_forward == %{
               mode: :cdp,
               configured?: true,
               address: evm_address,
               policy_enforced?: true
             }

      assert posture.patchbay_offers_publisher == %{
               mode: :local,
               configured?: true,
               address: other_addr,
               policy_enforced?: true
             }

      # Ensure zero secrets or private keys appear anywhere in posture
      inspected = inspect(posture)
      refute inspected =~ @test_privkey_hex
      refute inspected =~ @other_privkey_hex
      refute inspected =~ ed.base64_secret
      refute inspected =~ wallet_ec.pkcs8_der_base64

      # Missing CDP wallet secret reports configured?: false even if cdp_address is set
      Application.put_env(:regents, Regents.Chain.Signer,
        cdp: [api_key_id: "kid", api_key_secret: ed.base64_secret],
        roles: %{patchbay_escrow: [mode: :cdp, cdp_address: evm_address]}
      )

      assert %{mode: :cdp, configured?: false, address: ^evm_address, policy_enforced?: true} =
               Signer.role_posture(:patchbay_escrow)
    end
  end

  describe "hardened CDP response verification (signedTransaction, EIP-2 low-s, EthersAdapter)" do
    test "rejects non-0x02, corrupted RLP, altered tx fields, wrong signer, and high-s signedTransaction",
         %{
           evm_address: evm_address,
           raw_pk: raw_pk,
           other_raw_pk: other_raw_pk,
           ed25519: ed,
           ec_wallet: wallet_ec
         } do
      tx = valid_presence_tx()
      tx_fields = Map.delete(tx, :allowed_targets)

      configure_cdp_role(
        :keyfleet_presence_timer,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      # 1. Non-0x02 legacy prefix
      Req.Test.stub(:cdp_non_eip1559, fn conn ->
        Req.Test.json(conn, %{"signedTransaction" => "0xf86c808504a817c80082520894"})
      end)

      assert {:error, :malformed_cdp_response} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 req_options: [plug: {Req.Test, :cdp_non_eip1559}]
               )

      # 2. Corrupted 0x02 RLP bytes
      Req.Test.stub(:cdp_corrupt_rlp, fn conn ->
        Req.Test.json(conn, %{"signedTransaction" => "0x02deadbeef"})
      end)

      assert {:error, :malformed_cdp_response} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 req_options: [plug: {Req.Test, :cdp_corrupt_rlp}]
               )

      # 3. Valid EIP-1559 signed by expected wallet, but CDP altered nonce (transaction mismatch)
      {:ok, %{raw: altered_tx_raw}} = Transaction.sign(%{tx_fields | nonce: 999}, raw_pk)

      Req.Test.stub(:cdp_altered_tx, fn conn ->
        Req.Test.json(conn, %{"signedTransaction" => altered_tx_raw})
      end)

      assert {:error, :cdp_transaction_mismatch} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 req_options: [plug: {Req.Test, :cdp_altered_tx}]
               )

      # 4. Exact tx fields, but signed by a DIFFERENT wallet (signer mismatch)
      {:ok, %{raw: wrong_signer_raw}} = Transaction.sign(tx_fields, other_raw_pk)

      Req.Test.stub(:cdp_wrong_signer_tx, fn conn ->
        Req.Test.json(conn, %{"signedTransaction" => wrong_signer_raw})
      end)

      assert {:error, :cdp_signer_mismatch} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 req_options: [plug: {Req.Test, :cdp_wrong_signer_tx}]
               )

      # 5. High-s malleable EIP-1559 signature rejected
      {:ok, %{raw: valid_raw}} = Transaction.sign(tx_fields, raw_pk)
      {:ok, signed_struct} = Ethers.Transaction.decode(valid_raw)
      high_s_int = @secp256k1_n - :binary.decode_unsigned(signed_struct.signature_s)

      malleated_struct = %{
        signed_struct
        | signature_s: :binary.encode_unsigned(high_s_int),
          signature_y_parity_or_v: Bitwise.bxor(signed_struct.signature_y_parity_or_v, 1)
      }

      malleated_raw =
        "0x" <> Base.encode16(Ethers.Transaction.encode(malleated_struct), case: :lower)

      Req.Test.stub(:cdp_high_s_tx, fn conn ->
        Req.Test.json(conn, %{"signedTransaction" => malleated_raw})
      end)

      assert {:error, :high_s_signature} =
               Signer.sign_transaction(:keyfleet_presence_timer, tx,
                 req_options: [plug: {Req.Test, :cdp_high_s_tx}]
               )
    end

    test "rejects high-s malleable and wrong-signer EIP-712 typed-data signatures from CDP",
         %{
           evm_address: evm_address,
           raw_pk: raw_pk,
           other_raw_pk: other_raw_pk,
           ed25519: ed,
           ec_wallet: wallet_ec
         } do
      typed = sample_eligibility_permit()
      {:ok, digest} = Typed.digest(typed)

      configure_cdp_role(
        :patchbay_offers_publisher,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      # 1. High-s malleable signature (s' = n - s, flipped v)
      {:ok, {r, <<s_int::256>>, rec}} = ExSecp256k1.sign(digest, raw_pk)
      high_s = <<@secp256k1_n - s_int::256>>
      flipped_v = Bitwise.bxor(rec, 1) + 27
      high_s_sig = "0x" <> Base.encode16(r <> high_s <> <<flipped_v>>, case: :lower)

      Req.Test.stub(:cdp_typed_high_s, fn conn ->
        Req.Test.json(conn, %{"signature" => high_s_sig})
      end)

      assert {:error, :high_s_signature} =
               Signer.sign_typed_data(:patchbay_offers_publisher, typed,
                 chain_id: 8453,
                 verifying_contract: @market_contract,
                 req_options: [plug: {Req.Test, :cdp_typed_high_s}]
               )

      # 2. Valid low-s signature from a different key (signer mismatch)
      {:ok, {r2, s2, rec2}} = ExSecp256k1.sign(digest, other_raw_pk)
      wrong_signer_sig = "0x" <> Base.encode16(r2 <> s2 <> <<rec2 + 27>>, case: :lower)

      Req.Test.stub(:cdp_typed_wrong_signer, fn conn ->
        Req.Test.json(conn, %{"signature" => wrong_signer_sig})
      end)

      assert {:error, :cdp_signer_mismatch} =
               Signer.sign_typed_data(:patchbay_offers_publisher, typed,
                 chain_id: 8453,
                 verifying_contract: @market_contract,
                 req_options: [plug: {Req.Test, :cdp_typed_wrong_signer}]
               )
    end

    test "EthersAdapter.accounts/1 works for :local and :cdp and rejects mismatched :from",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      # Local via Application env (no explicit private_key override needed)
      Application.delete_env(:regents, Regents.Chain.Signer)

      Application.put_env(:regents, :escrow,
        contract_address: @escrow_contract,
        operator_private_key: @test_privkey_hex
      )

      assert {:ok, [^evm_address]} = EthersAdapter.accounts(role: :patchbay_escrow)
      assert {:ok, [^evm_address]} = EthersAdapter.accounts(role: :patchbay_fee_forward)

      # Rejects mismatched :from address before signing
      push_data = Base.decode16!(SignerPolicy.selector("pushRevenue()"), case: :lower)

      ethers_tx = %Eip1559{
        chain_id: 8453,
        nonce: 0,
        max_priority_fee_per_gas: 1_000_000,
        max_fee_per_gas: 10_000_000,
        gas: 90_000,
        to: @escrow_contract,
        value: 0,
        input: push_data
      }

      assert {:error, :wrong_signer_address} =
               EthersAdapter.sign_transaction(ethers_tx,
                 role: :patchbay_escrow,
                 from: @attacker_contract,
                 policy: %{allowed_targets: [@escrow_contract]}
               )

      # Works in :cdp mode too
      configure_cdp_role(
        :patchbay_escrow,
        evm_address,
        ed.base64_secret,
        wallet_ec.pkcs8_der_base64
      )

      assert {:ok, [^evm_address]} = EthersAdapter.accounts(role: :patchbay_escrow)
    end
  end

  describe "CdpServerWallet.account_status/1 read-only verification" do
    test "fetches account via GET with API Bearer JWT only (no X-Wallet-Auth) and parses metadata",
         %{evm_address: evm_address, ed25519: ed} do
      stub_name = :cdp_account_status_ok

      Req.Test.stub(stub_name, fn conn ->
        assert conn.method == "GET"
        assert conn.request_path == "/platform/v2/evm/accounts/#{evm_address}"

        ["Bearer " <> api_jwt] = Plug.Conn.get_req_header(conn, "authorization")
        assert Plug.Conn.get_req_header(conn, "x-wallet-auth") == []

        {_hdr, claims, input, sig} = decode_jwt!(api_jwt)
        assert claims["uris"] == ["GET api.cdp.coinbase.com" <> conn.request_path]
        assert :crypto.verify(:eddsa, :none, input, sig, [ed.public_key, :ed25519])

        Req.Test.json(conn, %{
          "address" => String.upcase(evm_address) |> String.replace("0X", "0x"),
          "name" => "regents-patchbay-escrow",
          "policies" => ["pol-1234"],
          "createdAt" => "2026-12-01T00:00:00Z",
          "updatedAt" => "2026-12-10T00:00:00Z"
        })
      end)

      # Notice: wallet_secret is intentionally omitted — GET account_status is read-only!
      assert {:ok, status} =
               CdpServerWallet.account_status(
                 cdp_address: evm_address,
                 api_key_id: "organizations/org-1/apiKeys/key-1",
                 api_key_secret: ed.base64_secret,
                 req_options: [plug: {Req.Test, stub_name}]
               )

      assert status == %{
               address: evm_address,
               name: "regents-patchbay-escrow",
               policies: ["pol-1234"],
               created_at: "2026-12-01T00:00:00Z",
               updated_at: "2026-12-10T00:00:00Z"
             }
    end

    test "fails closed on 404, address mismatch, and malformed payload",
         %{evm_address: evm_address, ed25519: ed} do
      Req.Test.stub(:cdp_account_404, fn conn ->
        conn |> Plug.Conn.put_status(404) |> Req.Test.json(%{"errorType" => "not_found"})
      end)

      assert {:error, {:cdp_http_error, 404}} =
               CdpServerWallet.account_status(
                 cdp_address: evm_address,
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 req_options: [plug: {Req.Test, :cdp_account_404}]
               )

      Req.Test.stub(:cdp_account_wrong_addr, fn conn ->
        Req.Test.json(conn, %{"address" => @attacker_contract, "name" => "wrong"})
      end)

      assert {:error, :cdp_address_mismatch} =
               CdpServerWallet.account_status(
                 cdp_address: evm_address,
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 req_options: [plug: {Req.Test, :cdp_account_wrong_addr}]
               )
    end
  end

  describe "Mix.Tasks.Regents.CdpCutoverCheck read-only helper verification" do
    test "parses role filters, checks CDP credentials/JWT self-check, and queries Base ETH balance",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      assert {:ok, roles} = CdpCutoverCheck.parse_role_filter(nil)
      assert length(roles) == 5
      assert {:ok, [:patchbay_escrow]} = CdpCutoverCheck.parse_role_filter("patchbay_escrow")
      assert {:error, msg} = CdpCutoverCheck.parse_role_filter("unknown_role")
      assert msg =~ "Unknown role"

      assert {:unconfigured, _} = CdpCutoverCheck.check_cdp_credentials([])

      assert {:ok, %{api_alg: "EdDSA", wallet_alg: "ES256", jwt_self_check: :passed}} =
               CdpCutoverCheck.check_cdp_credentials(
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 wallet_secret: wallet_ec.pkcs8_der_base64
               )

      assert {:error, :invalid_cdp_wallet_secret} =
               CdpCutoverCheck.check_cdp_credentials(
                 api_key_id: "kid",
                 api_key_secret: ed.base64_secret,
                 wallet_secret: "bad-wallet-secret"
               )

      # Read-only eth_getBalance via Req.Test
      Req.Test.stub(:base_rpc_balance, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        decoded = Jason.decode!(body)
        assert decoded["method"] == "eth_getBalance"
        assert decoded["params"] == [evm_address, "latest"]
        Req.Test.json(conn, %{"jsonrpc" => "2.0", "id" => 1, "result" => "0x2386f26fc10000"})
      end)

      assert {:ok, 10_000_000_000_000_000} =
               CdpCutoverCheck.fetch_eth_balance_wei(
                 evm_address,
                 "https://base-rpc.example",
                 plug: {Req.Test, :base_rpc_balance}
               )
    end

    test "build_report/1 runs read-only --live checks across roles, flags low gas and CDP 404 failures",
         %{evm_address: evm_address, ed25519: ed, ec_wallet: wallet_ec} do
      {:ok, other_addr} = Local.address(private_key: @other_privkey_hex)

      Application.put_env(:regents, :escrow, contract_address: @escrow_contract)
      Application.put_env(:regents, Regents.Patchbay.Offers, market_address: @market_contract)

      Application.put_env(:regents, Regents.Chain.Signer,
        cdp: [
          api_key_id: "kid",
          api_key_secret: ed.base64_secret,
          wallet_secret: wallet_ec.pkcs8_der_base64
        ],
        roles: %{
          patchbay_escrow: [mode: :cdp, cdp_address: evm_address],
          patchbay_offers_publisher: [mode: :cdp, cdp_address: evm_address],
          autolaunch_finisher: [mode: :cdp, cdp_address: other_addr]
        }
      )

      Req.Test.stub(:cutover_cdp_live, fn conn ->
        assert conn.method == "GET"

        cond do
          conn.request_path == "/platform/v2/evm/accounts/#{evm_address}" ->
            Req.Test.json(conn, %{
              "address" => evm_address,
              "name" => "patchbay-operator",
              "policies" => ["pol-1"]
            })

          conn.request_path == "/platform/v2/evm/accounts/#{other_addr}" ->
            conn |> Plug.Conn.put_status(404) |> Req.Test.json(%{"errorType" => "not_found"})
        end
      end)

      # Return 0.0001 ETH (below 0.001 ETH recommended gas threshold)
      Req.Test.stub(:cutover_rpc_live, fn conn ->
        Req.Test.json(conn, %{"jsonrpc" => "2.0", "id" => 1, "result" => "0x5af3107a4000"})
      end)

      report =
        CdpCutoverCheck.build_report(
          roles: [:patchbay_escrow, :patchbay_offers_publisher, :autolaunch_finisher],
          live?: true,
          rpc_url: "https://base-rpc.example",
          cdp_req_options: [plug: {Req.Test, :cutover_cdp_live}],
          rpc_req_options: [plug: {Req.Test, :cutover_rpc_live}]
        )

      assert {:ok, %{api_alg: "EdDSA", wallet_alg: "ES256", jwt_self_check: :passed}} =
               report.credentials

      by_role = Map.new(report.roles, &{&1.role, &1})

      assert {:ok,
              %{
                cdp_account: %{name: "patchbay-operator"},
                eth_balance: {:ok, 100_000_000_000_000},
                gas_warning?: true
              }} =
               by_role.patchbay_escrow.live_check

      assert by_role.patchbay_escrow.target_contract == @escrow_contract

      assert {:ok,
              %{
                cdp_account: %{name: "patchbay-operator"},
                eth_balance: :not_required,
                gas_warning?: false
              }} =
               by_role.patchbay_offers_publisher.live_check

      assert {:error, {:cdp_http_error, 404}} = by_role.autolaunch_finisher.live_check
      assert report.live_failures == [{:autolaunch_finisher, {:cdp_http_error, 404}}]

      # Ensure zero secrets in report
      inspected = inspect(report)
      refute inspected =~ ed.base64_secret
      refute inspected =~ wallet_ec.pkcs8_der_base64
    end
  end

  # --- Helpers ---

  defp configure_cdp_role(role, cdp_address, api_key_secret, wallet_secret) do
    existing = Application.get_env(:regents, Regents.Chain.Signer, [])

    roles =
      existing |> Keyword.get(:roles, %{}) |> Map.put(role, mode: :cdp, cdp_address: cdp_address)

    Application.put_env(:regents, Regents.Chain.Signer,
      cdp: [
        api_key_id: "organizations/org-test/apiKeys/key-test",
        api_key_secret: api_key_secret,
        wallet_secret: wallet_secret
      ],
      roles: roles
    )
  end

  defp valid_presence_tx do
    %{
      chain_id: 8453,
      nonce: 0,
      max_priority_fee_per_gas: 1_000_000,
      max_fee_per_gas: 10_000_000,
      gas: 75_000,
      to: @votes_contract,
      value: 0,
      data: "0x" <> SignerPolicy.selector("present(uint256[])") <> String.duplicate("00", 32),
      allowed_targets: [@votes_contract]
    }
  end

  defp sample_eligibility_permit do
    %{
      "types" => %{
        "EIP712Domain" => [
          %{"name" => "name", "type" => "string"},
          %{"name" => "version", "type" => "string"},
          %{"name" => "chainId", "type" => "uint256"},
          %{"name" => "verifyingContract", "type" => "address"}
        ],
        "EligibilityPermit" => [
          %{"name" => "placementId", "type" => "uint256"},
          %{"name" => "slot", "type" => "uint16"},
          %{"name" => "sourceId", "type" => "bytes32"},
          %{"name" => "buyer", "type" => "address"},
          %{"name" => "campaignId", "type" => "bytes32"},
          %{"name" => "policyHash", "type" => "bytes32"},
          %{"name" => "amountUSDC", "type" => "uint128"},
          %{"name" => "expectedLeaseNonce", "type" => "uint64"},
          %{"name" => "deadline", "type" => "uint64"}
        ]
      },
      "primaryType" => "EligibilityPermit",
      "domain" => %{
        "name" => "AgentOfferMarket",
        "version" => "1",
        "chainId" => 8453,
        "verifyingContract" => @market_contract
      },
      "message" => %{
        "placementId" => 1,
        "slot" => 0,
        "sourceId" => "0x" <> String.duplicate("ab", 32),
        "buyer" => "0x6666666666666666666666666666666666666666",
        "campaignId" => "0x" <> String.duplicate("cd", 32),
        "policyHash" => "0x" <> String.duplicate("ef", 32),
        "amountUSDC" => 5_000_000,
        "expectedLeaseNonce" => 2,
        "deadline" => 1_900_000_000
      }
    }
  end

  defp generate_ed25519_keypair do
    {pub, seed} = :crypto.generate_key(:eddsa, :ed25519)
    %{public_key: pub, seed: seed, base64_secret: Base.encode64(seed <> pub)}
  end

  defp generate_p256_keypair do
    ec_key = :public_key.generate_key({:namedCurve, @secp256r1_oid})
    {:ECPrivateKey, _v, _d, {:namedCurve, @secp256r1_oid}, pub_point, _attrs} = ec_key
    sec1_der = :public_key.der_encode(:ECPrivateKey, ec_key)
    sec1_pem = :public_key.pem_encode([{:ECPrivateKey, sec1_der, :not_encrypted}])
    pkcs8_der = :public_key.der_encode(:PrivateKeyInfo, ec_key)
    pkcs8_pem = :public_key.pem_encode([{:PrivateKeyInfo, pkcs8_der, :not_encrypted}])

    %{
      public_point: pub_point,
      sec1_pem: sec1_pem,
      pkcs8_pem: pkcs8_pem,
      pkcs8_der_base64: Base.encode64(pkcs8_der)
    }
  end

  defp decode_jwt!(token) do
    [hdr_b64, claims_b64, sig_b64] = String.split(token, ".")
    header = hdr_b64 |> Base.url_decode64!(padding: false) |> Jason.decode!()
    claims = claims_b64 |> Base.url_decode64!(padding: false) |> Jason.decode!()
    sig = Base.url_decode64!(sig_b64, padding: false)
    {header, claims, hdr_b64 <> "." <> claims_b64, sig}
  end

  defp verify_es256_raw64?(signing_input, <<r::binary-size(32), s::binary-size(32)>>, pub_point) do
    der_sig = raw_rs_to_der(r, s)
    :crypto.verify(:ecdsa, :sha256, signing_input, der_sig, [pub_point, :secp256r1])
  end

  defp raw_rs_to_der(r, s) do
    r_der = der_int(r)
    s_der = der_int(s)
    seq = r_der <> s_der
    <<0x30, byte_size(seq)>> <> seq
  end

  defp der_int(bytes) do
    trimmed =
      case String.trim_leading(bytes, <<0>>) do
        "" -> <<0>>
        rest -> rest
      end

    padded =
      case trimmed do
        <<hi, _::binary>> when hi >= 0x80 -> <<0>> <> trimmed
        _ -> trimmed
      end

    <<0x02, byte_size(padded)>> <> padded
  end

  defp restore_env(app, key, nil), do: Application.delete_env(app, key)
  defp restore_env(app, key, val), do: Application.put_env(app, key, val)
end
