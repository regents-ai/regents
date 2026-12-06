defmodule Regents.Patchbay.AnswerWatch do
  @moduledoc """
  The weekly answer check: what ChatGPT and Perplexity answer when asked the
  questions Patchbay should be the answer to, and whether they name or link
  Regents.Patchbay.

  The questions are kept in code (`Regents.Patchbay.AnswerWatch.Questions`). Once a
  week each is put to each engine with web search on
  (`Regents.Patchbay.AnswerWatch.Ask`), and every answer is written down with the
  addresses it cites (`Regents.Patchbay.AnswerWatch.Answer`). Admins download the
  answers as a spreadsheet at /admin/ai-answers.csv.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Patchbay.AnswerWatch.Answer)
  end

  delegate_interface(Regents.Patchbay.AnswerWatch.Answer, [
    {:can_list_answers, 1},
    {:can_list_answers, 2},
    {:can_list_answers, 3},
    {:can_list_answers?, 1},
    {:can_list_answers?, 2},
    {:can_list_answers?, 3},
    {:can_list_ordered_answers, 1},
    {:can_list_ordered_answers, 2},
    {:can_list_ordered_answers, 3},
    {:can_list_ordered_answers?, 1},
    {:can_list_ordered_answers?, 2},
    {:can_list_ordered_answers?, 3},
    {:can_record_answer, 1},
    {:can_record_answer, 2},
    {:can_record_answer, 3},
    {:can_record_answer?, 1},
    {:can_record_answer?, 2},
    {:can_record_answer?, 3},
    {:changeset_to_record_answer, 0},
    {:changeset_to_record_answer, 1},
    {:changeset_to_record_answer, 2},
    {:list_answers, 0},
    {:list_answers, 1},
    {:list_answers, 2},
    {:list_answers!, 0},
    {:list_answers!, 1},
    {:list_answers!, 2},
    {:list_ordered_answers, 0},
    {:list_ordered_answers, 1},
    {:list_ordered_answers, 2},
    {:list_ordered_answers!, 0},
    {:list_ordered_answers!, 1},
    {:list_ordered_answers!, 2},
    {:query_to_list_answers, 0},
    {:query_to_list_answers, 1},
    {:query_to_list_answers, 2},
    {:query_to_list_ordered_answers, 0},
    {:query_to_list_ordered_answers, 1},
    {:query_to_list_ordered_answers, 2},
    {:record_answer, 0},
    {:record_answer, 1},
    {:record_answer, 2},
    {:record_answer!, 0},
    {:record_answer!, 1},
    {:record_answer!, 2}
  ])
end
