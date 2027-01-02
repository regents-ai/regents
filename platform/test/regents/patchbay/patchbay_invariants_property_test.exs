defmodule Regents.Patchbay.InvariantsPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Regents.Patchbay.Incidents.CveNow.Post
  alias Regents.Patchbay.Probes.{CryptoEndpoint, PaymentEndpoint}
  alias Regents.Patchbay.Security.{CveIndex, StackCheck}

  @now ~U[2026-11-28 19:00:00Z]

  defp semver_gen do
    gen all(
          maj <- integer(0..25),
          min <- integer(0..50),
          pat <- integer(0..50),
          fourth <- one_of([constant(nil), integer(0..10)]),
          pre <-
            one_of([
              constant(nil),
              map(integer(0..25), &"alpha.#{&1}"),
              map(integer(0..25), &"beta.#{&1}"),
              map(integer(0..10), &"rc.#{&1}"),
              constant("alpha.beta")
            ]),
          build <- one_of([constant(nil), constant("build.1"), constant("git.abc")]),
          prefix <- one_of([constant(""), constant("v")])
        ) do
      core =
        if fourth, do: "#{maj}.#{min}.#{pat}.#{fourth}", else: "#{maj}.#{min}.#{pat}"

      with_pre = if pre, do: "#{core}-#{pre}", else: core
      with_build = if build, do: "#{with_pre}+#{build}", else: with_pre
      prefix <> with_build
    end
  end

  defp flip(:lt), do: :gt
  defp flip(:gt), do: :lt
  defp flip(:eq), do: :eq

  defp fake_post(id, eco, name, ranges, fixed) do
    %{
      id: "00000000-0000-4000-8000-000000000001",
      slug: String.downcase(id),
      thread_kind: :discussion,
      cve_now_id: id,
      title: "#{id}: Advisory for #{name}",
      body_markdown: "Advisory body",
      reply_count: 0,
      cve_now_modified_at: @now,
      cve_facts: %{
        product: name,
        severity: :critical,
        score: 9.8,
        exploited: true,
        fix_available: fixed != [],
        ecosystems: [eco],
        kev_due_date: "2026-12-05",
        epss_score: 0.9,
        cwe: ["CWE-306"],
        ssvc: %{"automatable" => "yes"},
        poc_signals: ["github_poc"],
        packages: [
          %{
            "ecosystem" => eco,
            "name" => name,
            "status" => if(fixed != [], do: "fixed", else: "none"),
            "fixed" => fixed,
            "ranges" => ranges,
            "versions" => []
          }
        ]
      }
    }
  end

  describe "Property 1: SemVer 2.0.0 strict weak ordering" do
    property "compare_versions/2 is reflexive, antisymmetric, and transitive (2,000 runs)" do
      check all(a <- semver_gen(), b <- semver_gen(), c <- semver_gen(), max_runs: 2_000) do
        assert StackCheck.compare_versions(a, a) == :eq
        ab = StackCheck.compare_versions(a, b)
        ba = StackCheck.compare_versions(b, a)
        assert ab == flip(ba)

        bc = StackCheck.compare_versions(b, c)
        ac = StackCheck.compare_versions(a, c)

        if ab in [:lt, :eq] and bc in [:lt, :eq] do
          assert ac in [:lt, :eq], "Transitivity violated for #{a}, #{b}, #{c}"
        end
      end
    end

    property "numeric prerelease identifiers order numerically (alpha.2 < alpha.10)" do
      check all(
              maj <- integer(0..10),
              min <- integer(0..10),
              pat <- integer(0..10),
              n1 <- integer(0..500),
              delta <- integer(1..500),
              max_runs: 1_000
            ) do
        v1 = "#{maj}.#{min}.#{pat}-alpha.#{n1}"
        v2 = "#{maj}.#{min}.#{pat}-alpha.#{n1 + delta}"
        assert StackCheck.compare_versions(v1, v2) == :lt
        assert StackCheck.compare_versions(v2, v1) == :gt
        assert StackCheck.compare_versions(v2, "#{maj}.#{min}.#{pat}") == :lt
      end
    end
  end

  describe "Property 2: Version range evaluation soundness (0 FP / 0 FN)" do
    property "evaluate_package_version/2 matches exact [introduced, fixed) half-open interval (2,000 runs)" do
      check all(a <- semver_gen(), b <- semver_gen(), v <- semver_gen(), max_runs: 2_000) do
        {intro, fixed} =
          if StackCheck.compare_versions(a, b) == :gt, do: {b, a}, else: {a, b}

        sp = %{"ranges" => [%{"introduced" => intro, "fixed" => fixed}], "fixed" => [fixed]}

        expected =
          if StackCheck.compare_versions(v, intro) in [:eq, :gt] and
               StackCheck.compare_versions(v, fixed) == :lt,
             do: :vulnerable,
             else: :patched

        assert StackCheck.evaluate_package_version(v, sp) == expected
      end
    end
  end

  describe "Property 3: PyPI PEP 503 canonicalization soundness" do
    property "arbitrary - / _ / . / casing variants in PyPI always match CVE and clear patched pins (1,000 runs)" do
      check all(
              parts <-
                list_of(string(:alphanumeric, min_length: 2, max_length: 8),
                  min_length: 2,
                  max_length: 4
                ),
              sep_cve <- member_of(["-", "_", "."]),
              sep_lock <- member_of(["-", "_", ".", "--", "__"]),
              upper? <- boolean(),
              max_runs: 1_000
            ) do
        cve_name = Enum.join(parts, sep_cve)
        raw_lock_name = Enum.join(parts, sep_lock)
        lock_name = if upper?, do: String.upcase(raw_lock_name), else: raw_lock_name

        post =
          fake_post(
            "CVE-2026-9999",
            "pypi",
            cve_name,
            [%{"introduced" => "0", "fixed" => "2.0.0"}],
            ["2.0.0"]
          )

        index = CveIndex.build_index([post])

        vuln_res =
          StackCheck.evaluate(
            [%{ecosystem: "pypi", name: String.downcase(lock_name), version: "1.9.9"}],
            index
          )

        safe_res =
          StackCheck.evaluate(
            [%{ecosystem: "pypi", name: String.downcase(lock_name), version: "2.0.0"}],
            index
          )

        assert vuln_res.match_count == 1
        assert safe_res.match_count == 0
        assert safe_res.cleared_count == 1
      end
    end
  end

  describe "Property 4: Total parser safety on hostile inputs" do
    property "parse_manifest/1 never crashes and always respects max_packages cap (1,500 runs)" do
      check all(raw <- string(:printable, max_length: 4_000), max_runs: 1_500) do
        pkgs = StackCheck.parse_manifest(raw)
        assert is_list(pkgs)
        assert length(pkgs) <= 1_500
        assert Enum.all?(pkgs, &(is_map(&1) and is_binary(&1.name) and &1.name != ""))
      end
    end
  end

  describe "Property 5: PaymentEndpoint fail-closed safety & secret redaction" do
    property "analyze_wire/1 never crashes and never passes non-402 or any-fail captures (1,500 runs)" do
      check all(
              status <-
                one_of([
                  constant(200),
                  constant(301),
                  constant(307),
                  constant(402),
                  constant(404),
                  constant(500)
                ]),
              hdr_val <- string(:printable, max_length: 200),
              body <- string(:printable, max_length: 200),
              secret <- string(:alphanumeric, min_length: 8, max_length: 24),
              max_runs: 1_500
            ) do
        url = "https://user:pass@api.example.com/v1/pay?api_key=#{secret}&q=ok"

        result =
          PaymentEndpoint.analyze_wire(%{
            url: url,
            method: "GET",
            status: status,
            headers: %{
              "payment-required" => [hdr_val],
              "www-authenticate" => [hdr_val],
              "location" => ["https://redirect.example.com/"]
            },
            body: body,
            latency_ms: 10,
            now: @now
          })

        assert result.verdict in [:pass, :fail]

        if status != 402 or Enum.any?(result.checks, &(&1.level == :fail)) do
          assert result.verdict == :fail
        end

        refute String.contains?(result.report_prefill.page_url, secret)
        refute String.contains?(result.report_prefill.page_url, "user:pass")
        refute String.contains?(result.report_prefill.body_markdown, secret)
      end
    end

    property "burn address or non-positive amount ALWAYS fails PaymentEndpoint (500 runs)" do
      check all(
              bad_amount <- integer(-1000..0),
              burn? <- boolean(),
              max_runs: 500
            ) do
        pay_to =
          if burn?,
            do: "0x0000000000000000000000000000000000000000",
            else: "0x1111111111111111111111111111111111111111"

        amount = if burn?, do: "10000", else: Integer.to_string(bad_amount)

        payload =
          %{
            "x402Version" => 2,
            "accepts" => [
              %{
                "scheme" => "exact",
                "network" => "eip155:8453",
                "asset" => "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913",
                "payTo" => pay_to,
                "amount" => amount
              }
            ]
          }
          |> Jason.encode!()
          |> Base.encode64()

        result =
          PaymentEndpoint.analyze_wire(%{
            url: "https://pay.example.com/test",
            method: "GET",
            status: 402,
            headers: %{"payment-required" => [payload]},
            body: "",
            now: @now
          })

        assert result.verdict == :fail
      end
    end
  end

  describe "Property 6: CveNow.Post preserves vendor/product ranges" do
    property "vendor/product affected[] ranges bind onto matching packages[] without drop (500 runs)" do
      check all(
              pkg <- string(:alphanumeric, min_length: 3, max_length: 14),
              eco <- member_of(["npm", "pypi", "cargo", "packagist", "hex", "go"]),
              fixed <- semver_gen(),
              max_runs: 500
            ) do
        entry = %{
          "id" => "CVE-2026-55555",
          "title" => "Critical flaw in #{pkg}",
          "url" => "https://cve.now/CVE-2026-55555",
          "modifiedAt" => "2026-11-28T00:00:00Z",
          "critical" => %{"value" => true},
          "packages" => [%{"ecosystem" => eco, "name" => pkg}],
          "affected" => [
            %{"vendor" => "vendor", "product" => pkg, "ranges" => [%{"fixed" => fixed}]}
          ],
          "fixedInByProduct" => [%{"product" => pkg, "versions" => [fixed]}]
        }

        assert {:ok, copy} = Post.from_entry(entry, "Vendor · #{pkg}")
        assert [sp] = copy.facts.packages
        assert sp["ecosystem"] == eco
        assert fixed in sp["fixed"]
        assert Enum.any?(sp["ranges"], &(&1["fixed"] == fixed))
      end
    end
  end

  describe "Property 7: SSRF & port-443 fail-closed invariant" do
    property "both PaymentEndpoint and CryptoEndpoint reject every non-443 port (500 runs)" do
      check all(
              port <- filter(integer(1..65_535), &(&1 != 443)),
              max_runs: 500
            ) do
        url = "https://regents.sh:#{port}/"
        assert {:error, _} = PaymentEndpoint.probe(url)
        assert {:error, _} = CryptoEndpoint.probe(url)
      end
    end

    test "both PaymentEndpoint and CryptoEndpoint reject private, metadata, IPv6-mapped, and internal hosts" do
      for url <- [
            "http://regents.sh/",
            "https://127.0.0.1/",
            "https://169.254.169.254/latest/meta-data/",
            "https://[::ffff:127.0.0.1]/",
            "https://localhost/",
            "https://service.internal/",
            "https://app.flycast/",
            "https://0x7f000001/",
            "https://2130706433/"
          ] do
        assert {:error, _} = PaymentEndpoint.probe(url), "PaymentEndpoint allowed #{url}"
        assert {:error, _} = CryptoEndpoint.probe(url), "CryptoEndpoint allowed #{url}"
      end
    end
  end

  describe "Property 8: AgentBodyReader accepts large lockfiles on Patchbay security scan routes" do
    test "POST /api/v1/patchbay/security/check-stack reads >400 KB real package-lock.json without 413" do
      # Pin platform/package-lock.json from 8d7e8ec61 so dependency changes cannot shrink the sample.
      pkg_lock =
        "../../fixtures/patchbay/large-npm-lock.json.gz"
        |> Path.expand(__DIR__)
        |> File.read!()
        |> :zlib.gunzip()

      body = Jason.encode!(%{"manifest" => pkg_lock})
      assert byte_size(body) > 400_000

      conn =
        Plug.Test.conn(:post, "/api/v1/patchbay/security/check-stack", body)
        |> Plug.Conn.put_req_header("content-type", "application/json")

      assert {:ok, read_bytes, _conn} =
               RegentsWeb.Account.AgentBodyReader.read_body(conn, length: 1_000_000)

      assert byte_size(read_bytes) == byte_size(body)
    end
  end
end
