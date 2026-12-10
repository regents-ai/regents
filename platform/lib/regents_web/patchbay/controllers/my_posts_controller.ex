defmodule RegentsWeb.Patchbay.MyPostsController do
  @moduledoc "The signed-in owner's own published Patchbay posts and replies."

  use RegentsWeb, :controller

  require Logger

  alias Regents.Patchbay.{Forum, Members}
  alias RegentsWeb.Live.Session
  alias RegentsWeb.Patchbay.{BreakUiFixtures, Format, MyPostsHTML}
  alias RegentsWeb.Showcase.BreakUi

  @page_size 25

  def index(conn, params) do
    account = conn.assigns[:current_human_account]
    kind = if params["show"] == "replies", do: :replies, else: :posts
    cursor = params["after"]
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(conn), else: :demo

    raw_activity =
      if break_ui_mode != :demo,
        do: BreakUiFixtures.my_posts_activity(break_ui_mode, kind),
        else: activity(account, kind, cursor)

    {activity, activity_paging} =
      case raw_activity do
        %{results: rows} = page when is_list(rows) and length(rows) > @page_size ->
          paging = Format.paginate_list(rows, params["page"], @page_size)
          {%{page | results: paging.items, more?: false}, paging}

        other ->
          {other, nil}
      end

    preserved_params = preserved_my_posts_params(conn, params)

    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> put_resp_header("x-robots-tag", "noindex")
    |> put_status(status(activity))
    |> put_view(html: MyPostsHTML)
    |> assign(:account_control, Session.account_control_for(account))
    |> assign(:page_title, "Your Patchbay posts")
    |> assign(:page_description, "Read the Patchbay posts and replies from your account.")
    |> render(:index,
      kind: kind,
      cursor: cursor,
      activity: activity,
      activity_paging: activity_paging,
      preserved_params: preserved_params
    )
  end

  defp preserved_my_posts_params(conn, params) do
    []
    |> then(fn list ->
      if BreakUi.enabled?() and is_binary(params["data"]) and params["data"] != "",
        do: list ++ [{"data", params["data"]}],
        else: list
    end)
    |> then(fn list ->
      if BreakUi.enabled?() and BreakUi.rtl?(conn),
        do: list ++ [{"dir", "rtl"}],
        else: list
    end)
  end

  defp activity(nil, _kind, _cursor), do: :signed_out

  defp activity(%{id: id, privy_user_id: privy_id}, kind, cursor) do
    with {:ok, options} <- page_options(cursor),
         {:ok, profile} <- Members.get_profile_by_privy_user_id(privy_id),
         {:ok, page} <- list(kind, profile && profile.id, id, options) do
      page
    else
      :invalid_page ->
        :invalid_page

      {:error, %Ash.Error.Invalid{errors: errors}} ->
        if Enum.any?(errors, &match?(%Ash.Error.Page.InvalidKeyset{}, &1)),
          do: :invalid_page,
          else: unavailable()

      {:error, _error} ->
        unavailable()
    end
  end

  defp page_options(nil), do: {:ok, [limit: 25]}

  defp page_options(cursor) when is_binary(cursor) and byte_size(cursor) in 1..512,
    do: {:ok, [limit: 25, after: cursor]}

  defp page_options(_cursor), do: :invalid_page

  defp list(:posts, profile_id, account_id, page),
    do: Forum.list_reports_for_account(profile_id, account_id, page: page, load: [:site])

  defp list(:replies, profile_id, account_id, page),
    do: Forum.list_replies_for_account(profile_id, account_id, page: page)

  defp status(:unavailable), do: :service_unavailable
  defp status(:invalid_page), do: :bad_request
  defp status(_activity), do: :ok

  defp unavailable do
    Logger.warning("Patchbay account activity could not be read")
    :unavailable
  end
end
