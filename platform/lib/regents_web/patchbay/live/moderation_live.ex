defmodule RegentsWeb.Patchbay.ModerationLive do
  @moduledoc """
  The moderation page's lists and the decisions made on them, where the page
  stands (`/moderation`, drawn by `RegentsWeb.Patchbay.Forum.ModerationController`).

  Only a moderator reaches it. The page's door lets them in, and the sign-in
  and the moderator list are read again before every press
  (`RegentsWeb.Patchbay.CurrentProfile`, `RegentsWeb.Patchbay.Moderators`): anyone else is
  sent to the front page and nothing is decided. Each press acts as the
  moderator as they read now: holding, putting back or removing a record
  through `Regents.Patchbay.Forum.moderate/4`, and ruling on a post turned away,
  making it an example or lifting a person's pause through
  `Regents.Patchbay.Forum.PostReview`. A press carries the row's id and nothing of
  its words.

  A decision made, the lists are read again; one refused says why beside
  what was pressed. Drawn with the page, the lists are the ones the page has
  just read (`assign_new/3` finds them in the page's assigns); a live
  connection reads them again, once.
  """
  use RegentsWeb, :live_view

  import RegentsWeb.Patchbay.Forum.BoardHTML, only: [press_refused: 1]

  import RegentsWeb.Patchbay.Forum.ModerationHTML,
    only: [
      subject_label: 1,
      subject_path: 2,
      subject_text: 1,
      turned_away_kind: 1,
      finding: 1,
      sure: 1,
      person_name: 1,
      words: 1,
      example_cut: 1,
      until: 1
    ]

  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.PostReview
  alias RegentsWeb.Patchbay.Forum.ModerationQueue

  on_mount {RegentsWeb.Patchbay.CurrentProfile, :default}
  on_mount RegentsWeb.Patchbay.Moderators

  @not_a_decision "That is not a decision this page makes."

  @impl true
  def mount(_params, _session, socket) do
    moderator = socket.assigns.current_profile

    socket =
      socket
      |> assign(refused: %{})
      |> assign_new(:quarantined, fn -> ModerationQueue.quarantined(moderator) end)
      |> assign_new(:turned_away, &PostReview.turned_away/0)
      |> assign_new(:latest, fn -> ModerationQueue.latest(moderator) end)
      |> assign_new(:decisions, fn -> ModerationQueue.decisions(moderator) end)

    {:ok, socket, layout: false}
  end

  # Hold, Put back and Remove, with the reason typed beside them.
  @impl true
  def handle_event(
        "moderate",
        %{"subject" => %{"kind" => kind, "id" => id, "action" => action} = subject},
        socket
      )
      when is_binary(kind) and is_binary(id) do
    moderator = socket.assigns.current_profile

    with {:ok, action} <- moderation_action(action),
         {:ok, record} <- fetch_subject(kind, id, moderator) do
      moderate(record, action, reason(subject["reason"]), moderator)
    end
    |> answered(socket, "#{kind}-#{id}")
  end

  # A ruling on a post turned away, its use as an example, or a lifted pause.
  def handle_event("review", %{"kind" => "post", "id" => id, "action" => action}, socket)
      when is_binary(id) do
    moderator = socket.assigns.current_profile

    case action do
      "right" -> PostReview.rule(id, :right, moderator)
      "wrong" -> PostReview.rule(id, :wrong, moderator)
      "none" -> PostReview.rule(id, :none, moderator)
      "example" -> PostReview.use_as_example(id, moderator)
      "no_example" -> PostReview.drop_example(id, moderator)
      _other -> {:error, @not_a_decision}
    end
    |> answered(socket, "post-#{id}")
  end

  def handle_event("review", %{"kind" => "person", "id" => id, "action" => "lift"}, socket)
      when is_binary(id) do
    id
    |> PostReview.lift_pause(socket.assigns.current_profile)
    |> answered(socket, "person-#{id}")
  end

  # A press that names no row has nowhere to be answered.
  def handle_event(event, _params, socket) when event in ~w(moderate review),
    do: {:noreply, socket}

  defp answered({:ok, _done}, socket, _row),
    do:
      {:noreply,
       socket
       |> assign(ModerationQueue.read(socket.assigns.current_profile))
       |> assign(refused: %{})}

  defp answered({:error, words}, socket, row),
    do: {:noreply, assign(socket, refused: %{row => words})}

  defp moderation_action("quarantine"), do: {:ok, :quarantine}
  defp moderation_action("publish"), do: {:ok, :publish}
  defp moderation_action("redact"), do: {:ok, :redact}
  defp moderation_action(_other), do: {:error, @not_a_decision}

  defp fetch_subject("thread", id, moderator),
    do: fetch_record(Forum.get_report(id, actor: moderator, not_found_error?: false))

  defp fetch_subject("reply", id, moderator),
    do: fetch_record(Forum.get_reply(id, actor: moderator, not_found_error?: false))

  defp fetch_subject(_kind, _id, _moderator),
    do: {:error, "That is not something moderation touches."}

  defp fetch_record({:ok, nil}), do: {:error, "That record does not exist."}
  defp fetch_record({:ok, record}), do: {:ok, record}
  defp fetch_record({:error, _failure}), do: {:error, "That record could not be read."}

  # The decision itself is the action's, under its own policy, as the moderator.
  defp moderate(record, action, reason, moderator) do
    case Forum.moderate(record, action, reason, moderator) do
      {:ok, updated} -> {:ok, updated}
      {:error, failure} -> {:error, refusal_message(failure)}
    end
  end

  defp refusal_message(failure) do
    case find_protected_message(failure, Forum.protected_visibility_messages()) do
      nil -> "That decision was not saved. Try again."
      message -> String.capitalize(message) <> "."
    end
  end

  defp find_protected_message(%{errors: errors}, protected) when is_list(errors) do
    Enum.find_value(errors, &find_protected_message(&1, protected))
  end

  defp find_protected_message(%{message: message}, protected) when is_binary(message) do
    if message in protected, do: message
  end

  defp find_protected_message(_other, _protected), do: nil

  defp reason(text) when is_binary(text), do: String.slice(String.trim(text), 0, 500)
  defp reason(_other), do: "No reason given."

  # A held record's row, named as its decision names it.
  defp row(kind, record), do: "#{subject_label(kind)}-#{record.id}"
end
