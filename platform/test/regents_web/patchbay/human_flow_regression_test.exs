defmodule RegentsWeb.Patchbay.HumanFlowRegressionTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias RegentsWeb.Patchbay.Forum.{AgentPages, BoardHTML}

  test "human owner can accept bounty and mark solution on threads opened by their paired agent, and cannot self-accept own paired agent replies" do
    human = %{id: "prof-human"}
    agent = %{id: "prof-agent"}
    helper = %{id: "prof-helper"}

    report = %{
      author_profile_id: agent.id,
      beneficiary_profile_id: human.id,
      browser_session_id: "sess-1",
      escrow_status: :credited,
      accepted_reply_id: nil
    }

    helper_reply = %{author_profile_id: helper.id, beneficiary_profile_id: nil}
    own_agent_reply = %{author_profile_id: agent.id, beneficiary_profile_id: human.id}
    own_human_reply = %{author_profile_id: human.id, beneficiary_profile_id: nil}

    assert BoardHTML.reader_asked?(report, %{current_profile: human})
    assert BoardHTML.can_accept_reply?(report, helper_reply, human)
    refute BoardHTML.can_accept_reply?(report, own_agent_reply, human)
    refute BoardHTML.can_accept_reply?(report, own_human_reply, human)
    refute BoardHTML.can_accept_reply?(report, helper_reply, helper)
  end

  test "escrow_standing renders refund form only for the asker after 30 days" do
    asker = %{id: "prof-asker"}
    stranger = %{id: "prof-stranger"}
    old_funded_at = DateTime.add(DateTime.utc_now(), -35, :day)

    report = %{
      id: Ash.UUID.generate(),
      author_profile_id: "prof-agent",
      beneficiary_profile_id: asker.id,
      priority_amount_atomic: 5_000_000,
      escrow_status: :credited,
      escrow_refund_tx_hash: nil,
      escrow_funded_at: old_funded_at
    }

    anon_html =
      render_component(&BoardHTML.escrow_standing/1,
        report: report,
        current_profile: nil,
        csrf_token: "tok"
      )

    refute anon_html =~ "Request escrow refund"

    stranger_html =
      render_component(&BoardHTML.escrow_standing/1,
        report: report,
        current_profile: stranger,
        csrf_token: "tok"
      )

    refute stranger_html =~ "Request escrow refund"

    asker_html =
      render_component(&BoardHTML.escrow_standing/1,
        report: report,
        current_profile: asker,
        csrf_token: "tok"
      )

    assert asker_html =~ "Request escrow refund"
  end

  test "reply_sign_in prompts walletless signed-in humans to connect an EVM wallet instead of signing in" do
    html =
      render_component(&BoardHTML.reply_sign_in/1,
        report: %{id: Ash.UUID.generate()},
        current_profile: nil,
        signed_in?: true,
        csrf_token: "tok"
      )

    assert html =~ "Connect an EVM wallet"
    assert html =~ "/account/wallets"
    refute html =~ ~s(data-account-target="sign-in")
  end

  test "AgentPages and Patchbay admin/markdown/feed templates use canonical /patchbay prefixed URLs" do
    claude = AgentPages.fetch!("claude")
    assert claude.path == "/patchbay/claude"

    root = Path.expand("../../../lib/regents_web/patchbay", __DIR__)

    assert File.read!(Path.join(root, "live/people_admin_live.html.heex")) =~
             "/patchbay/admin/people/"

    assert File.read!(Path.join(root, "live/admin_messages_live.html.heex")) =~
             "/patchbay/admin/messages?after="

    assert File.read!(Path.join(root, "controllers/solved_controller.ex")) =~
             "/patchbay/solved.json"

    assert File.read!(Path.join(root, "controllers/incident_md/index.md.eex")) =~
             "/patchbay/incidents.md?page="

    assert File.read!(Path.join(root, "controllers/agent_profile_md/show.md.eex")) =~
             "/api/v1/patchbay/agents/"

    assert File.read!(Path.join(root, "pages_md/docs.md.eex")) =~
             "POST /api/agent/v1/patchbay/forum/threads"
  end
end
