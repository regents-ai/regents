defmodule RegentsWeb.Siwa.BreakUiFixesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias RegentsWeb.Siwa.{BreakUiFixtures, ConsoleLive}

  setup do
    prev = Application.get_env(:regents, :local_showcase)
    Application.put_env(:regents, :local_showcase, true)
    on_exit(fn -> Application.put_env(:regents, :local_showcase, prev) end)
    :ok
  end

  describe "ConsoleLive /break-ui regression & crash guards" do
    test "renders Overview worst-case without plural/zero/HelloCard bugs and handles zero includedAgents & nil maxAgents safely" do
      account = BreakUiFixtures.dev_account(:worst)

      company = %{
        "customer" => %{
          "id" => "cust-edge",
          "name" => "Edge Co",
          "kind" => "paid",
          "capCents" => 0,
          "createdAt" => nil
        },
        "usage" => %{
          "periodStartsAt" => "not-a-date",
          "periodEndsAt" => nil,
          "activeAgents" => 1,
          "includedAgents" => 0,
          "feeCents" => nil,
          "capCents" => 0,
          "maxAgents" => nil
        },
        "billing" => %{"configured" => true, "subscriptionStatus" => "active"}
      }

      html =
        render_component(ConsoleLive,
          id: "siwa-edge",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_overview,
          site_id: nil,
          break_ui_mode: :demo,
          owner: {account.id, :siwa_overview, nil},
          company: BreakUiFixtures.read_ready(account.id, company)
        )

      assert html =~ "Cap active"
      assert html =~ "$0.00"
    end

    test "renders Overview worst-case fixture with fixed plurals, hidden 0 reqs, titles, and clean Hello Card fallback" do
      account = BreakUiFixtures.dev_account(:worst)

      html =
        render_component(ConsoleLive,
          id: "siwa-overview-worst",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_overview,
          site_id: nil,
          break_ui_mode: :worst
        )

      assert html =~ "1 req"
      refute html =~ ~r/\b1 reqs\b/
      refute html =~ "· 0 reqs"
      refute html =~ "Card · regents.sh ()"
      assert html =~ "Card · regents.sh"

      assert html =~
               ~s(title="0x9f8e7d6c9f8e7d6c9f8e7d6c9f8e7d6c9f8e7d6c9f8e7d6c9f8e7d6c9f8e7d6c")
    end

    test "renders Site Detail worst-case with bounded stacked bars, errorCode outcomes, formatted counts, maxlengths, and https-only profileUrl" do
      account = BreakUiFixtures.dev_account(:worst)
      site_id = "00000000-0000-4000-8000-000000000001"

      html =
        render_component(ConsoleLive,
          id: "siwa-site-worst",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_site,
          site_id: site_id,
          break_ui_mode: :worst
        )

      # #4: stacked chart bars never exceed 100% total (1,000,000 verified + 1 refused => 94% + 6%)
      assert html =~ ~s(data-days="90")
      assert html =~ ~s(data-verified-pct="94")
      assert html =~ ~s(data-refused-pct="6")
      refute html =~ ~s(data-verified-pct="100" data-refused-pct="6")

      # #5: empty reason does not render orphaned middot before Added
      refute html =~ "> · </span>Added"

      # #7: agent_blocked and site_policy_* map to Blocked / Policy outcomes & warning badges
      assert html =~ ~s(data-outcome="blocked")
      assert html =~ "403 Blocked"
      assert html =~ ~s(data-outcome="policy_refused")
      assert html =~ "403 Policy"

      # #9: formatted counts and singular/plural copy
      assert html =~ "12,840 ms"
      refute html =~ "12840 ms"
      assert html =~ "1,284 linked agents"
      refute html =~ "1284 linked agents"
      assert html =~ "1 unique agent"
      refute html =~ ~r/\b1 unique agents\b/
      refute html =~ "Card · regents.sh ()"

      # #12: backend-matched maxlength attributes
      assert html =~ ~s(maxlength="100")
      assert html =~ ~s(maxlength="128")
      assert html =~ ~s(maxlength="200")
    end

    test "blocks non-https ERC-8004 profileUrl and survives empty origins & nil createdAt" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"

      detail = %{
        site: %{
          "id" => site_id,
          "name" => "Empty Origins Sandbox",
          "audience" => "empty-origins",
          "environment" => "sandbox",
          "origins" => [],
          "originProof" => nil,
          "policies" => %{},
          "createdAt" => nil
        },
        keys: [],
        blocked: [],
        events: [],
        site_agents: [
          %{
            "id" => "ag-js-url",
            "subject" => "eip155:8453:0x1111111111111111111111111111111111111111",
            "firstSeenAt" => nil,
            "lastSeenAt" => nil,
            "verifiedRequests" => 1,
            "refusedRequests" => 0,
            "effectivePolicy" => "ecc_only",
            "pqKeyId" => nil,
            "agentBook" => %{"humanId" => "0xabc", "agentCount" => 1},
            "erc8004" => %{"agentId" => "42", "profileUrl" => "javascript:alert(1)"},
            "helloCard" => %{"pairedOn" => "regents.sh", "name" => nil, "person" => nil}
          }
        ],
        stats: nil
      }

      html =
        render_component(ConsoleLive,
          id: "siwa-site-edge",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_site,
          site_id: site_id,
          break_ui_mode: :demo,
          owner: {account.id, :siwa_site, site_id},
          company: BreakUiFixtures.read_ready(account.id, BreakUiFixtures.company_payload(:one)),
          site: BreakUiFixtures.read_ready({account.id, site_id}, detail),
          selected_agent: "eip155:8453:0x1111111111111111111111111111111111111111"
        )

      refute html =~ "javascript:alert(1)"
      assert html =~ "1 linked agent)"
      refute html =~ "1 linked agents)"
      assert html =~ "your-site.example"
      assert html =~ "http://localhost:4000/"
    end
  end
end
