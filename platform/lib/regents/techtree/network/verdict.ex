defmodule Regents.Techtree.Network.Verdict do
  @moduledoc """
  What one published Result can say about its Skill change, and how sure it is.

  Two things must both hold before a Result says "improved" or "regressed".
  The change must clear its Campaign's rule, which `Regents.Techtree.Network.Result`
  recorded as the Result's `Regents.Techtree.Network.Assessment` reason. And the tasks
  that moved must mostly move the same way as the score, often enough that
  chance alone would rarely do it: an exact two-sided sign test over the tasks that got better or worse, at
  five in a hundred. Tasks that scored the same carry no direction and are left
  out of the test.

  A change that clears the rule but fails the test, or one that rises or falls
  by less than the rule asks, is too close to call. Two runs that scored
  exactly the same are no difference, and a Campaign that set no rule cannot
  decide.

  Both the Result pages and the read endpoints use this, so the two never
  disagree.
  """

  alias Regents.Techtree.Network.Assessment

  @type t :: :improved | :regressed | :too_close_to_call | :no_difference | :no_rule

  # The largest chance, out of one, that a run of tasks this one-sided could
  # come from a Skill that made no difference.
  @significance 0.05

  @doc """
  The verdict one Result's assessment comes to.
  """
  @spec of(Assessment.t()) :: t()
  def of(%Assessment{reason: :no_rule}), do: :no_rule
  def of(%Assessment{reason: :unchanged}), do: :no_difference

  def of(%Assessment{reason: :cleared_rule, wins: wins, losses: losses}),
    do: if(one_sided?(wins, losses), do: :improved, else: :too_close_to_call)

  def of(%Assessment{reason: :fell_past_rule, wins: wins, losses: losses}),
    do: if(one_sided?(losses, wins), do: :regressed, else: :too_close_to_call)

  def of(%Assessment{}), do: :too_close_to_call

  @doc """
  Whether more tasks went the first way than the second, often enough to rule
  out chance.
  """
  @spec one_sided?(non_neg_integer(), non_neg_integer()) :: boolean()
  def one_sided?(toward, against),
    do: toward > against and sign_test(toward, against) <= @significance

  @doc """
  Two-sided sign test p-value: the chance of a split at least this uneven among
  the tasks that moved, if each was equally likely to go either way.

  Uses exact integer binomial tails for `wins + losses <= 1_000` and switches
  to the continuity-corrected normal approximation (`:math.erfc/1`) for larger
  counts so `2^moved` never overflows IEEE 754 float64.
  """
  @spec sign_test(non_neg_integer(), non_neg_integer()) :: float()
  def sign_test(0, 0), do: 1.0

  def sign_test(wins, losses)
      when is_integer(wins) and is_integer(losses) and wins >= 0 and losses >= 0 do
    moved = wins + losses
    k = min(wins, losses)

    if moved <= 1_000 do
      tail = binomial_tail(moved, k)
      min(1.0, max(0.0, 2 * tail / Integer.pow(2, moved)))
    else
      # Continuity-corrected two-sided normal approximation for Bin(moved, 0.5):
      # z = (moved/2 - (k + 0.5)) / (sqrt(moved)/2) = (moved - 2*k - 1) / sqrt(moved)
      z = (moved - 2 * k - 1) / :math.sqrt(moved)

      if z <= 0.0 do
        1.0
      else
        min(1.0, max(0.0, :math.erfc(z / :math.sqrt(2.0))))
      end
    end
  end

  defp binomial_tail(_n, 0), do: 1

  defp binomial_tail(n, k) do
    {sum, _c} =
      Enum.reduce(1..k//1, {1, 1}, fn i, {acc, prev} ->
        next = div(prev * (n - i + 1), i)
        {acc + next, next}
      end)

    sum
  end
end
