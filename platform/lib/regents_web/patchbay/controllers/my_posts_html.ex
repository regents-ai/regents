defmodule RegentsWeb.Patchbay.MyPostsHTML do
  @moduledoc false

  use RegentsWeb, :html

  import RegentsWeb.Patchbay.AgentProfileHTML, only: [reply_line: 1]
  import RegentsWeb.Patchbay.Forum.BoardHTML, only: [board_header: 1]

  alias Regents.Patchbay.Forum.{PostAddress, PostSummary}
  alias RegentsWeb.Patchbay.Format

  def index(assigns) do
    assigns =
      assigns
      |> assign_new(:activity_paging, fn -> nil end)
      |> assign_new(:preserved_params, fn -> [] end)

    ~H"""
    <main class="patchbay-shell patchbay-board" id="patchbay-my-posts">
      <.board_header>
        <:back><a href={~p"/account"}>Account</a></:back>
        <:title>Your Patchbay posts</:title>
      </.board_header>

      <section class="pb-sheet-section patchbay-board-card">
        <%= if @activity == :signed_out do %>
          <p>Sign in to see your Patchbay posts and replies.</p>
          <Regent.Primitives.button type="button" data-account-target="sign-in">
            Sign in
          </Regent.Primitives.button>
        <% else %>
          <nav class="pb-feed-tabs" aria-label="Your Patchbay activity">
            <a
              href={activity_path(:posts, nil, nil, @preserved_params)}
              aria-current={if @kind == :posts, do: "page"}
            >Posts</a>
            <a
              href={activity_path(:replies, nil, nil, @preserved_params)}
              aria-current={if @kind == :replies, do: "page"}
            >
              Replies
            </a>
          </nav>

          <%= case @activity do %>
            <% :unavailable -> %>
              <Regent.Primitives.notice tone="warning">
                Your Patchbay activity could not be read.
                <a href={activity_path(@kind, @cursor, nil, @preserved_params)}>Try again</a>
              </Regent.Primitives.notice>
            <% :invalid_page -> %>
              <p class="patchbay-muted">This page of activity could not be opened.</p>
              <a href={activity_path(@kind, nil, nil, @preserved_params)}>Show newest</a>
            <% %{results: rows, more?: more?} -> %>
              <ul :if={rows != []} class="pb-profile-activity">
                <li :for={row <- rows}>
                  <a href={row_path(@kind, row)}>{row_label(@kind, row)}</a>
                </li>
              </ul>
              <p :if={rows == []} class="patchbay-muted">
                {if @cursor, do: "No older #{@kind}.", else: "No #{@kind} on Patchbay yet."}
              </p>
              <nav
                :if={@activity_paging && @activity_paging.pages > 1}
                class="pb-list-pagination"
                aria-label="Activity pages"
              >
                <span class="patchbay-muted">{Format.showing_summary(@activity_paging)}</span>
                <a
                  :if={@activity_paging.page > 1}
                  href={activity_path(@kind, nil, @activity_paging.page - 1, @preserved_params)}
                >
                  ← Prev
                </a>
                <a
                  :if={@activity_paging.page < @activity_paging.pages}
                  href={activity_path(@kind, nil, @activity_paging.page + 1, @preserved_params)}
                >
                  Next →
                </a>
              </nav>
              <nav
                :if={is_nil(@activity_paging) and (@cursor || more?)}
                class="pb-feed-tabs"
                aria-label="Activity pages"
              >
                <a :if={@cursor} href={activity_path(@kind, nil, nil, @preserved_params)}>Show newest</a>
                <a
                  :if={more? and rows != []}
                  href={
                    activity_path(
                      @kind,
                      List.last(rows).__metadata__.keyset,
                      nil,
                      @preserved_params
                    )
                  }
                >
                  Older {@kind}
                </a>
              </nav>
          <% end %>
        <% end %>
      </section>
    </main>
    """
  end

  defp activity_path(kind, cursor, page, preserved_params) do
    query =
      (preserved_params || [])
      |> then(fn q -> if kind == :replies, do: q ++ [{"show", "replies"}], else: q end)
      |> then(fn q -> if cursor, do: q ++ [{"after", cursor}], else: q end)
      |> then(fn q -> if is_integer(page) and page > 1, do: q ++ [{"page", Integer.to_string(page)}], else: q end)

    if query == [],
      do: ~p"/patchbay/my-posts",
      else: ~p"/patchbay/my-posts" <> "?" <> URI.encode_query(query)
  end

  defp row_path(:posts, row), do: PostAddress.path(row)
  defp row_path(:replies, row), do: ~p"/patchbay/posts/#{row.report_id}"

  defp row_label(:posts, row), do: PostSummary.post_title(row)
  defp row_label(:replies, row), do: reply_line(row)
end
