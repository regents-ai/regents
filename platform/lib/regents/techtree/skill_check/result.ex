defmodule Regents.Techtree.SkillCheck.Result do
  @moduledoc """
  One Techtree Skill Check result as `/techtree/skill-check` draws it, read from
  a decoded `techtree.forge-comparison.v1alpha5` file: the comparison the
  Forge writes, the same tasks run by the same agent without the Skill
  and with it.

  Only that contract is read. Every field the page draws must be there with the
  type the contract gives it, and a value the contract lets be empty (a mean
  with nothing graded, a reward the agent never earned, a Baseline with no
  Skill) is kept empty. Any other file is not a result (`:error`). Everything
  read is the file's own text: the page escapes it and nothing here trusts it.

  The tasks come held-out first, then study, each in the file's order.
  """

  @schema_version "techtree.forge-comparison.v1alpha5"
  @digest ~r/\Asha256:[0-9a-f]{64}\z/

  @verdicts %{
    "improved" => :improved,
    "regressed" => :regressed,
    "no_difference" => :no_difference,
    "mixed" => :mixed,
    "inconclusive" => :inconclusive
  }

  @results %{"win" => :win, "loss" => :loss, "tie" => :tie, "unresolved" => :unresolved}

  @outcomes %{
    "graded" => :graded,
    "agent_timed_out" => :agent_timed_out,
    "agent_failed" => :agent_failed,
    "outputs_rejected" => :outputs_rejected,
    "verifier_timed_out" => :verifier_timed_out,
    "no_verdict" => :no_verdict
  }

  @type verdict :: :improved | :regressed | :no_difference | :mixed | :inconclusive
  @type outcome ::
          :graded
          | :agent_timed_out
          | :agent_failed
          | :outputs_rejected
          | :verifier_timed_out
          | :no_verdict
  @type skill :: %{name: String.t(), digest: String.t()}
  @type counts :: %{
          wins: non_neg_integer(),
          losses: non_neg_integer(),
          ties: non_neg_integer(),
          unresolved: non_neg_integer(),
          graded: non_neg_integer(),
          planned: non_neg_integer()
        }
  @type arm :: %{
          mean_reward: float() | nil,
          agent_seconds: float(),
          api_calls: non_neg_integer() | nil,
          total_tokens: non_neg_integer() | nil
        }
  @type part :: %{
          verdict: verdict(),
          baseline_mean_reward: float() | nil,
          candidate_mean_reward: float() | nil,
          mean_delta: float() | nil,
          counts: counts()
        }
  @type side :: %{reward: float() | nil, outcome: outcome() | nil}
  @type task :: %{
          task_id: String.t(),
          part: :held_out | :study | nil,
          attempt: pos_integer(),
          baseline: side(),
          candidate: side(),
          result: :win | :loss | :tie | :unresolved
        }
  @type regression :: %{
          task_id: String.t(),
          attempts_lost: [pos_integer()],
          attempts_won: [pos_integer()]
        }
  @type t :: %{
          skill: skill(),
          baseline_skill: skill() | nil,
          verdict: verdict(),
          summary: String.t(),
          created_at: DateTime.t(),
          baseline: arm(),
          candidate: arm(),
          mean_delta: float() | nil,
          counts: counts(),
          repetitions: pos_integer(),
          held_out: part(),
          study: part(),
          tasks: [task()],
          not_established: [String.t()],
          regressions: [regression()],
          controlled: boolean(),
          violations: [String.t()],
          records: %{
            comparison_id: String.t(),
            baseline_run_id: String.t(),
            candidate_run_id: String.t(),
            collection_id: String.t(),
            collection_digest: String.t(),
            membership_digest: String.t(),
            baseline_setup: String.t(),
            candidate_setup: String.t()
          }
        }

  defguardp count?(value) when is_integer(value) and value >= 0
  defguardp reward?(value) when is_number(value) or is_nil(value)
  defguardp count_or_nil?(value) when count?(value) or is_nil(value)

  @doc """
  The result in `data`, a decoded JSON file, or `:error` when it is not a
  `#{@schema_version}` file with every field the page draws.
  """
  @spec parse(term()) :: {:ok, t()} | :error
  def parse(
        %{
          "schema_version" => @schema_version,
          "created_at" => created_at,
          "baseline_skill" => baseline_skill,
          "candidate_skill" => candidate_skill,
          "comparability" => %{"controlled" => controlled, "violations" => violations},
          "baseline" => baseline,
          "candidate" => candidate,
          "pairs" => pairs,
          "mean_delta" => mean_delta,
          "repetitions" => repetitions,
          "verdict" => verdict,
          "regressions" => regressions,
          "study" => study,
          "held_out" => held_out,
          "summary" => summary,
          "not_established" => not_established
        } = data
      )
      when is_binary(created_at) and is_boolean(controlled) and reward?(mean_delta) and
             is_integer(repetitions) and repetitions >= 1 and is_map_key(@verdicts, verdict) and
             is_binary(summary) do
    with true <- non_empty_text?(summary),
         {:ok, created_at, 0} <- DateTime.from_iso8601(created_at),
         {:ok, skill} <- skill(candidate_skill),
         {:ok, baseline_skill} <- baseline_skill(baseline_skill),
         {:ok, baseline} <- arm(baseline),
         {:ok, candidate} <- arm(candidate),
         {:ok, counts} <- counts(data),
         true <-
           counts.graded == 0 or
             nil not in [baseline.mean_reward, candidate.mean_reward, mean_delta],
         {:ok, held_out, held_out_ids} <- part(held_out),
         {:ok, study, study_ids} <- part(study),
         {:ok, tasks} <- each(pairs, &task(&1, held_out_ids, study_ids)),
         true <- length(tasks) == counts.planned,
         {:ok, regressions} <- each(regressions, &regression/1),
         {:ok, violations} <- texts(violations),
         {:ok, not_established} <- texts(not_established),
         {:ok, records} <- records(data) do
      {:ok,
       %{
         skill: skill,
         baseline_skill: baseline_skill,
         verdict: Map.fetch!(@verdicts, verdict),
         summary: summary,
         created_at: created_at,
         baseline: baseline,
         candidate: candidate,
         mean_delta: to_float(mean_delta),
         counts: counts,
         repetitions: repetitions,
         held_out: held_out,
         study: study,
         tasks: Enum.sort_by(tasks, &order(&1.part)),
         not_established: not_established,
         regressions: regressions,
         controlled: controlled,
         violations: violations,
         records: records
       }}
    else
      _other -> :error
    end
  end

  def parse(_data), do: :error

  defp records(%{
         "comparison_id" => comparison_id,
         "baseline_run_id" => baseline_run_id,
         "candidate_run_id" => candidate_run_id,
         "tasks_from" => %{
           "collection_id" => collection_id,
           "collection_digest" => collection_digest,
           "membership_digest" => membership_digest
         },
         "comparability" => %{
           "baseline_configuration_digest" => baseline_setup,
           "candidate_configuration_digest" => candidate_setup
         }
       }) do
    records = %{
      comparison_id: comparison_id,
      baseline_run_id: baseline_run_id,
      candidate_run_id: candidate_run_id,
      collection_id: collection_id,
      collection_digest: collection_digest,
      membership_digest: membership_digest,
      baseline_setup: baseline_setup,
      candidate_setup: candidate_setup
    }

    with {:ok, _values} <-
           texts([comparison_id, baseline_run_id, candidate_run_id, collection_id]),
         true <-
           Enum.all?(
             [collection_digest, membership_digest, baseline_setup, candidate_setup],
             &digest?/1
           ) do
      {:ok, records}
    else
      _other -> :error
    end
  end

  defp records(_data), do: :error

  defp skill(%{"name" => name, "digest" => digest}) do
    if non_empty_text?(name) and digest?(digest),
      do: {:ok, %{name: name, digest: digest}},
      else: :error
  end

  defp skill(_skill), do: :error

  defp baseline_skill(nil), do: {:ok, nil}
  defp baseline_skill(skill), do: skill(skill)

  defp arm(%{
         "mean_reward" => mean_reward,
         "agent_seconds" => agent_seconds,
         "api_calls" => api_calls,
         "total_tokens" => total_tokens
       })
       when reward?(mean_reward) and is_number(agent_seconds) and agent_seconds >= 0 and
              count_or_nil?(api_calls) and count_or_nil?(total_tokens) do
    {:ok,
     %{
       mean_reward: to_float(mean_reward),
       agent_seconds: to_float(agent_seconds),
       api_calls: api_calls,
       total_tokens: total_tokens
     }}
  end

  defp arm(_arm), do: :error

  defp counts(%{
         "wins" => wins,
         "losses" => losses,
         "ties" => ties,
         "unresolved" => unresolved,
         "pairs_graded" => graded,
         "pairs_planned" => planned
       })
       when count?(wins) and count?(losses) and count?(ties) and count?(unresolved) and
              count?(graded) and count?(planned) and graded <= planned and
              wins + losses + ties == graded and graded + unresolved == planned do
    {:ok,
     %{
       wins: wins,
       losses: losses,
       ties: ties,
       unresolved: unresolved,
       graded: graded,
       planned: planned
     }}
  end

  defp counts(_counts), do: :error

  defp part(
         %{
           "task_ids" => task_ids,
           "verdict" => verdict,
           "baseline_mean_reward" => baseline_mean_reward,
           "candidate_mean_reward" => candidate_mean_reward,
           "mean_delta" => mean_delta
         } = part
       )
       when is_list(task_ids) and is_map_key(@verdicts, verdict) and
              reward?(baseline_mean_reward) and reward?(candidate_mean_reward) and
              reward?(mean_delta) do
    with {:ok, task_ids} <- texts(task_ids),
         {:ok, counts} <- counts(part),
         true <-
           counts.graded == 0 or
             nil not in [baseline_mean_reward, candidate_mean_reward, mean_delta] do
      {:ok,
       %{
         verdict: Map.fetch!(@verdicts, verdict),
         baseline_mean_reward: to_float(baseline_mean_reward),
         candidate_mean_reward: to_float(candidate_mean_reward),
         mean_delta: to_float(mean_delta),
         counts: counts
       }, MapSet.new(task_ids)}
    else
      _other -> :error
    end
  end

  defp part(_part), do: :error

  defp task(
         %{
           "task_id" => task_id,
           "attempt" => attempt,
           "baseline_outcome" => baseline_outcome,
           "baseline_reward" => baseline_reward,
           "candidate_outcome" => candidate_outcome,
           "candidate_reward" => candidate_reward,
           "result" => result
         },
         held_out_ids,
         study_ids
       )
       when is_binary(task_id) and is_integer(attempt) and attempt >= 1 and
              reward?(baseline_reward) and reward?(candidate_reward) and
              is_map_key(@results, result) do
    with true <- non_empty_text?(task_id),
         {:ok, baseline_outcome} <- outcome(baseline_outcome),
         {:ok, candidate_outcome} <- outcome(candidate_outcome) do
      {:ok,
       %{
         task_id: task_id,
         part: task_part(task_id, held_out_ids, study_ids),
         attempt: attempt,
         baseline: %{reward: to_float(baseline_reward), outcome: baseline_outcome},
         candidate: %{reward: to_float(candidate_reward), outcome: candidate_outcome},
         result: Map.fetch!(@results, result)
       }}
    else
      _other -> :error
    end
  end

  defp task(_pair, _held_out_ids, _study_ids), do: :error

  defp task_part(task_id, held_out_ids, study_ids) do
    cond do
      MapSet.member?(held_out_ids, task_id) -> :held_out
      MapSet.member?(study_ids, task_id) -> :study
      true -> nil
    end
  end

  defp order(:held_out), do: 0
  defp order(:study), do: 1
  defp order(nil), do: 2

  defp outcome(nil), do: {:ok, nil}
  defp outcome(outcome) when is_map_key(@outcomes, outcome), do: {:ok, @outcomes[outcome]}
  defp outcome(_outcome), do: :error

  defp regression(%{
         "task_id" => task_id,
         "attempts_lost" => [_ | _] = attempts_lost,
         "attempts_won" => attempts_won
       })
       when is_binary(task_id) and is_list(attempts_won) do
    if non_empty_text?(task_id) and
         Enum.all?(attempts_lost ++ attempts_won, &(is_integer(&1) and &1 >= 1)),
       do: {:ok, %{task_id: task_id, attempts_lost: attempts_lost, attempts_won: attempts_won}},
       else: :error
  end

  defp regression(_regression), do: :error

  defp texts(values) when is_list(values) do
    if Enum.all?(values, &non_empty_text?/1), do: {:ok, values}, else: :error
  end

  defp texts(_values), do: :error

  defp non_empty_text?(value) when is_binary(value), do: String.trim(value) != ""
  defp non_empty_text?(_value), do: false

  defp digest?(value) when is_binary(value), do: Regex.match?(@digest, value)
  defp digest?(_value), do: false

  defp to_float(nil), do: nil
  defp to_float(value) when is_number(value), do: value / 1

  defp each(values, read) when is_list(values) do
    Enum.reduce_while(values, {:ok, []}, fn value, {:ok, read_so_far} ->
      case read.(value) do
        {:ok, item} -> {:cont, {:ok, [item | read_so_far]}}
        :error -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, items} -> {:ok, Enum.reverse(items)}
      :error -> :error
    end
  end

  defp each(_values, _read), do: :error
end
