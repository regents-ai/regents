defmodule RegentsWeb.Siwa.BreakUiFixtures do
  @moduledoc """
  Dev-only `/break-ui` worst-case, empty, single-item, and 1,000-row fixtures
  for SIWA Console pages (`/siwa/console`, `/siwa/sites`, `/siwa/sites/:site_id`,
  `/siwa/billing`, `/siwa/settings`).

  Strictly gated behind `RegentsWeb.Showcase.BreakUi.enabled?()` (`config/dev.exs`).
  Never modifies component markup or CSS — feeds realistic, schema-backed values
  directly into `RegentsWeb.Siwa.ConsoleLive` data assigns.
  """

  alias RegentsWeb.Read
  alias RegentsWeb.Showcase.BreakUi

  @site_id "00000000-0000-4000-8000-000000000001"
  @site_practice_id "00000000-0000-4000-8000-000000000002"
  @site_unverified_id "00000000-0000-4000-8000-000000000003"
  @pq_key_id "mldsa65:" <> String.duplicate("a1b2c3d4", 8)
  @wallet_a "0x1111111111111111111111111111111111111111"
  @wallet_b "0x2222222222222222222222222222222222222222"
  @wallet_c "0x3333333333333333333333333333333333333333"
  @wallet_d "0x4444444444444444444444444444444444444444"

  @spec active?(:demo | :worst | :empty | :one | :huge | nil) :: boolean()
  def active?(mode), do: BreakUi.enabled?() and mode in [:worst, :empty, :one, :huge]

  @spec dev_account(:worst | :empty | :one | :huge) :: map()
  def dev_account(:worst) do
    cat = BreakUi.catalog()

    %{
      id: "break-ui-account",
      display_name: "#{cat.long_name} · #{cat.rtl_name} · #{cat.xss_literal}",
      username: cat.long_handle,
      ens_name: "aleksandra-wisniewska-kowalczyk.northwind-holdings.eth",
      wallet_address: @wallet_a,
      wallet_addresses: [@wallet_a]
    }
  end

  def dev_account(:one) do
    %{
      id: "break-ui-account",
      display_name: "J",
      username: "@a",
      ens_name: nil,
      wallet_address: @wallet_a,
      wallet_addresses: [@wallet_a]
    }
  end

  def dev_account(_mode) do
    %{
      id: "break-ui-account",
      display_name: "Northwind Ops",
      username: "@northwind",
      ens_name: "ops.northwind.eth",
      wallet_address: @wallet_a,
      wallet_addresses: [@wallet_a]
    }
  end

  @spec company_payload(:worst | :empty | :one | :huge) :: map()
  def company_payload(:empty) do
    %{
      "customer" => %{
        "id" => "cust-empty",
        "name" => "Northwind Labs",
        "kind" => "paid",
        "capCents" => nil,
        "createdAt" => "2026-12-01T00:00:00Z",
        "updatedAt" => "2026-12-01T00:00:00Z"
      },
      "usage" => nil,
      "billing" => %{
        "configured" => true,
        "subscriptionStatus" => "active"
      }
    }
  end

  def company_payload(:one) do
    %{
      "customer" => %{
        "id" => "cust-one",
        "name" => "J",
        "kind" => "paid",
        "capCents" => 0,
        "createdAt" => "2026-12-01T00:00:00Z",
        "updatedAt" => "2026-12-01T00:00:00Z"
      },
      "usage" => %{
        "periodStartsAt" => "2026-12-01T00:00:00Z",
        "periodEndsAt" => "2027-01-01T00:00:00Z",
        "activeAgents" => 1,
        "includedAgents" => 500,
        "feeCents" => Decimal.new("0.0"),
        "capCents" => 0,
        "maxAgents" => 500
      },
      "billing" => %{
        "configured" => true,
        "subscriptionStatus" => "active"
      }
    }
  end

  def company_payload(:worst) do
    cat = BreakUi.catalog()
    # Schema limit: Customer.name max 100 codepoints
    name =
      String.slice(
        "#{cat.german_compound} · #{cat.vietnamese_name} · #{cat.rtl_name} · #{cat.xss_literal}",
        0,
        100
      )

    %{
      "customer" => %{
        "id" => "cust-worst",
        "name" => name,
        "kind" => "paid",
        "capCents" => 2_147_483_647,
        "createdAt" => "1970-01-01T00:00:00Z",
        "updatedAt" => "2027-03-15T14:30:00Z"
      },
      "usage" => %{
        "periodStartsAt" => "2026-12-15T00:00:00Z",
        "periodEndsAt" => "2027-01-15T00:00:00Z",
        "activeAgents" => 1_000_000,
        "includedAgents" => 500,
        # Exact tenth-of-a-cent fee: 999,500 * 4.9 = 4,897,550.0 cents ($48,975.50)
        # Use 1,234,567,890.5 cents ($12,345,678.905) to test 3-decimal tabular formatting + width
        "feeCents" => Decimal.new("1234567890.5"),
        "capCents" => 2_147_483_647,
        "maxAgents" => 438_262_468
      },
      "billing" => %{
        "configured" => true,
        "subscriptionStatus" => "past_due"
      }
    }
  end

  def company_payload(:huge) do
    %{
      "customer" => %{
        "id" => "cust-huge",
        "name" => "Northwind Scale Fleet",
        "kind" => "paid",
        "capCents" => 500_000,
        "createdAt" => "2026-01-01T00:00:00Z",
        "updatedAt" => "2026-12-10T00:00:00Z"
      },
      "usage" => %{
        "periodStartsAt" => "2026-12-01T00:00:00Z",
        "periodEndsAt" => "2027-01-01T00:00:00Z",
        "activeAgents" => 1_000,
        "includedAgents" => 500,
        "feeCents" => Decimal.new("2450.0"),
        "capCents" => 500_000,
        "maxAgents" => 102_540
      },
      "billing" => %{
        "configured" => true,
        "subscriptionStatus" => "active"
      }
    }
  end

  @spec overview_agents(:worst | :empty | :one | :huge) :: [map()]
  def overview_agents(:empty), do: []

  def overview_agents(:one) do
    [
      %{
        subject: "eip155:8453:#{@wallet_a}",
        chain: "base",
        chain_name: "Base",
        address: @wallet_a,
        at: ~U[2026-12-10 14:22:00Z],
        site: "J",
        last_seen_at: "2026-12-10T14:22:00Z",
        verified_requests: 1,
        effective_policy: "hybrid_both",
        agent_book: %{
          "humanId" => "0x9999999999999999999999999999999999999999",
          "agentCount" => 1
        },
        erc8004: %{"agentId" => "1", "profileUrl" => "https://base.example/agents/1"},
        hello_card: %{"pairedOn" => "regents.sh", "name" => "J", "person" => "@a"}
      }
    ]
  end

  def overview_agents(:worst) do
    cat = BreakUi.catalog()
    long_site = String.slice("#{cat.german_compound}-#{cat.long_name}", 0, 100)

    long_card_name =
      String.slice(
        "#{cat.german_compound} · #{cat.vietnamese_name} · #{cat.cjk_name} · #{cat.rtl_name} · #{cat.zwj_name} · #{cat.xss_literal}",
        0,
        200
      )

    long_paired_on =
      String.slice(
        "sub.department.region.northwind-industries-holdings.example.com/agents",
        0,
        80
      )

    [
      %{
        subject: "eip155:8453:#{@wallet_a}",
        chain: "base",
        chain_name: "Base",
        address: @wallet_a,
        at: ~U[1970-01-01 00:00:00Z],
        site: long_site,
        last_seen_at: "2027-03-15T14:30:00Z",
        verified_requests: 1_000_000,
        effective_policy: "pq_only",
        agent_book: %{
          "humanId" => "0x" <> String.duplicate("9f8e7d6c", 8),
          "agentCount" => 1_284
        },
        erc8004: %{
          "agentId" =>
            "eip155:8453:0x8004A169FB4a3325136EB29fA0ceB6D2e539a432:999999999999999999",
          "profileUrl" => cat.long_url
        },
        hello_card: %{
          "pairedOn" => long_paired_on,
          "name" => long_card_name,
          "person" => cat.long_email
        }
      },
      # Zero verified_requests (tests `:if={0}` truthiness in Elixir) + nil site + nil Hello Card name
      %{
        subject: "eip155:1:#{@wallet_b}",
        chain: "ethereum",
        chain_name: "Ethereum",
        address: @wallet_b,
        at: ~U[2026-12-10 08:00:00Z],
        site: nil,
        last_seen_at: "2026-12-10T08:00:00Z",
        verified_requests: 0,
        effective_policy: "hybrid_both",
        agent_book: nil,
        erc8004: nil,
        hello_card: %{"pairedOn" => "regents.sh", "name" => nil, "person" => nil}
      },
      # Single request (tests `"1 reqs"` pluralization)
      %{
        subject: "eip155:8453:#{@wallet_c}",
        chain: "base",
        chain_name: "Base",
        address: @wallet_c,
        at: ~U[2026-12-11 01:00:00Z],
        site: cat.rtl_name,
        last_seen_at: "2026-12-11T01:00:00Z",
        verified_requests: 1,
        effective_policy: "ecc_only",
        agent_book: %{"humanId" => "0x1234567890abcdef1234567890abcdef", "agentCount" => 1},
        erc8004: nil,
        hello_card: nil
      }
    ]
  end

  def overview_agents(:huge) do
    Enum.map(1..1_000, fn idx ->
      addr = "0x" <> String.pad_leading(Integer.to_string(idx, 16), 40, "0")

      %{
        subject: "eip155:8453:#{addr}",
        chain: "base",
        chain_name: "Base",
        address: addr,
        at: DateTime.add(~U[2026-12-11 00:00:00Z], -idx * 60, :second),
        site: "Production Gateway #{rem(idx, 5) + 1}",
        last_seen_at: "2026-12-11T00:00:00Z",
        verified_requests: idx * 3,
        effective_policy: if(rem(idx, 2) == 0, do: "hybrid_both", else: "ecc_only"),
        agent_book: nil,
        erc8004: nil,
        hello_card: nil
      }
    end)
  end

  @spec sites_payload(:worst | :empty | :one | :huge) :: [map()]
  def sites_payload(:empty), do: []
  def sites_payload(:one), do: [site_record(:one, @site_id)]

  def sites_payload(:worst) do
    [
      site_record(:worst, @site_id),
      site_record(:worst_practice, @site_practice_id),
      site_record(:worst_unverified, @site_unverified_id)
    ]
  end

  def sites_payload(:huge) do
    Enum.map(1..1_000, fn idx ->
      id =
        if idx == 1,
          do: @site_id,
          else: "00000000-0000-4000-8000-#{String.pad_leading(Integer.to_string(idx), 12, "0")}"

      %{
        "id" => id,
        "name" => "Agent Gateway #{idx}",
        "audience" => "agent-gateway-#{idx}",
        "environment" => if(rem(idx, 4) == 0, do: "sandbox", else: "production"),
        "origins" => ["https://gateway-#{idx}.northwind.example"],
        "originProof" =>
          if rem(idx, 4) == 0 do
            nil
          else
            %{
              "state" => if(rem(idx, 3) == 0, do: "unverified", else: "verified"),
              "verifiedOrigins" =>
                if(rem(idx, 3) == 0, do: [], else: ["https://gateway-#{idx}.northwind.example"])
            }
          end,
        "createdAt" => "2026-12-01T00:00:00Z"
      }
    end)
  end

  @spec site_detail_payload(:worst | :empty | :one | :huge, String.t() | nil) :: map()
  def site_detail_payload(:empty, _site_id) do
    %{
      site: site_record(:one, @site_id),
      keys: [],
      blocked: [],
      events: [],
      site_agents: [],
      stats: %{
        "days" => 30,
        "totals" => %{
          "verifiedRequests" => 0,
          "refusedRequests" => 0,
          "policyRefusals" => 0,
          "blockedRefusals" => 0,
          "distinctAgents" => 0,
          "peakDailyAgents" => 0
        },
        "series" => []
      }
    }
  end

  def site_detail_payload(:one, _site_id) do
    %{
      site: site_record(:one, @site_id),
      keys: [
        %{
          "id" => "key-1",
          "prefix" => "siwa_sk_live_0001",
          "createdAt" => "2026-12-10T00:00:00Z",
          "revokedAt" => nil
        }
      ],
      blocked: [
        %{
          "id" => "blk-1",
          "kind" => "subject",
          "value" => "eip155:8453:#{@wallet_d}",
          "reason" => "Test block",
          "createdAt" => "2026-12-10T00:00:00Z"
        }
      ],
      events: [
        %{
          "id" => "ev-1",
          "outcome" => "verified",
          "httpStatus" => 200,
          "errorCode" => nil,
          "method" => "GET",
          "path" => "/api/v1/me",
          "authority" => "a.example",
          "subject" => "eip155:8453:#{@wallet_a}",
          "effectivePolicy" => "hybrid_both",
          "hasAgentBook" => true,
          "hasErc8004" => true,
          "agentBookHumanId" => "0x9999999999999999999999999999999999999999",
          "erc8004AgentId" => "1",
          "helloCard" => %{"pairedOn" => "regents.sh", "name" => "J", "person" => "@a"},
          "latencyMs" => 12,
          "recordedAt" => "2026-12-10T14:22:00Z"
        }
      ],
      site_agents: [
        %{
          "id" => "ag-1",
          "subject" => "eip155:8453:#{@wallet_a}",
          "firstSeenAt" => "2026-12-10T14:00:00Z",
          "lastSeenAt" => "2026-12-10T14:22:00Z",
          "verifiedRequests" => 1,
          "refusedRequests" => 0,
          "effectivePolicy" => "hybrid_both",
          "pqKeyId" => @pq_key_id,
          "agentBook" => %{
            "humanId" => "0x9999999999999999999999999999999999999999",
            "agentCount" => 1
          },
          "erc8004" => %{"agentId" => "1", "profileUrl" => "https://base.example/agents/1"},
          "helloCard" => %{"pairedOn" => "regents.sh", "name" => "J", "person" => "@a"}
        }
      ],
      stats: %{
        "days" => 30,
        "totals" => %{
          "verifiedRequests" => 1,
          "refusedRequests" => 0,
          "policyRefusals" => 0,
          "blockedRefusals" => 0,
          "distinctAgents" => 1,
          "peakDailyAgents" => 1
        },
        "series" => [
          %{
            "day" => "2026-12-10",
            "verifiedRequests" => 1,
            "refusedRequests" => 0,
            "uniqueAgents" => 1
          }
        ]
      }
    }
  end

  def site_detail_payload(:worst, site_id) do
    cat = BreakUi.catalog()

    site =
      case site_id do
        @site_practice_id -> site_record(:worst_practice, @site_practice_id)
        @site_unverified_id -> site_record(:worst_unverified, @site_unverified_id)
        _other -> site_record(:worst, @site_id)
      end

    long_card_name =
      String.slice(
        "#{cat.german_compound} · #{cat.vietnamese_name} · #{cat.cjk_name} · #{cat.rtl_name} · #{cat.zwj_name} · #{cat.xss_literal}",
        0,
        200
      )

    long_reason =
      String.slice(
        "#{cat.xss_literal} #{cat.long_url} #{cat.german_compound} #{cat.long_email}",
        0,
        200
      )

    long_path =
      String.slice(
        "/api/v1/workspaces/northwind-industries-holdings/projects/q3-enterprise-launch-very-long-unbreakable-path-segment-9f8e7d6c5b4a/artifacts/Benachrichtigungseinstellungen/verify/extremely-long-segment-12345678901234567890123456789012345678901234567890",
        0,
        256
      )

    %{
      site: site,
      keys: [
        %{
          "id" => "key-active-1",
          "prefix" => "siwa_sk_live_9f8e7d6c5b4a",
          "createdAt" => "2026-12-10T10:00:00Z",
          "revokedAt" => nil
        },
        %{
          "id" => "key-revoked-1",
          "prefix" => "siwa_sk_live_000011112222",
          "createdAt" => "1970-01-01T00:00:00Z",
          "revokedAt" => "2027-03-15T14:30:00Z"
        }
      ],
      blocked: [
        %{
          "id" => "blk-long",
          "kind" => "human",
          "value" => "0x" <> String.duplicate("deadbeef", 15),
          "reason" => long_reason,
          "createdAt" => "2026-12-10T12:00:00Z"
        },
        # Empty-string reason tests `:if={entry["reason"]}` orphaned middot bug!
        %{
          "id" => "blk-empty-reason",
          "kind" => "subject",
          "value" => "eip155:8453:#{@wallet_d}",
          "reason" => "",
          "createdAt" => "1970-01-01T00:00:00Z"
        }
      ],
      events: [
        # Verified with every long badge + 256B unbreakable path + huge latency
        %{
          "id" => "ev-worst-1",
          "outcome" => "verified",
          "httpStatus" => 200,
          "errorCode" => nil,
          "method" => "POST",
          "path" => long_path,
          "authority" =>
            "agents-api-gateway-west-2.sub.department.northwind-industries-holdings.example.com",
          "subject" => "eip155:8453:#{@wallet_a}",
          "effectivePolicy" => "pq_only",
          "hasAgentBook" => true,
          "hasErc8004" => true,
          "agentBookHumanId" => "0x" <> String.duplicate("9f8e7d6c", 8),
          "erc8004AgentId" =>
            "eip155:8453:0x8004A169FB4a3325136EB29fA0ceB6D2e539a432:999999999999999999",
          "helloCard" => %{
            "pairedOn" => "sub.department.region.northwind-industries-holdings.example.com",
            "name" => long_card_name,
            "person" => cat.long_email
          },
          "latencyMs" => 12_840,
          "recordedAt" => "2026-12-10T23:59:59Z"
        },
        # Real backend contract: outcome is ONLY "refused", even for blocked agents!
        %{
          "id" => "ev-worst-2",
          "outcome" => "refused",
          "httpStatus" => 403,
          "errorCode" => "agent_blocked",
          "method" => "DELETE",
          "path" => "/api/v1/accounts/delete",
          "authority" => "api.northwind.example",
          "subject" => "eip155:8453:#{@wallet_b}",
          "effectivePolicy" => "hybrid_both",
          "hasAgentBook" => true,
          "hasErc8004" => false,
          "agentBookHumanId" => "0x" <> String.duplicate("abcd1234", 8),
          "erc8004AgentId" => nil,
          # Optional Hello Card name == nil -> exposes `Card · regents.sh ()`
          "helloCard" => %{"pairedOn" => "regents.sh", "name" => nil, "person" => nil},
          "latencyMs" => 0,
          "recordedAt" => "2026-12-10T22:15:04Z"
        },
        # Unauthenticated refusal + 80-char error code
        %{
          "id" => "ev-worst-3",
          "outcome" => "refused",
          "httpStatus" => 403,
          "errorCode" =>
            "site_policy_world_agentbook_human_grouping_verification_required_strict_mode_v3",
          "method" => "GET",
          "path" => "/api/v1/private",
          "authority" => "api.northwind.example",
          "subject" => nil,
          "effectivePolicy" => "ecc_only",
          "hasAgentBook" => false,
          "hasErc8004" => false,
          "agentBookHumanId" => nil,
          "erc8004AgentId" => nil,
          "helloCard" => nil,
          "latencyMs" => 4,
          "recordedAt" => "1970-01-01T00:00:00Z"
        }
      ],
      site_agents: [
        %{
          "id" => "ag-worst-1",
          "subject" => "eip155:8453:#{@wallet_a}",
          "firstSeenAt" => "1970-01-01T00:00:00Z",
          "lastSeenAt" => "2027-03-15T14:30:00Z",
          "verifiedRequests" => 1_000_000,
          "refusedRequests" => 1_284,
          "effectivePolicy" => "pq_only",
          "pqKeyId" => @pq_key_id,
          "agentBook" => %{
            "humanId" => "0x" <> String.duplicate("9f8e7d6c", 8),
            "agentCount" => 1_284
          },
          "erc8004" => %{
            "agentId" =>
              "eip155:8453:0x8004A169FB4a3325136EB29fA0ceB6D2e539a432:999999999999999999",
            "profileUrl" => cat.long_url
          },
          "helloCard" => %{
            "pairedOn" => "sub.department.region.northwind-industries-holdings.example.com",
            "name" => long_card_name,
            "person" => cat.long_email
          }
        },
        %{
          "id" => "ag-worst-2",
          "subject" => "eip155:1:#{@wallet_b}",
          "firstSeenAt" => "2026-12-09T10:00:00Z",
          "lastSeenAt" => "2026-12-10T10:00:00Z",
          "verifiedRequests" => 1,
          "refusedRequests" => 1,
          "effectivePolicy" => "hybrid_both",
          "pqKeyId" => nil,
          "agentBook" => %{"humanId" => "0x1234567890abcdef1234567890abcdef", "agentCount" => 1},
          "erc8004" => nil,
          "helloCard" => %{"pairedOn" => "regents.sh", "name" => nil, "person" => nil}
        },
        # Missing timestamps verify no orphaned "→" or "last " copy renders
        %{
          "id" => "ag-worst-3",
          "subject" => "eip155:8453:#{@wallet_c}",
          "firstSeenAt" => nil,
          "lastSeenAt" => nil,
          "verifiedRequests" => 0,
          "refusedRequests" => 1,
          "effectivePolicy" => "ecc_only",
          "pqKeyId" => nil,
          "agentBook" => nil,
          "erc8004" => nil,
          "helloCard" => nil
        }
      ],
      stats: worst_stats(90)
    }
  end

  def site_detail_payload(:huge, _site_id) do
    agents =
      Enum.map(1..1_000, fn idx ->
        addr = "0x" <> String.pad_leading(Integer.to_string(idx, 16), 40, "0")

        %{
          "id" => "ag-huge-#{idx}",
          "subject" => "eip155:8453:#{addr}",
          "firstSeenAt" => "2026-11-01T00:00:00Z",
          "lastSeenAt" => "2026-12-10T23:00:00Z",
          "verifiedRequests" => idx * 17,
          "refusedRequests" => rem(idx, 5),
          "effectivePolicy" => if(rem(idx, 3) == 0, do: "hybrid_both", else: "ecc_only"),
          "pqKeyId" => if(rem(idx, 3) == 0, do: @pq_key_id, else: nil),
          "agentBook" => nil,
          "erc8004" => nil,
          "helloCard" => nil
        }
      end)

    %{
      site: site_record(:one, @site_id),
      keys:
        Enum.map(1..5, fn i ->
          %{
            "id" => "key-#{i}",
            "prefix" => "siwa_sk_live_000#{i}abcd",
            "createdAt" => "2026-12-0#{i}T00:00:00Z",
            "revokedAt" => nil
          }
        end),
      blocked: [],
      events: [],
      site_agents: agents,
      stats: worst_stats(90)
    }
  end

  @spec invoices_payload(:worst | :empty | :one | :huge) :: [map()]
  def invoices_payload(:empty), do: []

  def invoices_payload(:one) do
    [
      %{
        id: "in_one",
        at: ~U[2026-12-01 00:00:00Z],
        agents: 1,
        total: 0,
        url: "https://invoice.stripe.com/i/acct_1/one"
      }
    ]
  end

  def invoices_payload(:worst) do
    [
      %{
        id: "in_worst_big",
        at: ~U[2027-03-15 14:30:00Z],
        agents: 1_000_000,
        total: 1_234_567_890,
        url: "https://invoice.stripe.com/i/acct_1/worst_big"
      },
      %{
        id: "in_worst_no_url",
        at: ~U[1970-01-01 00:00:00Z],
        agents: 1,
        total: 0,
        url: nil
      }
    ]
  end

  def invoices_payload(:huge) do
    Enum.map(1..1_000, fn idx ->
      %{
        id: "in_huge_#{idx}",
        at: DateTime.add(~U[2026-12-01 00:00:00Z], -idx * 86_400, :second),
        agents: 500 + idx * 10,
        total: idx * 49,
        url: "https://invoice.stripe.com/i/acct_1/huge_#{idx}"
      }
    end)
  end

  @spec read_ready(term(), term()) :: Read.t()
  def read_ready(owner, value) do
    state = if value in [nil, [], %{}], do: :empty, else: :ready
    %Read{state: state, owner: owner, value: value, read_at: DateTime.utc_now(), generation: 1}
  end

  @spec site_stats(30 | 90) :: map()
  def site_stats(days), do: worst_stats(days)

  defp site_record(:one, id) do
    %{
      "id" => id,
      "name" => "J",
      "audience" => "j",
      "environment" => "production",
      "origins" => ["https://a.example"],
      "originProof" => %{
        "state" => "verified",
        "token" => "siwa-site-verify=one-token-1234",
        "fileUrls" => ["https://a.example/.well-known/siwa-site.txt"],
        "verifiedOrigins" => ["https://a.example"],
        "pendingOrigins" => [],
        "results" => %{
          "https://a.example" => %{
            "state" => "verified",
            "checkedAt" => "2026-12-10T00:00:00Z",
            "verifiedAt" => "2026-12-10T00:00:00Z"
          }
        },
        "checkedAt" => "2026-12-10T00:00:00Z",
        "verifiedAt" => "2026-12-10T00:00:00Z",
        "failureReason" => nil,
        "failedOrigin" => nil
      },
      "policies" => %{
        "requirePqHybrid" => true,
        "requireAgentBook" => false,
        "requireErc8004" => false
      },
      "createdAt" => "2026-12-01T00:00:00Z"
    }
  end

  defp site_record(:worst, id) do
    cat = BreakUi.catalog()

    name =
      String.slice(
        "#{cat.german_compound} — #{cat.vietnamese_name} — #{cat.rtl_name} — #{cat.xss_literal}",
        0,
        100
      )

    # Real schema allows up to 10 origins
    origins = [
      "https://agents-api-gateway-west-2.sub.department.northwind-industries-holdings.example.com:8443",
      "https://eu-central-1.platform-infrastructure.northwind-industries-holdings.example.com",
      "https://ap-northeast-1.agents.northwind-industries-holdings.example.com",
      "https://staging-04.agents.northwind.example",
      "https://staging-05.agents.northwind.example",
      "https://staging-06.agents.northwind.example",
      "https://staging-07.agents.northwind.example",
      "https://staging-08.agents.northwind.example",
      "https://staging-09.agents.northwind.example",
      "https://staging-10.agents.northwind.example"
    ]

    %{
      "id" => id,
      "name" => name,
      "audience" => "northwind-enterprise-agent-auth-gateway-prod-v01",
      "environment" => "production",
      "origins" => origins,
      "originProof" => %{
        "state" => "unverified",
        "token" => "siwa-site-verify=" <> String.duplicate("9f8e7d6c", 8),
        "fileUrls" => Enum.map(origins, &"#{&1}/.well-known/siwa-site.txt"),
        "verifiedOrigins" => Enum.take(origins, 4),
        "pendingOrigins" => Enum.drop(origins, 4),
        "results" => %{
          Enum.at(origins, 0) => %{
            "state" => "verified",
            "checkedAt" => "2026-12-10T23:55:00Z",
            "verifiedAt" => "2026-12-01T00:00:00Z"
          },
          Enum.at(origins, 4) => %{
            "state" => "failed",
            "checkedAt" => "2026-12-10T23:55:00Z",
            "failureReason" => "wrong_token"
          },
          Enum.at(origins, 5) => %{
            "state" => "failed",
            "checkedAt" => "2026-12-10T23:55:00Z",
            "failureReason" => "not_found"
          }
        },
        "checkedAt" => "2026-12-10T23:55:00Z",
        "verifiedAt" => "2026-12-01T00:00:00Z",
        "failureReason" => "wrong_token",
        "failedOrigin" => Enum.at(origins, 4)
      },
      "policies" => %{
        "requirePqHybrid" => true,
        "requireAgentBook" => true,
        "requireErc8004" => false
      },
      "createdAt" => "1970-01-01T00:00:00Z"
    }
  end

  defp site_record(:worst_practice, id) do
    cat = BreakUi.catalog()

    %{
      "id" => id,
      "name" => String.slice("Practice · #{cat.long_name} · #{cat.cjk_name}", 0, 100),
      "audience" => "practice-northwind-local-development-gateway-01",
      "environment" => "sandbox",
      "origins" => ["http://localhost:4000"],
      "originProof" => nil,
      "policies" => %{
        "requirePqHybrid" => false,
        "requireAgentBook" => false,
        "requireErc8004" => false
      },
      "createdAt" => "2026-12-10T00:00:00Z"
    }
  end

  defp site_record(:worst_unverified, id) do
    %{
      "id" => id,
      "name" => "Unverified Production Edge",
      "audience" => "unverified-prod-edge",
      "environment" => "production",
      "origins" => ["https://edge.northwind.example"],
      "originProof" => %{
        "state" => "unverified",
        "verifiedOrigins" => []
      },
      "policies" => %{},
      "createdAt" => "2026-12-10T00:00:00Z"
    }
  end

  defp worst_stats(days) do
    today = ~D[2026-12-11]

    series =
      for offset <- (days - 1)..0//-1 do
        day = Date.add(today, -offset) |> Date.to_iso8601()

        cond do
          # Peak day: 1,000,000 verified + 1 refused -> triggers pct_height 100% + 6% = 106% overflow!
          offset == 0 ->
            %{
              "day" => day,
              "verifiedRequests" => 1_000_000,
              "refusedRequests" => 1,
              "uniqueAgents" => 1_284
            }

          # Single-agent day -> tests `"1 unique agents"` title pluralization
          offset == 1 ->
            %{
              "day" => day,
              "verifiedRequests" => 1,
              "refusedRequests" => 0,
              "uniqueAgents" => 1
            }

          # Zero-traffic day
          rem(offset, 7) == 0 ->
            %{
              "day" => day,
              "verifiedRequests" => 0,
              "refusedRequests" => 0,
              "uniqueAgents" => 0
            }

          true ->
            %{
              "day" => day,
              "verifiedRequests" => rem(offset * 31_337, 600_000) + 50_000,
              "refusedRequests" => rem(offset * 7_919, 120_000),
              "uniqueAgents" => rem(offset * 29, 900) + 12
            }
        end
      end

    %{
      "days" => days,
      "totals" => %{
        "verifiedRequests" => 12_345_678,
        "refusedRequests" => 1_284_901,
        "policyRefusals" => 980_412,
        "blockedRefusals" => 304_489,
        "distinctAgents" => 1_000_000,
        "peakDailyAgents" => 1_284
      },
      "series" => series
    }
  end
end
