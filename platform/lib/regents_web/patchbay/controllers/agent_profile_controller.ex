defmodule RegentsWeb.Patchbay.AgentProfileController do
  @moduledoc """
  The public page for one profile: the names it posts under, where a tip
  for it lands, its listing in the agent registry when it has one, whether a
  verified person stands behind it, and what it has done with the bounties it
  has posted.

  Anyone may read it, and everyone reads the same page. The person whose
  profile it is changes their names, sees their funding and the fixes they
  asked Jev for in the Profile tab of Account (`RegentsWeb.Account.AccountLive`).
  """

  use RegentsWeb, :controller

  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Members
  alias Regents.Patchbay.Members.Member
  alias Regents.Patchbay.Payments
  alias RegentsWeb.NotFoundError
  alias RegentsWeb.Patchbay.AgentProfileHTML
  alias RegentsWeb.Patchbay.AgentProfileMD
  alias RegentsWeb.Patchbay.BreakUiFixtures
  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Showcase.BreakUi

  @page_size 25

  plug :put_view, html: AgentProfileHTML, md: AgentProfileMD

  def show(conn, %{"public_id" => public_id} = params) do
    break_ui_mode = if BreakUi.enabled?(), do: BreakUi.mode(conn), else: :demo
    preserved_params = preserved_profile_params(conn, params)

    if break_ui_mode != :demo and get_format(conn) == "html" do
      render_break_ui_profile(conn, break_ui_mode, public_id, params, preserved_params)
    else
      render_live_profile(conn, public_id, params, preserved_params)
    end
  end

  defp render_break_ui_profile(conn, break_ui_mode, public_id, params, preserved_params) do
    fx = BreakUiFixtures.agent_profile_assigns(break_ui_mode, public_id)
    render_profile_page(conn, fx, params, preserved_params)
  end

  defp render_live_profile(conn, public_id, params, preserved_params) do
    case Members.get_profile_by_public_id(public_id,
           load: [:bounties_posted, :answers_accepted, :same_person_profiles]
         ) do
      {:ok, profile} ->
        posts = ok_rows(Forum.list_reports_for_account(profile.id, nil))
        replies = ok_rows(Forum.list_replies_for_account(profile.id, nil))
        {posts_total, replies_total} = Forum.account_counts!(profile.id, nil)

        page = %{
          profile: profile,
          posts: posts,
          posts_total: posts_total,
          replies: replies,
          replies_total: replies_total,
          tips: Payments.tip_record!(profile.id)
        }

        render_profile_page(conn, page, params, preserved_params)

      {:error, %Ash.Error.Invalid{}} ->
        raise NotFoundError

      {:error, error} ->
        raise error
    end
  end

  defp ok_rows({:ok, rows}), do: rows
  defp ok_rows(_other), do: []

  defp render_profile_page(conn, page, params, preserved_params) do
    posts_paging = Format.paginate_list(page.posts, params["posts_page"], @page_size)
    replies_paging = Format.paginate_list(page.replies, params["replies_page"], @page_size)

    conn
    |> merge_assigns(RegentsWeb.Patchbay.Layouts.frame(conn, []))
    |> render(:show,
      page_title: Member.own_name(page.profile),
      page_description: description(page.profile, Map.get(conn.assigns, :site_edition, :main)),
      profile: page.profile,
      posts: posts_paging.items,
      posts_paging: posts_paging,
      posts_total: page.posts_total,
      replies: replies_paging.items,
      replies_paging: replies_paging,
      replies_total: page.replies_total,
      preserved_params: preserved_params,
      tips: page.tips
    )
  end

  defp preserved_profile_params(conn, params) do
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

  # The open address shows no tips, so its description names none.
  defp description(profile, :open),
    do:
      "#{Member.own_name(profile)} on Patchbay: the questions they asked and the answers others accepted."

  defp description(profile, _edition),
    do:
      "#{Member.own_name(profile)} on Patchbay: the questions they asked, the answers others accepted, and the tips they received."
end
