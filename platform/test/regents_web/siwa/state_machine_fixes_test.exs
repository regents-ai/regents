defmodule RegentsWeb.Siwa.StateMachineFixesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias RegentsWeb.Read
  alias RegentsWeb.Siwa.{BreakUiFixtures, ConsoleLive}

  setup do
    prev = Application.get_env(:regents, :local_showcase)
    Application.put_env(:regents, :local_showcase, true)
    on_exit(fn -> Application.put_env(:regents, :local_showcase, prev) end)
    :ok
  end

  defp base_socket(account, site_id, detail) do
    %Phoenix.LiveView.Socket{
      endpoint: RegentsWeb.Endpoint,
      assigns: %{
        __changed__: %{},
        flash: %{},
        account: account,
        site_id: site_id,
        site: %Read{
          state: :ready,
          owner: {account.id, site_id},
          value: detail,
          read_at: DateTime.utc_now()
        },
        sites: %Read{},
        busy: %{},
        again: MapSet.new(),
        waiting: [],
        drafts: %{},
        errors: %{},
        notices: %{},
        names: %{site_id => detail.site["name"]},
        adding: false,
        practice: false,
        revealed: nil
      }
    }
  end

  describe "UI-1: partial load failures never coerce silently to empty states" do
    test "shows explicit error notices for blocked, events, roster, and daily stats instead of empty copy" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"

      detail = %{
        site: %{
          "id" => site_id,
          "name" => "Partial Failure Site",
          "audience" => "partial-fail",
          "environment" => "production",
          "origins" => ["https://partial.example"],
          "originProof" => %{"state" => "verified", "token" => "tok"},
          "policies" => %{},
          "createdAt" => "2026-12-01T00:00:00Z"
        },
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: nil,
        section_errors: %{
          blocked: "Could not load blocked agents right now. Reload the page to try again.",
          events:
            "Could not load recent verification events right now. Press Refresh to try again.",
          site_agents:
            "Could not load the site agent roster right now. Press Refresh to try again.",
          stats:
            "Could not load daily activity stats right now. Press 30 days or 90 days to retry."
        }
      }

      html =
        render_component(ConsoleLive,
          id: "siwa-partial-errors",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_site,
          site_id: site_id,
          break_ui_mode: :demo,
          owner: {account.id, :siwa_site, site_id},
          company: BreakUiFixtures.read_ready(account.id, BreakUiFixtures.company_payload(:one)),
          site: BreakUiFixtures.read_ready({account.id, site_id}, detail)
        )

      assert html =~ "siwa-blocked-load-error"
      assert html =~ "Could not load blocked agents right now."
      refute html =~ "No blocked agents or human IDs on this site."

      assert html =~ "siwa-events-load-error"
      assert html =~ "Could not load recent verification events right now."
      refute html =~ "No verification events recorded yet."

      assert html =~ "siwa-site-agents-load-error"
      assert html =~ "Could not load the site agent roster right now."
      refute html =~ "No agents recorded for this site yet."

      assert html =~ "siwa-site-stats"
      assert html =~ "siwa-stats-load-error"
      assert html =~ "Could not load daily activity stats right now."
    end

    test "successful refresh clears section_errors for that panel" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"
      ref = make_ref()

      detail = %{
        site: %{"id" => site_id, "name" => "Recoverable Site", "policies" => %{}},
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: nil,
        section_errors: %{events: "events failed", stats: "stats failed"}
      }

      socket =
        account
        |> base_socket(site_id, detail)
        |> Phoenix.Component.assign(busy: %{ref => {:refresh_events, site_id}})

      {:noreply, next_socket} =
        ConsoleLive.handle_async(
          {:write, ref},
          {:ok, {:ok, %{"events" => [%{"id" => "ev-1", "outcome" => "verified"}]}}},
          socket
        )

      assert next_socket.assigns.site.value.section_errors == %{stats: "stats failed"}
      assert length(next_socket.assigns.site.value.events) == 1
    end
  end

  describe "UI-2: concurrent Details, Trust policies, and Proof writes never clobber each other" do
    test "stale update_site response preserves newer policy toggles and check_proof preserves both" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"
      ref_policy = make_ref()
      ref_details = make_ref()
      ref_proof = make_ref()

      initial_site = %{
        "id" => site_id,
        "name" => "Old Name",
        "origins" => ["https://old.example"],
        "originProof" => %{"state" => "unverified"},
        "policies" => %{"requirePqHybrid" => false, "requireAgentBook" => false}
      }

      detail = %{
        site: initial_site,
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: nil,
        section_errors: %{}
      }

      socket =
        account
        |> base_socket(site_id, detail)
        |> Phoenix.Component.assign(
          busy: %{
            ref_policy => {:update_policies, site_id, %{"requirePqHybrid" => true}},
            ref_details => {:update_site, site_id, %{"name" => "New Name"}},
            ref_proof => {:check_proof, site_id}
          }
        )

      # 1. Policy toggle finishes first with requirePqHybrid: true (still carries Old Name)
      {:noreply, socket} =
        ConsoleLive.handle_async(
          {:write, ref_policy},
          {:ok,
           {:ok,
            Map.put(initial_site, "policies", %{
              "requirePqHybrid" => true,
              "requireAgentBook" => false
            })}},
          socket
        )

      # 2. Details save finishes second with New Name, carrying stale requirePqHybrid: false
      {:noreply, socket} =
        ConsoleLive.handle_async(
          {:write, ref_details},
          {:ok,
           {:ok,
            %{
              initial_site
              | "name" => "New Name",
                "origins" => ["https://new.example"],
                "policies" => %{"requirePqHybrid" => false, "requireAgentBook" => false}
            }}},
          socket
        )

      # 3. Proof check finishes third with verified originProof, carrying stale Old Name & false policy
      {:noreply, socket} =
        ConsoleLive.handle_async(
          {:write, ref_proof},
          {:ok, {:ok, Map.put(initial_site, "originProof", %{"state" => "verified"})}},
          socket
        )

      merged = socket.assigns.site.value.site
      assert merged["name"] == "New Name"
      assert merged["origins"] == ["https://new.example"]
      assert merged["policies"]["requirePqHybrid"] == true
      assert merged["originProof"]["state"] == "verified"
    end
  end

  describe "UI-3: Overview site names stay synchronized across site mutations" do
    test "update_site and archive keep socket.assigns.names fresh" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"
      ref_rename = make_ref()
      ref_archive = make_ref()

      detail = %{
        site: %{"id" => site_id, "name" => "Alpha", "policies" => %{}},
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: nil,
        section_errors: %{}
      }

      socket =
        account
        |> base_socket(site_id, detail)
        |> Phoenix.Component.assign(
          busy: %{
            ref_rename => {:update_site, site_id, %{"name" => "Alpha Renamed"}},
            ref_archive => {:archive, site_id}
          }
        )

      {:noreply, socket} =
        ConsoleLive.handle_async(
          {:write, ref_rename},
          {:ok, {:ok, %{"id" => site_id, "name" => "Alpha Renamed"}}},
          socket
        )

      assert socket.assigns.names[site_id] == "Alpha Renamed"

      {:noreply, socket} =
        ConsoleLive.handle_async(
          {:write, ref_archive},
          {:ok, {:ok, %{"archived" => true}}},
          socket
        )

      refute Map.has_key?(socket.assigns.names, site_id)
    end
  end

  describe "SM-4 & SM-5: live map-shaped originProof results and nil fileUrls fallback" do
    test "renders Failed status with tooltip for map-shaped failure results and builds fallback URLs when fileUrls is omitted" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"

      detail = %{
        site: %{
          "id" => site_id,
          "name" => "Live Map Proof Site",
          "audience" => "live-map-proof",
          "environment" => "production",
          "origins" => ["https://ok.example", "https://bad.example", "https://wait.example"],
          "originProof" => %{
            "state" => "unverified",
            "token" => "siwa-site-verify=tok123",
            "fileUrls" => nil,
            "verifiedOrigins" => ["https://ok.example"],
            "results" => %{
              "https://ok.example" => %{
                "state" => "verified",
                "checkedAt" => "2026-12-10T00:00:00Z"
              },
              "https://bad.example" => %{
                "state" => "failed",
                "checkedAt" => "2026-12-10T00:00:00Z",
                "failureReason" => "not_found"
              }
            }
          },
          "policies" => %{},
          "createdAt" => "2026-12-01T00:00:00Z"
        },
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: nil,
        section_errors: %{}
      }

      html =
        render_component(ConsoleLive,
          id: "siwa-sm4-sm5",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_site,
          site_id: site_id,
          break_ui_mode: :demo,
          owner: {account.id, :siwa_site, site_id},
          company: BreakUiFixtures.read_ready(account.id, BreakUiFixtures.company_payload(:one)),
          site: BreakUiFixtures.read_ready({account.id, site_id}, detail)
        )

      assert html =~ "https://ok.example/.well-known/siwa-site.txt"
      assert html =~ "https://bad.example/.well-known/siwa-site.txt"
      assert html =~ "https://wait.example/.well-known/siwa-site.txt"
      assert html =~ "Failed"
      assert html =~ "https://bad.example doesn&#39;t have the file yet"
      assert html =~ "Pending"
    end
  end

  describe "SM-6: usage_halo_tone accuracy for $0 cap and maxAgents" do
    test "$0 cap stays default below 500 agents and warns at 500 agents or when maxAgents is reached" do
      account = BreakUiFixtures.dev_account(:one)

      render_tone = fn cap_cents, active_agents, max_agents, fee_cents ->
        company = %{
          "customer" => %{"id" => "c1", "name" => "Co", "kind" => "paid", "capCents" => cap_cents},
          "usage" => %{
            "periodStartsAt" => "2026-12-01T00:00:00Z",
            "periodEndsAt" => "2027-01-01T00:00:00Z",
            "activeAgents" => active_agents,
            "includedAgents" => 500,
            "feeCents" => fee_cents,
            "capCents" => cap_cents,
            "maxAgents" => max_agents
          },
          "billing" => %{"configured" => true, "subscriptionStatus" => "active"}
        }

        render_component(ConsoleLive,
          id: "siwa-tone-#{cap_cents}-#{active_agents}",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_overview,
          site_id: nil,
          break_ui_mode: :demo,
          owner: {account.id, :siwa_overview, nil},
          company: BreakUiFixtures.read_ready(account.id, company)
        )
      end

      assert render_tone.(0, 1, 500, Decimal.new("0.0")) =~ ~s(data-halo-tone="default")
      assert render_tone.(0, 500, 500, Decimal.new("0.0")) =~ ~s(data-halo-tone="warning")
      assert render_tone.(1_000, 704, 704, Decimal.new("999.6")) =~ ~s(data-halo-tone="warning")
      assert render_tone.(1_000, 600, 704, "not-a-decimal") =~ ~s(data-halo-tone="default")
    end
  end

  describe "SM-7, SM-8, SM-10, SM-11: ConsoleLive async races, trade queue, in-flight guards, and sentence guard" do
    test "SM-7: stale stats response for a prior window does not overwrite current window stats" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"
      ref_90 = make_ref()

      stats_30 = %{"days" => 30, "totals" => %{"verifiedRequests" => 10}, "series" => []}
      stats_90 = %{"days" => 90, "totals" => %{"verifiedRequests" => 999}, "series" => []}

      detail = %{
        site: %{"id" => site_id, "name" => "Stats Site", "policies" => %{}},
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: stats_30,
        section_errors: %{}
      }

      socket =
        account
        |> base_socket(site_id, detail)
        |> Phoenix.Component.assign(
          stats_days: 30,
          busy: %{ref_90 => {:load_site_stats, site_id, 90}}
        )

      {:noreply, next_socket} =
        ConsoleLive.handle_async({:write, ref_90}, {:ok, {:ok, stats_90}}, socket)

      assert next_socket.assigns.site.value.stats["days"] == 30
      assert next_socket.assigns.site.value.stats["totals"]["verifiedRequests"] == 10
    end

    test "SM-8: needs_trade deduplicates waiting ops and trade failure clears busy/waiting/again" do
      account = BreakUiFixtures.dev_account(:one)
      site_id = "00000000-0000-4000-8000-000000000001"
      ref1 = make_ref()
      ref2 = make_ref()
      op = {:make_key, site_id}

      detail = %{
        site: %{"id" => site_id, "name" => "Trade Site", "policies" => %{}},
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: nil,
        section_errors: %{}
      }

      socket =
        account
        |> base_socket(site_id, detail)
        |> Phoenix.Component.assign(
          control: :ready,
          busy: %{ref1 => op, ref2 => op},
          waiting: [],
          again: MapSet.new()
        )

      {:noreply, socket} =
        ConsoleLive.handle_async({:write, ref1}, {:ok, {:error, :sign_in}}, socket)

      assert socket.assigns.waiting == [op]

      # Second identical op arriving while trade is in flight MUST NOT duplicate in waiting.
      {:noreply, socket} =
        ConsoleLive.handle_async({:write, ref2}, {:ok, {:error, :sign_in}}, socket)

      assert socket.assigns.waiting == [op]

      # Trade failure clears busy, waiting, and again cleanly.
      {:noreply, socket} =
        ConsoleLive.handle_event("traded", %{"outcome" => "unavailable"}, socket)

      assert socket.assigns.control == :unavailable
      assert socket.assigns.waiting == []
      assert socket.assigns.busy == %{}
      assert socket.assigns.again == MapSet.new()
    end

    test "SM-10: billing buttons disable while :checkout/:portal is pending and duplicate events are ignored" do
      account = BreakUiFixtures.dev_account(:one)

      subscribe_company = %{
        "customer" => %{"id" => "c1", "name" => "Co", "kind" => "paid", "capCents" => nil},
        "usage" => nil,
        "billing" => %{"configured" => true, "subscriptionStatus" => nil}
      }

      html =
        render_component(ConsoleLive,
          id: "siwa-billing-pending",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_billing,
          site_id: nil,
          break_ui_mode: :demo,
          owner: {account.id, :siwa_billing, nil},
          company: BreakUiFixtures.read_ready(account.id, subscribe_company),
          busy: %{make_ref() => :checkout}
        )

      assert [_disabled_btn] =
               html |> Floki.parse_document!() |> Floki.find("#siwa-subscribe[disabled]")

      # Server-side in-flight guards ignore duplicate toggle_policy / more_agents / more_invoices.
      site_id = "00000000-0000-4000-8000-000000000001"
      busy_ref = make_ref()

      detail = %{
        site: %{
          "id" => site_id,
          "name" => "Guard Site",
          "policies" => %{"requirePqHybrid" => false}
        },
        keys: [],
        blocked: [],
        events: [],
        site_agents: [],
        stats: nil,
        section_errors: %{}
      }

      socket =
        account
        |> base_socket(site_id, detail)
        |> Phoenix.Component.assign(
          lease: nil,
          next: "cursor-1",
          invoices_next: "inv-1",
          more_agents: %Read{state: :loading},
          more_invoices: %Read{state: :loading},
          busy: %{busy_ref => {:update_policies, site_id, %{"requirePqHybrid" => true}}}
        )

      {:noreply, same1} =
        ConsoleLive.handle_event("toggle_policy", %{"policy" => "requirePqHybrid"}, socket)

      assert same1.assigns.busy == socket.assigns.busy

      {:noreply, same2} = ConsoleLive.handle_event("more_agents", %{}, socket)
      assert same2 == socket

      {:noreply, same3} = ConsoleLive.handle_event("more_invoices", %{}, socket)
      assert same3 == socket
    end

    test "SM-11: refusal with blank message and hint does not render stray dot" do
      account = BreakUiFixtures.dev_account(:one)

      refusal = %Regents.SiwaControl.Refusal{
        status: 400,
        code: "custom_empty",
        message: "  ",
        hint: ""
      }

      html =
        render_component(ConsoleLive,
          id: "siwa-blank-refusal",
          lease: nil,
          account: account,
          signed_out_reason: nil,
          page: :siwa_overview,
          site_id: nil,
          break_ui_mode: :demo,
          owner: {account.id, :siwa_overview, nil},
          company: BreakUiFixtures.read_ready(account.id, {:refused, refusal})
        )

      assert html =~ "siwa-refused"
      refute html =~ ">.<"
    end
  end
end
