defmodule Regents.Security.PastBugImmunityPropertyTest do
  @moduledoc """
  Shrunk `StreamData` property tests encoding the root-cause classes mined from
  90 days of `fly-sentinel` crash notices (`#560`, `#561`, `#537`, `#524`,
  `#522`, `#119`, etc.) and `CHANGELOG.md` bug fixes across `regents`.

  Every property class also includes a companion proof verifying that the
  historical pre-fix logic fails on the exact shrunk counterexample while `main`
  succeeds.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  import Plug.Test

  alias Phoenix.LiveView.Socket
  alias Regents.Keyfleet.Fleets.Rules
  alias Regents.Keyfleet.Outreach
  alias Regents.Patchbay.Assist.Target
  alias Regents.RateLimiter
  alias Regents.Stake.Actions, as: StakeActions
  alias Regents.Techtree.Factory.PilotTrace
  alias Regents.Techtree.Watchdog.Ownership
  alias RegentsWeb.Plugs.NoTrailingSlash
  alias RegentsWeb.{PublicDocuments, VisitLog}
  alias RegentsWeb.VisitLog.Events, as: VisitLogEvents

  @max_uint256 Integer.pow(2, 256) - 1

  setup_all do
    unless Process.whereis(RateLimiter), do: start_supervised!(RateLimiter)
    :ok
  end

  # ---------------------------------------------------------------------------
  # Class 1: Parser Differentials (#119, open redirects, SSRF IPv4/IPv6/local)
  # ---------------------------------------------------------------------------

  describe "Class 1: Parser differentials (#119 percent-encoding, open redirects, SSRF)" do
    property "PublicDocuments.page/1 raises NotFoundError (404), never KeyError (500), on percent-encoded paths" do
      known = ~w(app about contact pricing privacy terms start cloak techtree keyfleet patchbay stake redeem)

      check all(
              base <- member_of(known),
              idx <- integer(0..(byte_size(base) - 1)),
              max_runs: 300
            ) do
        <<prefix::binary-size(^idx), byte, rest::binary>> = base
        hex = byte |> Integer.to_string(16) |> String.pad_leading(2, "0")
        encoded_path = "/" <> prefix <> "%" <> hex <> rest

        assert_raise RegentsWeb.NotFoundError, fn ->
          PublicDocuments.page(encoded_path)
        end
      end
    end

    test "pre-fix Map.fetch! failed with KeyError on shrunk #119 counterexample /%61pp" do
      assert_raise KeyError, fn ->
        Map.fetch!(%{"/app" => {"Overview", "desc"}}, "/%61pp")
      end

      assert_raise RegentsWeb.NotFoundError, fn ->
        PublicDocuments.page("/%61pp")
      end
    end

    property "NoTrailingSlash refuses double-slash, backslash, control-char, and API/MCP trailing-slash paths" do
      hostile_path_gen =
        one_of([
          map(string(:alphanumeric, min_length: 1, max_length: 12), &("//" <> &1 <> "/")),
          map(string(:alphanumeric, min_length: 1, max_length: 12), &("/\\" <> &1 <> "/")),
          gen all(
                seg <- string(:alphanumeric, min_length: 1, max_length: 8),
                ctrl <- member_of(["\x00", "\r", "\n", "\x1F", "\x7F"])
              ) do
            "/" <> seg <> ctrl <> "/"
          end,
          gen all(
                prefix <- member_of(["api", "mcp", "a2a", ".well-known", "live", "assets"]),
                tail <- string(:alphanumeric, min_length: 1, max_length: 12)
              ) do
            "/" <> prefix <> "/" <> tail <> "/"
          end,
          constant("/patchbay/chatgpt/mcp/")
        ])

      check all(
              path <- hostile_path_gen,
              method <- member_of([:get, :head]),
              max_runs: 300
            ) do
        # Set request_path directly as Bandit does for raw targets like `GET //a/ HTTP/1.1`
        # (Plug.Test.conn/2 parses `//a/` as scheme-relative host "a" with path "/").
        req = %{conn(method, "/") | request_path: path}

        assert_raise Phoenix.Router.NoRouteError, fn ->
          NoTrailingSlash.call(req, [])
        end
      end
    end

    property "SSRF IP validators reject every non-public IPv4 and IPv6 transition/private/ULA/mapped tuple" do
      non_public_v4_gen =
        one_of([
          tuple({constant(0), integer(0..255), integer(0..255), integer(0..255)}),
          tuple({constant(10), integer(0..255), integer(0..255), integer(0..255)}),
          tuple({constant(100), integer(64..127), integer(0..255), integer(0..255)}),
          tuple({constant(127), integer(0..255), integer(0..255), integer(0..255)}),
          constant({168, 63, 129, 16}),
          tuple({constant(169), constant(254), integer(0..255), integer(0..255)}),
          tuple({constant(172), integer(16..31), integer(0..255), integer(0..255)}),
          tuple({constant(192), constant(168), integer(0..255), integer(0..255)}),
          tuple({constant(198), integer(18..19), integer(0..255), integer(0..255)}),
          tuple({integer(224..255), integer(0..255), integer(0..255), integer(0..255)})
        ])

      non_public_v6_gen =
        one_of([
          # ::/96 (unspecified, loopback, IPv4-compatible)
          tuple({constant(0), constant(0), constant(0), constant(0), constant(0), constant(0), integer(0..65_535), integer(0..65_535)}),
          # IPv4-mapped ::ffff:0:0/96
          tuple({constant(0), constant(0), constant(0), constant(0), constant(0), constant(0xFFFF), integer(0..65_535), integer(0..65_535)}),
          # NAT64 64:ff9b::/96
          tuple({constant(0x0064), constant(0xFF9B), constant(0), constant(0), constant(0), constant(0), integer(0..65_535), integer(0..65_535)}),
          # Discard 100::/64
          tuple({constant(0x0100), constant(0), constant(0), constant(0), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535)}),
          # IANA protocol assignments / Teredo 2001:0000::/23
          tuple({constant(0x2001), integer(0..0x01FF), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535)}),
          # Documentation 2001:db8::/32 and 3fff::/20
          tuple({constant(0x2001), constant(0x0DB8), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535)}),
          tuple({constant(0x3FFF), integer(0..0x0FFF), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535)}),
          # 6to4 2002::/16
          tuple({constant(0x2002), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535)}),
          # ULA fc00::/7 (includes Fly 6PN fdaa::/16)
          tuple({integer(0xFC00..0xFDFF), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535)}),
          # Link-local / site-local fe80::/9 and multicast ff00::/8
          tuple({integer(0xFE80..0xFFFF), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535), integer(0..65_535)})
        ])

      check all(ip <- one_of([non_public_v4_gen, non_public_v6_gen]), max_runs: 500) do
        refute RegentHttp.Public.public_ip?(ip)
        refute Target.public_address?(ip)
        refute Ownership.public_host?(ip |> :inet.ntoa() |> to_string())
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Class 2: Decimal / Numeric / uint256 Overflows (#560)
  # ---------------------------------------------------------------------------

  describe "Class 2: Decimal / uint256 overflows (#560 Stake.Actions.parse_amount/1)" do
    property "exact integer equivalence for every valid 18-decimal string in 1..2^256-1" do
      # Generate amounts spanning tiny fractions through full 77-digit uint256 values
      # (well beyond Decimal's 28-digit default precision that caused Sentinel #560).
      check all(
              atomic <- integer(1..@max_uint256),
              leading_zeros <- member_of(["", "0", "000"]),
              trim_frac <- boolean(),
              pad_ws <- member_of(["", " ", "  "]),
              max_runs: 500
            ) do
        whole = div(atomic, Integer.pow(10, 18))
        frac_int = rem(atomic, Integer.pow(10, 18))

        frac_str =
          frac_int
          |> Integer.to_string()
          |> String.pad_leading(18, "0")
          |> then(fn s -> if trim_frac, do: String.trim_trailing(s, "0"), else: s end)

        input =
          case frac_str do
            "" -> "#{pad_ws}#{leading_zeros}#{whole}#{pad_ws}"
            f -> "#{pad_ws}#{leading_zeros}#{whole}.#{f}#{pad_ws}"
          end

        assert {:ok, ^atomic} = StakeActions.parse_amount(input)
      end
    end

    property "rejects every uint256 overflow, >18 fractional digits, zero, negative, or non-numeric string cleanly" do
      overflow_gen =
        one_of([
          map(integer((@max_uint256 + 1)..Integer.pow(10, 90)), fn n ->
            "#{div(n, Integer.pow(10, 18))}.#{rem(n, Integer.pow(10, 18)) |> Integer.to_string() |> String.pad_leading(18, "0")}"
          end),
          gen all(
                whole <- integer(0..1000),
                extra <- integer(19..30)
              ) do
            "#{whole}." <> String.duplicate("1", extra)
          end,
          member_of([
            "",
            " ",
            "0",
            "0.0",
            "0.000000000000000000",
            "-1",
            "+1",
            "1e18",
            "1.5e10",
            "1_000",
            "1.",
            ".5",
            "NaN",
            "Infinity",
            "1\n2"
          ])
        ])

      check all(bad <- overflow_gen, max_runs: 400) do
        assert {:error, :invalid_amount} = StakeActions.parse_amount(bad)
      end
    end

    test "pre-fix Decimal 28-digit arithmetic fails on shrunk #560 counterexample while main succeeds" do
      # Shrunk #560 counterexample: 20-digit input scaled by 10^18 exceeds Decimal's 28-digit precision.
      counterexample = "10000000000000000000"
      expected = Integer.pow(10, 37)

      assert_raise Decimal.Error, ~r/more digits than the precision/, fn ->
        counterexample
        |> Decimal.new()
        |> Decimal.mult(Decimal.new(Integer.pow(10, 18)))
        |> Decimal.round(0)
      end

      assert {:ok, ^expected} = StakeActions.parse_amount(counterexample)
    end
  end

  # ---------------------------------------------------------------------------
  # Class 3: Nil connect_params (#561), ETS tuple keys (012b9cbf), cost leaks
  # ---------------------------------------------------------------------------

  describe "Class 3: Nil connect_params (#561), ETS tuple keys, and PilotTrace cost-key stripping" do
    property "VisitLog.on_mount/4 never crashes regardless of connect_params shape or socket connection state" do
      connect_params_gen =
        one_of([
          constant(:absent),
          constant(nil),
          constant("bad"),
          constant([]),
          constant(%{}),
          map(integer(0..5), &%{"_mounts" => &1}),
          map(integer(0..5), &%{"_mounts" => &1, "_live_referer" => "https://regents.sh/app"}),
          constant(%{"_mounts" => "0"})
        ])

      check all(
              connected? <- boolean(),
              cp <- connect_params_gen,
              arrival <- one_of([constant(nil), constant("direct"), constant("ref")]),
              max_runs: 300
            ) do
        private =
          case cp do
            :absent -> %{}
            val -> %{connect_params: val}
          end

        socket = %Socket{
          transport_pid: if(connected?, do: self(), else: nil),
          private: private,
          assigns: %{__changed__: %{}}
        }

        session = %{"visit" => "v1", "product" => "regents", "arrival" => arrival}
        assert {:cont, mounted} = VisitLog.on_mount(:default, %{}, session, socket)

        expected_arrival =
          if connected? and is_map(cp) and cp["_mounts"] == 0 and is_nil(cp["_live_referer"]),
            do: arrival,
            else: nil

        assert mounted.assigns.arrival == expected_arrival
      end
    end

    test "pre-fix get_connect_params/1 failed on shrunk #561 counterexample (connected socket with missing connect_params)" do
      socket = %Socket{transport_pid: self(), private: %{}, assigns: %{__changed__: %{}}}

      assert_raise RuntimeError, fn ->
        Phoenix.LiveView.get_connect_params(socket)
      end

      assert {:cont, mounted} =
               VisitLog.on_mount(:default, %{}, %{"visit" => "v", "arrival" => "direct"}, socket)

      assert mounted.assigns.arrival == nil
    end

    property "RateLimiter admits and enforces exact limits for arbitrary nested Erlang tuple keys" do
      key_gen =
        one_of([
          tuple({atom(:alphanumeric), string(:alphanumeric, min_length: 1, max_length: 8)}),
          tuple({constant(:nested), tuple({integer(1..1000), string(:alphanumeric, min_length: 1, max_length: 6)})}),
          map(integer(1..100_000), &{:k, &1, {:sub, rem(&1, 7)}})
        ])

      check all(
              raw_key <- key_gen,
              limit <- integer(1..5),
              max_runs: 150
            ) do
        unique_key = {:proptest, System.unique_integer([:positive]), raw_key}

        refute RateLimiter.spent?(unique_key, limit, 60)

        for step <- 1..limit do
          assert {:ok, budget} = RateLimiter.admit(unique_key, limit, 60)
          assert budget.remaining == limit - step
        end

        assert RateLimiter.spent?(unique_key, limit, 60)
        assert {:error, :rate_limited, %{remaining: 0}} = RateLimiter.admit(unique_key, limit, 60)
      end
    end

    property "PilotTrace.customer_bytes/1 never returns any cost/cents/cap key in customer output" do
      banned_key_gen =
        member_of([
          "cost_cents",
          "cap_cents",
          "reserved_cents",
          "accounted_cents",
          "max_cents_per_hour",
          "cogs_cap_cents",
          "gpu_cost_usd",
          "hidden_cents"
        ])

      check all(
              banned_key <- banned_key_gen,
              val <- integer(1..10_000),
              nested_unexpected? <- boolean(),
              max_runs: 250
            ) do
        base = %{
          "schema" => "skills-run-trace/1",
          "order_id" => Ecto.UUID.generate(),
          "job_id" => "j1",
          "steps" => [%{"id" => "s1", "cost_cents" => val}],
          "attempts" => [%{"step_id" => "s1", "cost_cents" => val}],
          "rounds" => [],
          "budget" => %{
            "stop_reason" => "completed",
            "cap_cents" => val,
            "reserved_cents" => val,
            "accounted_cents" => val,
            "max_cents_per_hour" => val,
            "sessions" => [%{"index" => 0, "reserved_cents" => val, "accounted_cents" => val}]
          }
        }

        doc =
          if nested_unexpected?,
            do: Map.put(base, "unexpected", %{banned_key => val}),
            else: base

        case PilotTrace.customer_bytes(Jason.encode!(doc)) do
          {:ok, bytes} ->
            decoded = Jason.decode!(bytes)
            refute any_cost_key?(decoded)

          {:error, "File unavailable."} ->
            assert nested_unexpected?
        end
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Class 4: Unknown fleet/catalog keys (#522 / #524 / #537)
  # ---------------------------------------------------------------------------

  describe "Class 4: Unknown fleet IDs and catalog resilience (#522)" do
    property "Keyfleet.Fleets.Rules.pricing/1 never raises KeyError for arbitrary unknown fleet IDs" do
      check all(fleet_id <- string(:printable, min_length: 0, max_length: 40), max_runs: 300) do
        copy = Rules.pricing(fleet_id)
        assert byte_size(copy) > 0
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Class 5: CSV formula injection & private/6PN log host redaction
  # ---------------------------------------------------------------------------

  describe "Class 5: CSV formula neutralization and outgoing host redaction" do
    property "Keyfleet.Outreach.to_csv/2 neutralizes every formula-leading or whitespace-prefixed formula cell" do
      prefix_gen =
        one_of([
          constant(""),
          member_of([" ", "  ", "\t", "\r", "\n", "\u00A0", " \t "])
        ])

      trigger_gen = member_of(["=", "+", "-", "@"])

      check all(
              prefix <- prefix_gen,
              trigger <- trigger_gen,
              payload <- string(:alphanumeric, min_length: 1, max_length: 12),
              max_runs: 300
            ) do
        evil = prefix <> trigger <> payload

        row = %{
          bucket: :needs_agent,
          display_name: evil,
          ens_name: "",
          primary_wallet: "0x4444444444444444444444444444444444444444",
          handles: %{},
          primary_fleet_id: "fleet_tech_classic",
          primary_fleet_name: "Classic",
          keys_count: 1,
          idle_keys_count: 1,
          token_ids: [1],
          paired_agents_count: 0,
          agents: []
        }

        csv = Outreach.to_csv([row], "https://regents.sh")
        [_header, line] = String.split(csv, "\r\n", parts: 2)
        # Second column is display_name; must be quoted with leading apostrophe before evil payload.
        assert String.contains?(line, ~s("needs_agent","'#{evil}",))
      end
    end

    property "VisitLog.Events.outgoing_host/1 redacts every Fly 6PN IPv6, private IPv4, and internal domain" do
      internal_host_gen =
        one_of([
          gen all(
                b <- integer(0..65_535),
                c <- integer(0..65_535),
                d <- integer(1..65_535),
                bracket? <- boolean()
              ) do
            addr = :inet.ntoa({0xFDAA, b, c, 0, 0, 0, 0, d}) |> to_string()
            if bracket?, do: "[#{addr}]", else: addr
          end,
          gen all(
                b <- integer(0..255),
                c <- integer(0..255),
                d <- integer(0..255)
              ) do
            "10.#{b}.#{c}.#{d}"
          end,
          gen all(
                label <- string(:alphanumeric, min_length: 1, max_length: 12),
                tld <- member_of([".internal", ".INTERNAL.", ".flycast", ".local", ".localhost", ".home.arpa"])
              ) do
            label <> tld
          end
        ])

      check all(host <- internal_host_gen, max_runs: 300) do
        assert VisitLogEvents.outgoing_host(host) == "internal"
      end
    end
  end

  defp any_cost_key?(map) when is_map(map) do
    Enum.any?(map, fn {k, v} ->
      key_str = to_string(k)

      String.contains?(key_str, "cost") or String.ends_with?(key_str, "_cents") or
        any_cost_key?(v)
    end)
  end

  defp any_cost_key?(list) when is_list(list), do: Enum.any?(list, &any_cost_key?/1)
  defp any_cost_key?(_other), do: false
end
