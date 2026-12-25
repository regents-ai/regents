defmodule RegentsWeb.Techtree.SkillCheckInputGuardTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias Regents.Techtree.Factory.AdoptionGate
  alias RegentsWeb.Techtree.SkillsX402Controller

  describe "AdoptionGate.preview_gate/4 non-string input guards" do
    test "handles JSON maps, lists, and integers without raising Protocol.UndefinedError" do
      preview = AdoptionGate.preview_gate(%{}, %{}, %{}, "standard")

      assert preview.ready? == false
      assert preview.blocked? == false
      assert preview.current_words == 0
      assert preview.proposed_words == 0

      preview_lists = AdoptionGate.preview_gate(["not", "a", "string"], 123, nil, "deep")
      assert preview_lists.ready? == false
      assert preview_lists.current_words == 0
      assert preview_lists.proposed_words == 0
    end
  end

  describe "POST /api/v1/techtree/skills/check non-string param guards" do
    test "returns 200 preview instead of 500 when rail, depth, gate_tier, or skill markdown fields are JSON maps or lists" do
      params = %{
        "rail" => %{},
        "depth" => %{},
        "gate_tier" => ["deep"],
        "current_skill_md" => %{},
        "proposed_skill_md" => %{"nested" => "object"},
        "skill_name" => %{},
        "cases" => %{},
        "target_tiers" => [%{}, "frontier"],
        "target_profiles" => [%{"tier" => "frontier", "harness" => %{}}]
      }

      conn =
        conn(:post, "/api/v1/techtree/skills/check", params)
        |> put_req_header("accept", "application/json")
        |> SkillsX402Controller.check_skill(params)

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert body["status"] == "preview"
      assert body["ready"] == false
      assert body["depth"] == "quick"
    end
  end
end
