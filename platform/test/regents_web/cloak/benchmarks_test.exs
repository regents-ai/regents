defmodule RegentsWeb.Cloak.BenchmarksTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Cloak.Benchmarks
  alias RegentsWeb.Cloak.BenchmarksLive
  alias RegentsWeb.{Endpoint, PublicDocuments}
  alias Vix.Vips.Image

  @deterministic_seed <<
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    31,
    32
  >>

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.EtsOwner), do: [], else: [Regents.EtsOwner]) ++
        if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
        if(Process.whereis(Regents.RateLimiter), do: [], else: [Regents.RateLimiter]) ++
        if(Process.whereis(RegentsWeb.Endpoint),
          do: [],
          else: [{RegentsWeb.Endpoint, server: false}]
        )

    case children do
      [] ->
        :ok

      list ->
        {:ok, sup} = Supervisor.start_link(list, strategy: :one_for_one)

        on_exit(fn ->
          try do
            if Process.alive?(sup), do: Supervisor.stop(sup)
          catch
            :exit, _ -> :ok
          end
        end)

        :ok
    end
  end

  setup do
    Benchmarks.reset_memory_store()
    on_exit(fn -> Benchmarks.reset_memory_store() end)
    :ok
  end

  defp base_payload(overrides \\ %{}) do
    base = %{
      "recorded_at" => "2026-12-13T19:30:00Z",
      "machine_slug" => "apple-m5-pro-64gb",
      "hardware" => %{
        "chip" => "Apple M5 Pro",
        "chip_family" => "M5 Pro",
        "ram_gib" => 64,
        "gpu_vram_gib" => 48,
        "os" => "macOS",
        "os_version" => "26.2",
        "arch" => "arm64",
        "form_factor" => "Mac mini"
      },
      "model" => %{
        "id" => "mlx-community/Qwen4-35B-A3B-4bit",
        "display_name" => "Qwen4-35B-A3B",
        "maker" => "Alibaba",
        "quantization" => "4-bit",
        "weights_sha256" => nil,
        "adapter_name" => nil,
        "draft_model" => "Splash + RadixArk"
      },
      "runtime" => %{
        "engine" => "MLX",
        "engine_version" => "0.24.0",
        "cloak_version" => "0.11.0-beta.1",
        "cloak_channel" => "macos",
        "setup_label" => "MLX 4-bit · Splash + RadixArk"
      },
      "suite" => %{
        "id" => "speed-mem-v1",
        "version" => "1.0.0",
        "digest_sha256" => Benchmarks.suite_digest("speed-mem-v1"),
        "category" => "generation_speed",
        "used_for" => "Text generation"
      },
      "metrics" => %{
        "headline_value" => "121.2 tok/s",
        "headline_numeric" => 121.2,
        "headline_unit" => "tok/s",
        "decode_tok_s" => 121.2,
        "prefill_tok_s" => 890.4,
        "ttft_ms" => 210,
        "peak_ram_gb" => 22.4,
        "context_tokens" => 512,
        "duration_ms" => 14_820,
        "cases_ok" => nil,
        "cases_total" => nil,
        "tokens_used" => 1024,
        "thermal_state" => "nominal",
        "thinking_enabled" => false
      },
      "attribution" => %{
        "anonymous" => true,
        "handle" => nil,
        "x_handle" => nil,
        "source_url" => nil
      }
    }

    deep_merge(base, overrides)
  end

  defp deep_merge(left, right) when is_map(left) and is_map(right) do
    Map.merge(left, right, fn _k, v1, v2 -> deep_merge(v1, v2) end)
  end

  defp deep_merge(_left, right), do: right

  defp call_get(path, accept) do
    octet = rem(System.unique_integer([:positive]), 250) + 1

    %{conn(:get, path) | remote_ip: {10, 245, 7, octet}}
    |> put_req_header("accept", accept)
    |> Endpoint.call(Endpoint.init([]))
  end

  defp call_post_json(path, body_map) do
    octet = rem(System.unique_integer([:positive]), 250) + 1

    %{conn(:post, path, Jason.encode!(body_map)) | remote_ip: {10, 245, 8, octet}}
    |> put_req_header("content-type", "application/json")
    |> put_req_header("accept", "application/json")
    |> Endpoint.call(Endpoint.init([]))
  end

  describe "cloak-bench/1 Ed25519 signing, verification, and privacy enforcement" do
    test "verifies a deterministic signed cloak-bench/1 envelope and computes signer_key_id" do
      envelope = Benchmarks.sign_envelope(base_payload(), @deterministic_seed)
      assert envelope["schema"] == "cloak-bench/1"
      assert byte_size(envelope["payload_sha256"]) == 64

      assert {:ok, verified} = Benchmarks.verify_envelope(envelope)
      assert verified.evidence_tier == "cloak_signed"
      assert verified.machine_slug == "apple-m5-pro-64gb"
      assert verified.headline_numeric == 121.2
      assert verified.payload_sha256 == envelope["payload_sha256"]

      {:ok, pub_bytes} = Base.url_decode64(envelope["signature"]["public_key_b64"], padding: false)
      assert byte_size(pub_bytes) == 32
      assert verified.signer_key_id == Benchmarks.sha256_hex(pub_bytes)
    end

    test "rejects invalid signature with 422 and never downgrades to self_reported" do
      envelope = Benchmarks.sign_envelope(base_payload(), @deterministic_seed)
      {:ok, sig_bytes} = Base.url_decode64(envelope["signature"]["signature_b64"], padding: false)
      <<first, rest::binary>> = sig_bytes
      corrupted_sig = Base.url_encode64(<<Bitwise.bxor(first, 0xFF), rest::binary>>, padding: false)
      bad_envelope = put_in(envelope, ["signature", "signature_b64"], corrupted_sig)

      assert {:error, :invalid_signature} = Benchmarks.verify_envelope(bad_envelope)

      conn = call_post_json("/api/v1/cloak/benchmarks", bad_envelope)
      assert conn.status == 422
      body = Jason.decode!(conn.resp_body)
      assert body["error"]["code"] == "invalid_signature"
    end

    test "rejects tampered canonical payload with 422" do
      envelope = Benchmarks.sign_envelope(base_payload(), @deterministic_seed)

      tampered_json =
        String.replace(envelope["payload_canonical_json"], "121.2 tok/s", "999.9 tok/s")

      tampered = Map.put(envelope, "payload_canonical_json", tampered_json)

      assert {:error, :payload_digest_mismatch} = Benchmarks.verify_envelope(tampered)

      conn = call_post_json("/api/v1/cloak/benchmarks", tampered)
      assert conn.status == 422
      assert Jason.decode!(conn.resp_body)["error"]["code"] == "payload_digest_mismatch"
    end

    test "rejects local filesystem path leak and secret token leak fail-closed with 422" do
      path_payload =
        base_payload(%{"model" => %{"id" => "/Users/alice/private-models/qwen4.gguf"}})

      path_envelope = Benchmarks.sign_envelope(path_payload, @deterministic_seed)
      assert {:error, {:privacy_violation, :local_path}} = Benchmarks.verify_envelope(path_envelope)

      path_conn = call_post_json("/api/v1/cloak/benchmarks", path_envelope)
      assert path_conn.status == 422
      assert Jason.decode!(path_conn.resp_body)["error"]["code"] == "privacy_violation"

      secret_payload =
        base_payload(%{"runtime" => %{"setup_label" => "MLX sk-live-secret123456"}})

      secret_envelope = Benchmarks.sign_envelope(secret_payload, @deterministic_seed)

      assert {:error, {:privacy_violation, :secret_token}} =
               Benchmarks.verify_envelope(secret_envelope)

      secret_conn = call_post_json("/api/v1/cloak/benchmarks", secret_envelope)
      assert secret_conn.status == 422
      assert Jason.decode!(secret_conn.resp_body)["error"]["code"] == "privacy_violation"

      ip_payload = base_payload(%{"runtime" => %{"setup_label" => "host 192.168.1.42"}})
      ip_envelope = Benchmarks.sign_envelope(ip_payload, @deterministic_seed)
      assert {:error, {:privacy_violation, :ip_address}} = Benchmarks.verify_envelope(ip_envelope)

      unknown_payload = Map.put(base_payload(), "prompt_transcript", "never allow transcripts")
      unknown_envelope = Benchmarks.sign_envelope(unknown_payload, @deterministic_seed)
      assert {:error, {:unknown_field, "prompt_transcript"}} = Benchmarks.verify_envelope(unknown_envelope)
    end

    test "accepts unsigned submission as 201 self_reported and excludes it from default medians" do
      payload =
        base_payload(%{
          "machine_slug" => "windows-rtx-4090-24gb",
          "hardware" => %{
            "chip" => "NVIDIA RTX 4090",
            "chip_family" => "RTX 4090",
            "ram_gib" => 64,
            "gpu_vram_gib" => 24,
            "os" => "Windows",
            "os_version" => "11",
            "arch" => "x86_64",
            "form_factor" => "Desktop"
          },
          "metrics" => %{"headline_value" => "155.0 tok/s", "headline_numeric" => 155.0, "decode_tok_s" => 155.0}
        })

      canonical = Benchmarks.canonical_json(payload)

      unsigned_envelope = %{
        "schema" => "cloak-bench/1",
        "payload_canonical_json" => canonical,
        "payload_sha256" => Benchmarks.sha256_hex(canonical),
        "signature" => nil
      }

      post_conn = call_post_json("/api/v1/cloak/benchmarks", unsigned_envelope)
      assert post_conn.status == 201
      created = Jason.decode!(post_conn.resp_body)
      assert created["evidence_tier"] == "self_reported"
      assert created["machine_slug"] == "windows-rtx-4090-24gb"
      assert created["signer_key_id"] == nil

      # Excluded from default leaderboard medians
      default_conn = call_get("/api/v1/cloak/benchmarks?chip=RTX+4090", "application/json")
      assert default_conn.status == 200
      assert Jason.decode!(default_conn.resp_body)["leaderboard"] == []

      # Included when explicitly requested via tier=self_reported
      opt_in_conn =
        call_get("/api/v1/cloak/benchmarks?chip=RTX+4090&tier=self_reported", "application/json")

      assert opt_in_conn.status == 200
      rows = Jason.decode!(opt_in_conn.resp_body)["leaderboard"]
      assert length(rows) == 1
      assert hd(rows)["evidence_tier"] == "self_reported"
      assert hd(rows)["median_numeric"] == 155.0
    end
  end

  describe "community corroboration and Tukey IQR outlier quarantine" do
    test "promotes to community_corroborated at 3+ distinct signers and quarantines extreme outliers" do
      readings = [
        {1, 118.0},
        {2, 120.0},
        {3, 121.0},
        {4, 122.0},
        {5, 999.0}
      ]

      for {idx, tok_s} <- readings do
        seed = <<idx::8, 2::8, 3::8, 4::8, 0::224>>

        payload =
          base_payload(%{
            "recorded_at" => "2026-12-13T19:3#{idx}:00Z",
            "machine_slug" => "apple-m5-max-128gb",
            "hardware" => %{
              "chip" => "Apple M5 Max",
              "chip_family" => "M5 Max",
              "ram_gib" => 128,
              "gpu_vram_gib" => 96,
              "os" => "macOS",
              "os_version" => "26.2",
              "arch" => "arm64",
              "form_factor" => "Mac Studio"
            },
            "metrics" => %{
              "headline_value" => "#{tok_s} tok/s",
              "headline_numeric" => tok_s,
              "decode_tok_s" => tok_s,
              "duration_ms" => 14_000 + idx * 100
            }
          })

        envelope = Benchmarks.sign_envelope(payload, seed)
        conn = call_post_json("/api/v1/cloak/benchmarks", envelope)
        assert conn.status == 201
      end

      api_conn =
        call_get(
          "/api/v1/cloak/benchmarks?chip=M5+Max&tier=community_corroborated",
          "application/json"
        )

      assert api_conn.status == 200
      [group] = Jason.decode!(api_conn.resp_body)["leaderboard"]
      assert group["evidence_tier"] == "community_corroborated"
      assert group["distinct_signers"] == 4
      assert group["sample_count"] == 5
      assert group["inlier_count"] == 4
      assert group["quarantined_count"] == 1
      assert group["median_numeric"] == 120.5
      assert group["p25_numeric"] == 119.5
      assert group["p75_numeric"] == 121.25
    end
  end

  describe "HTML pages, Markdown twin, and Vix PNG share cards" do
    test "end-to-end POST -> /cloak/benchmarks/:id -> /cloak/benchmarks/card/:id.png (1200x630 & poster)" do
      envelope = Benchmarks.sign_envelope(base_payload(), @deterministic_seed)
      post_conn = call_post_json("/api/v1/cloak/benchmarks", envelope)
      assert post_conn.status == 201
      created = Jason.decode!(post_conn.resp_body)

      id = created["id"]
      assert created["evidence_tier"] == "cloak_signed"
      assert created["permalink"] =~ "/cloak/benchmarks/#{id}"
      assert created["card_png_url"] =~ "/cloak/benchmarks/card/#{id}.png"
      assert created["poster_png_url"] =~ "/cloak/benchmarks/card/#{id}.png?format=poster"

      # Public index page + title + favicon + metadata
      index_conn = call_get("/cloak/benchmarks", "text/html")
      assert index_conn.status == 200
      doc = Floki.parse_document!(index_conn.resp_body)
      assert Floki.text(Floki.find(doc, "title")) == "Cloak · Benchmarks"
      assert index_conn.resp_body =~ "What runs best on your machine?"
      assert index_conn.resp_body =~ "/docs/trust-boundaries"
      assert index_conn.resp_body =~ "cloak://benchmarks/run?"

      # Show page for submitted receipt id
      show_conn = call_get("/cloak/benchmarks/#{id}", "text/html")
      assert show_conn.status == 200
      assert show_conn.resp_body =~ "ONE MAC MINI."
      assert show_conn.resp_body =~ created["receipt_sha256"]
      assert show_conn.resp_body =~ "Download PNG Card"
      assert show_conn.resp_body =~ "Download X Card (1200×630)"
      assert show_conn.resp_body =~ "Copy X Share Link"
      assert show_conn.resp_body =~ "Export JSON"
      assert show_conn.resp_body =~ "/cloak/benchmarks/card/#{id}.png"

      # Canonical Markdown twin
      md_conn = call_get("/cloak/benchmarks.md", "text/markdown")
      assert md_conn.status == 200
      assert hd(get_resp_header(md_conn, "content-type")) =~ "text/markdown"
      assert get_resp_header(md_conn, "access-control-allow-origin") == ["*"]
      assert hd(get_resp_header(md_conn, "link")) =~ ~s(/cloak/benchmarks>; rel="canonical")
      assert md_conn.resp_body =~ "# Cloak Benchmarks"
      assert md_conn.resp_body =~ Benchmarks.suite_digest("speed-mem-v1")
      assert md_conn.resp_body =~ "/docs/trust-boundaries"

      # Default 1200x630 PNG card
      card_conn = call_get("/cloak/benchmarks/card/#{id}.png", "image/png")
      assert card_conn.status == 200
      assert get_resp_header(card_conn, "content-type") == ["image/png"]
      assert <<0x89, 0x50, 0x4E, 0x47, _rest::binary>> = card_conn.resp_body
      {:ok, card_img} = Image.new_from_buffer(card_conn.resp_body)
      assert Image.width(card_img) == 1200
      assert Image.height(card_img) == 630

      # Poster PNG card (?format=poster -> 1200x1360)
      poster_conn = call_get("/cloak/benchmarks/card/#{id}.png?format=poster", "image/png")
      assert poster_conn.status == 200
      assert get_resp_header(poster_conn, "content-type") == ["image/png"]
      assert <<0x89, 0x50, 0x4E, 0x47, _rest::binary>> = poster_conn.resp_body
      {:ok, poster_img} = Image.new_from_buffer(poster_conn.resp_body)
      assert Image.width(poster_img) == 1200
      assert Image.height(poster_img) == 1360

      # PublicDocuments parity & sitemap
      page_meta = Map.new(PublicDocuments.page("/cloak/benchmarks"))
      assert page_meta.page_title == "Cloak · Benchmarks"
      assert String.length(page_meta.page_description) <= 160
      assert PublicDocuments.sitemap() =~ "/cloak/benchmarks</loc>"

      # Machine slug route & negotiated Accept: text/markdown
      machine_conn = call_get("/cloak/benchmarks/machines/apple-m5-pro-64gb", "text/html")
      assert machine_conn.status == 200
      assert machine_conn.resp_body =~ "ONE MAC MINI."

      neg_md_conn = call_get("/cloak/benchmarks", "text/markdown")
      assert neg_md_conn.status == 200
      assert hd(get_resp_header(neg_md_conn, "content-type")) =~ "text/markdown"
      assert neg_md_conn.resp_body =~ "# Cloak Benchmarks"

      # Duplicate payload_sha256 rejected with 409 Conflict
      dup_conn = call_post_json("/api/v1/cloak/benchmarks", envelope)
      assert dup_conn.status == 409
      assert Jason.decode!(dup_conn.resp_body)["error"]["code"] == "duplicate_submission"
    end

    test "LiveView filter bar, machine showcase tabs, JSON export, and receipt inspector work interactively" do
      # HTTP query-string filtering
      linux_conn = call_get("/cloak/benchmarks?os=Linux", "text/html")
      assert linux_conn.status == 200
      assert linux_conn.resp_body =~ "NVIDIA RTX 5090"
      assert linux_conn.resp_body =~ "llama.cpp CUDA"

      # Mount & handle_params on :index
      base_socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, live_action: :index}}
      {:ok, socket} = BenchmarksLive.mount(%{}, %{}, base_socket)
      {:noreply, socket} = BenchmarksLive.handle_params(%{}, "http://localhost/cloak/benchmarks", socket)

      # Switch featured machine tab
      {:noreply, socket} =
        BenchmarksLive.handle_event("select_machine", %{"slug" => "apple-m4-max-128gb"}, socket)

      assert socket.assigns.active_machine.machine_slug == "apple-m4-max-128gb"
      index_html = render_component(&BenchmarksLive.render/1, socket.assigns)
      assert index_html =~ "Apple M4 Max · 128 GB"

      # Filter event triggers push_patch with clean query string
      {:noreply, patched} =
        BenchmarksLive.handle_event("filter", %{"os" => "Linux", "chip" => ""}, socket)

      assert patched.redirected == {:live, :patch, %{kind: :replace, to: "/cloak/benchmarks?os=Linux"}}

      # Mount & handle_params on :show and toggle receipt + JSON export drawers
      show_base = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, live_action: :show}}
      {:ok, show_socket} = BenchmarksLive.mount(%{}, %{}, show_base)

      {:noreply, show_socket} =
        BenchmarksLive.handle_params(
          %{"id" => "apple-m5-pro-64gb"},
          "http://localhost/cloak/benchmarks/apple-m5-pro-64gb",
          show_socket
        )

      {:noreply, show_socket} = BenchmarksLive.handle_event("toggle_receipt", %{}, show_socket)
      {:noreply, show_socket} = BenchmarksLive.handle_event("toggle_json", %{}, show_socket)
      show_html = render_component(&BenchmarksLive.render/1, show_socket.assigns)
      assert show_html =~ "payload_canonical_json · cloak-bench/1"
      assert show_html =~ "cloak-bench/1 · receipt export JSON"
    end
  end
end
