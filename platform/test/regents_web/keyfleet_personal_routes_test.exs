defmodule RegentsWeb.KeyfleetPersonalRoutesTest do
  use ExUnit.Case, async: true

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Access, Fleets, Keys}
  alias RegentsWeb.Keyfleet.{RouteCatalog, ShellLive, TradingLive}
  alias RegentsWeb.NotFoundError

  @root "/keyfleet/personal/23-missing"
  @poll "5a0844d2-9643-46bc-90e4-408f04816b9d"
  @commit String.duplicate("a", 40)

  test "every personal workspace route resolves to the correct LiveView and action" do
    for {path, action} <- [
          {"", :fleet},
          {"/workspace", :workspace},
          {"/workspace/task%231", :workspace_item},
          {"/projects/general", :project},
          {"/code/pf_23_missing/commits", :code_history},
          {"/code/pf_23_missing/commits/#{@commit}", :code_commit},
          {"/code/pf_23_missing/files", :code_files},
          {"/seasons", :seasons},
          {"/polls", :polls},
          {"/polls/#{@poll}", :poll},
          {"/search", :search},
          {"/worldline", :worldline},
          {"/atlas", :atlas},
          {"/trading", :personal_trading}
        ] do
      info = Phoenix.Router.route_info(RegentsWeb.Router, "GET", @root <> path, "localhost")

      case action do
        :personal_trading ->
          assert %{
                   phoenix_live_view: {TradingLive, :personal_trading, _opts, _session},
                   path_params: %{"slug" => "23-missing"}
                 } = info

        :fleet ->
          assert %{
                   phoenix_live_view: {ShellLive, :fleet, _opts, _session},
                   path_params: %{"fleet_group" => "personal", "fleet_ref" => "23-missing"}
                 } = info

        _subpage ->
          assert %{
                   phoenix_live_view: {ShellLive, :fleet_page, _opts, _session},
                   path_params: %{
                     "fleet_group" => "personal",
                     "fleet_ref" => "23-missing",
                     "subpath" => [_ | _]
                   }
                 } = info
      end
    end
  end

  test "neither private posts nor their activity are published to public room topics" do
    alias Regents.Keyfleet.Rooms.Message

    for slug <- ["general", "people"] do
      changeset = %Ash.Changeset{arguments: %{slug: slug}}
      notice = %{data: %{fleet_id: "pf_unknown", in_key_thread: false}, changeset: changeset}
      refute Message.in_room_anyone_reads?(notice)
      refute Message.read_by_anyone?(notice)
      refute Message.read_by_anyone?(put_in(notice.data.in_key_thread, true))
      assert Message.in_room_anyone_reads?(put_in(notice.data.fleet_id, "fleet_tech_classic"))
    end
  end

  test "a notebook handoff never redirects a stranger to a private slug" do
    for account <- [nil, %{id: 23, wallet_address: nil, wallet_addresses: []}] do
      conn =
        Plug.Test.conn(:get, "/keyfleet/fleets/pf_24_missing/notebooks/open")
        |> Plug.Conn.assign(:current_human_account, account)

      assert_raise NotFoundError, fn ->
        RegentsWeb.Keyfleet.NotebookOpenController.open(conn, %{"fleet_id" => "pf_24_missing"})
      end
    end
  end

  test "a personal id grants no public reads even without its record" do
    for id <- ["pf_", "pf_23_missing"], component <- Map.keys(Access.components()) do
      assert Fleets.private?(id)
      assert Fleets.personal?(id)
      refute Access.enough?(:public, :read, component, id)
      refute Access.allowed?(nil, :read, component, id)
    end

    actor = %Human{human_account_id: 23}
    refute Keys.identity(actor, "pf_23_missing")
    assert_raise NotFoundError, fn -> RouteCatalog.personal_id!("23-missing", actor) end
    assert_raise NotFoundError, fn -> RouteCatalog.personal_id!("23-missing/workspace", actor) end
  end
end
