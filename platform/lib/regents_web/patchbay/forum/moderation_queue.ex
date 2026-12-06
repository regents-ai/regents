defmodule RegentsWeb.Patchbay.Forum.ModerationQueue do
  @moduledoc """
  What the moderation page lists: the records held for a decision, the posts
  turned away before they were published (`Regents.Patchbay.Forum.PostReview`), the
  newest published threads, and the decisions on record.

  Every read goes through `Regents.Patchbay.Forum`'s code interfaces under the
  verified moderator actor checked by `RegentsWeb.Patchbay.Plugs.RequireModerator`
  or `RegentsWeb.Patchbay.Moderators`.
  """

  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.ModerationAction
  alias Regents.Patchbay.Forum.PostReview
  alias Regents.Patchbay.Forum.Reply
  alias Regents.Patchbay.Forum.Report

  @doc "Everything the page lists, read now under `moderator`."
  @spec read(term()) :: %{
          quarantined: [{:thread, Report.t()} | {:reply, Reply.t()}],
          turned_away: [PostReview.entry()],
          latest: [Report.t()],
          decisions: [ModerationAction.t()]
        }
  def read(moderator) do
    %{
      quarantined: quarantined(moderator),
      turned_away: PostReview.turned_away(),
      latest: latest(moderator),
      decisions: decisions(moderator)
    }
  end

  @doc "The threads and replies held for a decision, newest first."
  @spec quarantined(term()) :: [{:thread, Report.t()} | {:reply, Reply.t()}]
  def quarantined(moderator) do
    threads = Forum.list_quarantined_reports!(actor: moderator, load: [:site, :author])
    replies = Forum.list_quarantined_replies!(actor: moderator, load: [:author, :report])

    Enum.map(threads, &{:thread, &1}) ++ Enum.map(replies, &{:reply, &1})
  end

  @doc "The newest published threads, by their last activity."
  @spec latest(term()) :: [Report.t()]
  def latest(moderator) do
    Forum.list_latest_published_reports!(actor: moderator, load: [:site, :author])
  end

  @doc "The newest decisions on record."
  @spec decisions(term()) :: [ModerationAction.t()]
  def decisions(moderator) do
    Forum.list_recent_moderation_actions!(actor: moderator)
  end
end
