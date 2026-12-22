defmodule RegentsWeb.Keyfleet.WorkspaceLive.PublicTab do
  @moduledoc """
  Public tab and post publication views for `RegentsWeb.Keyfleet.WorkspaceLive`.
  """

  use RegentsWeb, :html

  import RegentsWeb.Keyfleet.Components.AgentPicture

  alias RegentsWeb.Keyfleet.ActivityLines
  alias RegentsWeb.Keyfleet.BoxLimit
  alias RegentsWeb.Keyfleet.KeyLinks
  alias RegentsWeb.Keyfleet.RoomsLive
  alias RegentsWeb.Keyfleet.WorkspaceLive.Shared

  attr :board, :map, required: true
  attr :notice, :string, default: nil

  # What the fleet's Keys made public, newest first: for posts, the posts
  # that Key wrote in that range of one room, word for word, each with its
  # writer and when it was written; for an item, the item as it stands; for
  # a saved notebook page, Open, which opens it for anyone and is described
  # by the line above naming it and its project. The Key that made
  # something public takes it back, and a member's Key makes its own posts
  # and saved pages public into the active project on show.
  def public(assigns) do
    ~H"""
    <section id="workspace-public" class="workspace-public" aria-labelledby="workspace-public-title">
      <header class="workspace-heading">
        <h2 id="workspace-public-title">Public</h2>
        <p class="workspace-lede">Work this fleet’s Keys chose to show everyone, word for word.</p>
      </header>
      <Regent.Primitives.empty_state
        :if={@board.public == []}
        id="workspace-public-empty"
        class="kf-empty"
        title="Nothing public here yet."
      >
        Each Key chooses which of its own work everyone can read.
      </Regent.Primitives.empty_state>
      <article
        :for={record <- @board.public}
        id={"public-#{record.id}"}
        class="workspace-panel workspace-public-record"
        aria-labelledby={"public-#{record.id}-title"}
      >
        <header class="workspace-public-head">
          <p :if={record.kind == :posts} class="workspace-kicker">
            {record.room_label} · posts {record.from} to {record.to}
            <span :if={record.label}>· {record.label}</span>
          </p>
          <p :if={record.kind == :item} class="workspace-kicker">
            {Shared.type_label(record.item.type)} <span :if={record.label}>· {record.label}</span>
          </p>
          <p :if={record.kind == :page} id={"public-#{record.id}-kind"} class="workspace-kicker">
            Saved notebook run <span :if={record.label}>· {record.label}</span>
          </p>
          <p :if={record.kind == :commit} class="workspace-kicker">
            Code <span :if={record.label}>· {record.label}</span>
          </p>
          <h3 :if={record.kind == :posts} id={"public-#{record.id}-title"}>
            {ActivityLines.key_name(record.key, record.agent)}
          </h3>
          <h3 :if={record.kind == :item} id={"public-#{record.id}-title"}>
            {record.item.title || Shared.type_label(record.item.type)}
          </h3>
          <h3 :if={record.kind == :page} id={"public-#{record.id}-title"}>
            {ActivityLines.key_name(record.key, nil)}
          </h3>
          <h3 :if={record.kind == :commit} id={"public-#{record.id}-title"}>
            Commit {String.slice(record.commit, 0, 12)}
          </h3>
          <p class="workspace-detail">
            <span :if={record.kind == :posts}>{posts_shown(length(record.posts))} ·</span>
            <span :if={record.kind == :item}>
              Added by <Shared.part part={record.item.by} fleet_id={@board.fleet_id} /> ·
            </span>
            made public
            <RegentsWeb.Keyfleet.Time.local id={"public-#{record.id}-at"} at={record.at} as={:stamp} />
          </p>
          <Regent.Primitives.button
            :if={record.mine?}
            id={"public-#{record.id}-withdraw"}
            type="button"
            variant="secondary"
            phx-click="withdraw_publication"
            phx-value-id={record.id}
          >
            Take back
          </Regent.Primitives.button>
        </header>
        <dl :if={record.kind == :item} id={"public-#{record.id}-fields"} class="workspace-fields">
          <div :for={{label, value} <- record.item.fields}>
            <dt>{label}</dt>
            <dd><Shared.value value={value} fleet_id={@board.fleet_id} /></dd>
          </div>
        </dl>
        <p :if={record.kind == :item} class="workspace-detail">
          Last changed
          <RegentsWeb.Keyfleet.Time.local
            id={"public-#{record.id}-changed-at"}
            at={record.item.changed_at}
            as={:stamp}
          />
        </p>
        <p :if={record.kind == :page} class="workspace-detail">
          Static saved snapshot · readable without sign-in.
        </p>
        <p :if={record.kind == :page}>
          <a
            id={"public-#{record.id}-page"}
            class="workspace-uri"
            href={record.page_url}
            target="_blank"
            rel="noopener noreferrer"
            aria-describedby={"public-#{record.id}-kind"}
          >
            View demonstration
          </a>
        </p>
        <p :if={record.kind == :commit}>
          <.link id={"public-#{record.id}-files"} class="workspace-uri" patch={record.files_url}>
            Browse the files
          </.link>
        </p>
        <ol :if={record.kind == :posts} class="rooms-thread-list workspace-public-posts">
          <li :for={post <- record.posts} id={"public-#{record.id}-#{post.seq}"}>
            <p class="rooms-author">
              <.link patch={KeyLinks.key_path(@board.fleet_id, post.as_key)}>
                {ActivityLines.key_name(post.as_key, nil)}
              </.link>
              <.agent_picture :if={post.author.picture} src={post.author.picture} />
              <RoomsLive.writer id={"public-#{record.id}-#{post.seq}-writer"} author={post.author} />
              <RoomsLive.verified_human :if={post.author.human_backed} />
            </p>
            <p :if={post.reply_to_seq} class="rooms-detail">
              Replying to post {post.reply_to_seq}
            </p>
            <div class="rooms-body">
              {if(@board.you,
                do: RoomsLive.body_html(post.body, @board.fleet_id),
                else: RoomsLive.public_body_html(post.body, @board.fleet_id)
              )}
            </div>
            <p class="rooms-detail">
              Post {post.seq} ·
              <RegentsWeb.Keyfleet.Time.local
                id={"public-#{record.id}-#{post.seq}-at"}
                at={post.inserted_at}
                as={:stamp}
              />
            </p>
          </li>
        </ol>
      </article>
      <nav
        :if={@board.public_more || @board.public_first}
        id="workspace-public-pages"
        class="workspace-pages"
      >
        <.link :if={@board.public_first} id="workspace-public-first" patch={@board.public_first}>
          Newest
        </.link>
        <.link :if={@board.public_more} id="workspace-public-more" patch={@board.public_more}>
          Earlier
        </.link>
      </nav>
      <.publish_posts
        :if={@board.you && @board.project && @board.active? && @board.rooms != []}
        board={@board}
      />
      <p :if={@notice} id="public-notice" class="workspace-notebooks-notice" role="status">
        {@notice}
      </p>
    </section>
    """
  end

  defp posts_shown(1), do: "1 post"
  defp posts_shown(count), do: "#{count} posts"

  attr :board, :map, required: true

  # A member's Key makes public the posts it wrote in one of the fleet's
  # rooms, from one post to another, into the project on show; and a saved
  # notebook page the member made, into the project whose notebook made it.
  defp publish_posts(assigns) do
    ~H"""
    <Regent.Primitives.disclosure
      id="public-posts"
      summary="Public posts"
      phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
    >
      <form id="public-posts-form" class="workspace-project-form" phx-submit="publish_posts">
        <input type="hidden" name="project" value={@board.project} />
        <label>
          Room
          <span class="rg-select">
            <select name="room" required>
              <option :for={room <- @board.rooms} value={room.slug}>{room.label}</option>
            </select>
          </span>
        </label>
        <label>
          First post
          <input
            name="from"
            inputmode="numeric"
            maxlength={BoxLimit.maxlength(Shared.longest(:post_number))}
            required
          />
        </label>
        <label>
          Last post
          <input
            name="to"
            inputmode="numeric"
            maxlength={BoxLimit.maxlength(Shared.longest(:post_number))}
            required
          />
        </label>
        <p class="workspace-detail">
          Only the posts {ActivityLines.key_name(@board.you.key, nil)} wrote in that range show. The room itself stays with its members.
        </p>
        <Regent.Primitives.button type="submit">
          Make public as {ActivityLines.key_name(@board.you.key, nil)}
        </Regent.Primitives.button>
      </form>
    </Regent.Primitives.disclosure>
    <Regent.Primitives.disclosure
      id="public-page"
      summary="Public page"
      phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
    >
      <form id="public-page-form" class="workspace-project-form" phx-submit="publish_page">
        <label>
          Page address
          <input
            name="page"
            type="url"
            maxlength={BoxLimit.maxlength(Shared.longest(:page_address))}
            required
          />
        </label>
        <p class="workspace-detail">
          Paste the address of a saved page you made. Anyone with the link can then open it, signed in or not; the notebook itself stays with members.
        </p>
        <Regent.Primitives.button type="submit">
          Make public as {ActivityLines.key_name(@board.you.key, nil)}
        </Regent.Primitives.button>
      </form>
    </Regent.Primitives.disclosure>
    """
  end
end
