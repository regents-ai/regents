defmodule RegentsWeb.Keyfleet.WorkspaceLiveSplitTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias RegentsWeb.Keyfleet.WorkspaceLive
  alias RegentsWeb.Keyfleet.WorkspaceLive.{CodeTab, DocsTab, ProjectTab, PublicTab, Shared}

  test "WorkspaceLive keeps its public render and callback API intact across tab modules" do
    for {mod, fun, arity} <- [
          {WorkspaceLive, :board, 1},
          {WorkspaceLive, :item, 1},
          {WorkspaceLive, :commit, 1},
          {WorkspaceLive, :history, 1},
          {WorkspaceLive, :files, 1},
          {WorkspaceLive, :handle_event, 3},
          {WorkspaceLive, :handle_info, 2},
          {WorkspaceLive, :read_workspace, 1},
          {WorkspaceLive, :refresh_soon, 4},
          {WorkspaceLive, :refresh_later, 1},
          {ProjectTab, :project, 1},
          {ProjectTab, :item, 1},
          {DocsTab, :docs, 1},
          {CodeTab, :code, 1},
          {CodeTab, :commit, 1},
          {CodeTab, :history, 1},
          {CodeTab, :files, 1},
          {PublicTab, :public, 1},
          {Shared, :pins, 1},
          {Shared, :feed, 1},
          {Shared, :members_only, 1},
          {Shared, :unreadable, 1}
        ] do
      assert Code.ensure_loaded?(mod)
      assert function_exported?(mod, fun, arity)
    end
  end

  test "WorkspaceLive delegates unreadable and members-only states through Shared and tab modules" do
    assert render_component(&WorkspaceLive.board/1, board: :unreadable) =~ "workspace-page"
    assert render_component(&WorkspaceLive.item/1, item: :unreadable) =~ "workspace-item-page"
    assert render_component(&WorkspaceLive.commit/1, commit: :unreadable) =~ "workspace-commit-page"

    assert render_component(&WorkspaceLive.history/1, history: :unreadable) =~
             "workspace-history-page"

    assert render_component(&WorkspaceLive.files/1, files: :unreadable) =~ "workspace-files-page"

    members_only = %{
      members_only?: true,
      fleet_id: "classic_1",
      fleet_name: "Classic #1",
      name: "Classic #1",
      hash: "deadbeef",
      projects: [%{name: "core", title: "Core", goals: ["Ship modular tabs"]}]
    }

    board_html = render_component(&WorkspaceLive.board/1, board: members_only, signed_out?: true)
    assert board_html =~ "workspace-page"

    item_html = render_component(&WorkspaceLive.item/1, item: members_only, signed_out?: true)
    assert item_html =~ "workspace-item-page"

    commit_html =
      render_component(&WorkspaceLive.commit/1, commit: members_only, signed_out?: true)

    assert commit_html =~ "workspace-commit-page"

    history_html =
      render_component(&WorkspaceLive.history/1, history: members_only, signed_out?: true)

    assert history_html =~ "workspace-history-page"

    files_html = render_component(&WorkspaceLive.files/1, files: members_only, signed_out?: true)
    assert files_html =~ "workspace-files-page"
  end
end
