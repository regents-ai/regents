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
end
