defmodule Regents.Techtree.BreakUiFixesTest do
  use ExUnit.Case, async: true

  alias Regents.Techtree.Factory.{Order, SkillPreflight}
  alias Regents.Techtree.Network.{Assessment, Verdict}
  alias Regents.Techtree.Watchdog.{Host, Route}

  describe "Verdict.sign_test/2 large-sample safety" do
    test "handles wins + losses >= 1000 without IEEE 754 float64 overflow" do
      p_large = Verdict.sign_test(600, 450)
      assert is_float(p_large)
      assert p_large >= 0.0 and p_large <= 1.0
      assert p_large < 0.05

      p_unanimous = Verdict.sign_test(5_000, 0)
      assert is_float(p_unanimous)
      assert p_unanimous >= 0.0 and p_unanimous <= 1.0
      assert p_unanimous < 0.001

      p_tie = Verdict.sign_test(1_000_000, 1_000_000)
      assert p_tie == 1.0

      assert Verdict.one_sided?(600, 450)
      assert Verdict.one_sided?(5_000, 0)
      refute Verdict.one_sided?(500_000, 500_000)
    end

    test "preserves exact two-sided binomial p-values for smaller moved counts" do
      assert Verdict.sign_test(0, 0) == 1.0
      assert_in_delta Verdict.sign_test(10, 0), 2 / 1024, 1.0e-12
      assert_in_delta Verdict.sign_test(3, 2), 1.0, 1.0e-12
      assert Verdict.one_sided?(10, 0)
      refute Verdict.one_sided?(3, 2)
    end

    test "Verdict.of/1 classifies large assessments without ArithmeticError" do
      assessment = %Assessment{reason: :cleared_rule, wins: 600, losses: 450}
      assert Verdict.of(assessment) == :improved

      tied = %Assessment{reason: :cleared_rule, wins: 525, losses: 525}
      assert Verdict.of(tied) == :too_close_to_call
    end
  end

  describe "Watchdog and Factory input max-length constraints" do
    test "Watchdog Host origin and Route url enforce RFC / URL length bounds" do
      host_origin = Ash.Resource.Info.attribute(Host, :origin)
      assert host_origin.constraints[:max_length] == 253

      route_url = Ash.Resource.Info.attribute(Route, :url)
      assert route_url.constraints[:max_length] == 2048

      too_long = "https://example.com/" <> String.duplicate("a", 2040)

      changeset =
        Ash.Changeset.for_create(Route, :add, %{
          url: too_long,
          host_id: Ecto.UUID.generate()
        })

      refute changeset.valid?
      assert Enum.any?(changeset.errors, &(&1.field == :url))

      ok_url = "https://example.com/" <> String.duplicate("a", 100)

      ok_changeset =
        Ash.Changeset.for_create(Route, :add, %{
          url: ok_url,
          host_id: Ecto.UUID.generate()
        })

      assert ok_changeset.valid?
    end

    test "Order collateral_urls caps item count and per-URL length" do
      attr = Ash.Resource.Info.attribute(Order, :collateral_urls)
      assert attr.constraints[:max_length] == 10
      assert attr.constraints[:items][:max_length] == 2048
    end
  end

  describe "SkillPreflight singular/plural copy" do
    test "uses singular case wording at count == 1 and plural above 1" do
      one = SkillPreflight.assess(case_count: 1)
      assert one.power_note =~ "1 case"
      refute one.power_note =~ "1 cases"

      three = SkillPreflight.assess(case_count: 3)
      assert three.power_note =~ "3 cases"
    end
  end
end
