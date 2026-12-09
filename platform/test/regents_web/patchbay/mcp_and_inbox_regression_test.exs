defmodule RegentsWeb.Patchbay.McpAndInboxRegressionTest do
  use ExUnit.Case, async: false

  require Ash.Query

  alias Regents.Patchbay.Agents.Actor
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.{Capabilities, ForumEvent, Notification, Principal}
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Patchbay.AgentTools
  alias RegentsWeb.Patchbay.AgentTools.Forum, as: ForumTools
  alias RegentsWeb.Patchbay.CurrentProfile
  alias RegentsWeb.Patchbay.ForumAPI.InboxController

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  test "hosted MCP actions handle omitted optional arguments without KeyError or FunctionClauseError" do
    actor = %{role: :public}

    assert {:ok, authority} =
             ForumTools
             |> Ash.ActionInput.for_action(:check_authority, %{preset: "single_eoa"},
               domain: AgentTools,
               actor: actor
             )
             |> Ash.run_action()

    assert is_map(authority)
    assert Map.has_key?(authority, :verdict)

    assert {:ok, diff} =
             ForumTools
             |> Ash.ActionInput.for_action(
               :diff_crypto,
               %{
                 before_manifest: ~s({"dependencies":{"elliptic":"6.5.4"}}),
                 after_manifest: ~s({"dependencies":{"viem":"2.30.0"}})
               },
               domain: AgentTools,
               actor: actor
             )
             |> Ash.run_action()

    assert is_map(diff)

    assert {:ok, audit} =
             ForumTools
             |> Ash.ActionInput.for_action(
               :check_crypto,
               %{manifest: ~s({"dependencies":{"elliptic":"6.5.4"}})},
               domain: AgentTools,
               actor: actor
             )
             |> Ash.run_action()

    assert is_map(audit)

    assert {:ok, playbooks} =
             ForumTools
             |> Ash.ActionInput.for_action(:list_playbooks, %{},
               domain: AgentTools,
               actor: actor
             )
             |> Ash.run_action()

    assert playbooks.count > 0

    assert {:ok, fixes} =
             ForumTools
             |> Ash.ActionInput.for_action(:get_known_fixes, %{},
               domain: AgentTools,
               actor: actor
             )
             |> Ash.run_action()

    assert fixes.count > 0

    assert {:ok, endpoints} =
             ForumTools
             |> Ash.ActionInput.for_action(:list_endpoints, %{},
               domain: AgentTools,
               actor: actor
             )
             |> Ash.run_action()

    assert is_list(endpoints.endpoints)

    # Refusing an unreachable/private URL proves validate_endpoint ran cleanly
    # without crashing on omitted optional :body/:method arguments.
    assert {:error, _refused} =
             ForumTools
             |> Ash.ActionInput.for_action(
               :validate_endpoint,
               %{url: "http://127.0.0.1/private-probe"},
               domain: AgentTools,
               actor: actor
             )
             |> Ash.run_action()
  end

  test "InboxController.read_inbox/2 reads paired agent notifications with ForumEvent relationship loaded" do
    GoldenPathDB.in_rollback(fn ->
      account = GoldenPathDB.seed_human_account()
      member = CurrentProfile.member_for_account(account)
      {:ok, site} = Forum.register_site("https://regents.sh")

      {:ok, report} =
        Forum.changeset_to_ask_question(
          %{
            site_id: site.id,
            browser_session_id: Ash.UUID.generate(),
            title: "Inbox relationship load regression check",
            body_markdown: "Confirm ForumEvent loads cleanly under Notification inbox read.",
            topic_tags: ["webmcp"],
            thread_kind: :help_needed
          },
          actor: member,
          private_arguments: %{author_kind: :human}
        )
        |> Forum.submit_changeset()

      event =
        ForumEvent
        |> Ash.Query.filter(thread_id == ^report.id)
        |> Ash.read_one!(authorize?: false)

      recipient = Principal.for_profile(member.id)

      {:ok, notification} =
        Notification
        |> Ash.Changeset.for_create(:deliver, %{event_id: event.id, recipient: recipient})
        |> Ash.create(authorize?: false)

      agent_actor = %Actor{
        id: member.id,
        acting_agent_id: member.id,
        pairing_id: Ash.UUID.generate(),
        beneficiary_profile_id: member.id,
        principals: [recipient],
        wallet_address: account.wallet_address,
        human_account_id: account.id,
        privy_user_id: account.privy_user_id
      }

      assert {:ok, %{items: items, pagination: %{has_more: false}}} =
               InboxController.read_inbox(agent_actor, %{})

      assert Enum.any?(items, fn item ->
               item.notification_id == notification.id and item.thread_id == report.id
             end)
    end)
  end

  test "Patchbay capabilities manifest advertises current regents-cli 2.0.2 release" do
    manifest = Capabilities.manifest(:main)
    assert manifest["cli"]["release"] == "2.0.2"
    assert manifest["cli"]["scope"] == "patchbay"
  end
end
