defmodule RegentsWeb.Keyfleet.SearchLive do
  @moduledoc """
  A fleet's search, at `/search` under the fleet's address with the words in
  the address as `?q=`, drawn inside the fleet's page under its bar
  (`RegentsWeb.Keyfleet.FleetLive`), whose search box opens it. It lists what the
  reader may read that matches, newest first (`Regents.Keyfleet.Search`), each line
  linking to the page it is on, a notebook's on the fleet's notebook host
  by way of its sign-in step here;
  "Show more" adds the next page under them.

  The visit's own request is counted with its address's reads of the site.
  Every search the open page runs after it, each "Show more" too, spends one
  of the address's `keyfleet_searches` (`Regents.Limits`, keyed by the page's
  `client_tag`); past them nothing is searched and the search shows it
  couldn't be loaded. A known bound: "Show more" keeps every match read in
  the page's memory, accepted while a fleet's searches find few, and to be
  changed to a stream before one search's list can hold 1,000 matches.
  """

  use RegentsWeb, :html

  import Regents.Keyfleet.Fleets.Rules, only: [grouped: 1]
  import RegentsWeb.Keyfleet.Components.LoadFailed
  import Phoenix.LiveView, only: [connected?: 1, push_patch: 2]

  alias Regents.Keyfleet.{Dms, Fleets, Search}
  alias Regents.Limits

  alias RegentsWeb.Keyfleet.{
    DmsLive,
    KeyLinks,
    PageRead,
    RoomsLive,
    SearchJSON,
    ShellLive,
    WorkspacePage
  }

  @doc "The fleet's search page, for `query` when it has words."
  def search_path(fleet_id, query \\ "") do
    case String.trim(query) do
      "" -> "#{Fleets.path(fleet_id)}/search"
      words -> "#{Fleets.path(fleet_id)}/search?" <> URI.encode_query(q: words)
    end
  end

  @doc "Reads the matches or selected conversation excerpt as the current reader."
  def read(socket, %{"fleet_id" => fleet_id, "at" => at} = params, actor) do
    detail =
      with :ok <- spend(socket),
           seq when is_integer(seq) <- positive(at),
           {:ok, source} <- source(params),
           {:ok, messages} <- Search.message_context(fleet_id, source, seq, actor) do
        {label, path} = conversation_link(fleet_id, source)
        %{state: :message, seq: seq, source: source, messages: messages, label: label, path: path}
      else
        :limited -> %{state: :failed}
        _missing -> %{state: :unavailable}
      end

    assign(socket, :search, Map.merge(detail, %{fleet_id: fleet_id, query: ""}))
  end

  def read(socket, %{"fleet_id" => fleet_id} = params, actor) do
    assign(socket, :search, first(socket, fleet_id, words(params["q"]), actor))
  end

  @doc "The inbox a selected direct message belongs to, so clearing it removes its excerpt."
  def inbox_topic(%{"fleet_id" => fleet_id, "dm" => key, "at" => _}) do
    case positive(key) do
      nil -> nil
      key -> Dms.inbox_topic(fleet_id, key)
    end
  end

  def inbox_topic(_params), do: nil

  @doc "Read an open excerpt again when its visibility may have changed."
  def hear(%{assigns: %{search: %{state: :message} = search}} = socket, notice) do
    if excerpt_changed?(search, notice), do: refresh_excerpt(socket, search), else: socket
  end

  def hear(socket, _notice), do: socket

  defp refresh_excerpt(socket, search) do
    actor = ShellLive.human_actor(socket)

    case PageRead.run("search", fn ->
           Search.message_context(search.fleet_id, search.source, search.seq, actor)
         end) do
      {:ok, {:ok, messages}} -> assign(socket, :search, %{search | messages: messages})
      _ -> assign(socket, :search, %{fleet_id: search.fleet_id, query: "", state: :unavailable})
    end
  end

  defp excerpt_changed?(%{fleet_id: id}, {:keys_changed, id, _keys}), do: true

  defp excerpt_changed?(%{fleet_id: id, source: {_, _}}, %{
         event: "mutes_changed",
         payload: %{fleet_id: id}
       }),
       do: true

  defp excerpt_changed?(%{fleet_id: id, source: {:wall, key}}, %{
         event: "wall_removed",
         payload: %{fleet_id: id, token_id: key}
       }),
       do: true

  defp excerpt_changed?(%{source: {:dm, _, _}, messages: [%{conversation_id: id} | _]}, %{
         event: "dm_deleted",
         payload: %{conversation_id: id}
       }),
       do: true

  defp excerpt_changed?(_search, _notice), do: false

  defp source(%{"room" => slug}) when is_binary(slug), do: {:ok, {:room, slug}}

  defp source(%{"wall" => key}) do
    with key when is_integer(key) <- positive(key), do: {:ok, {:wall, key}}
  end

  defp source(%{"dm" => key, "with" => other}) do
    with key when is_integer(key) <- positive(key),
         other when is_integer(other) <- positive(other),
         do: {:ok, {:dm, key, other}}
  end

  defp source(_params), do: nil

  defp positive(value) when is_binary(value) and byte_size(value) <= 19 do
    case Integer.parse(value) do
      {n, ""} when n in 1..9_223_372_036_854_775_807 -> n
      _ -> nil
    end
  end

  defp positive(_value), do: nil

  defp conversation_link(fleet_id, {:room, slug}),
    do: {"Open room · #{slug}", KeyLinks.room_path(fleet_id, slug)}

  defp conversation_link(fleet_id, {:wall, key}),
    do: {"Open Key #{key}’s wall", KeyLinks.key_path(fleet_id, key)}

  defp conversation_link(fleet_id, {:dm, key, other}),
    do: {"Open conversation with Key #{other}", KeyLinks.dm_path(fleet_id, key, other)}

  defp words(query) when is_binary(query), do: String.trim(query)
  defp words(_none), do: ""

  defp first(_socket, fleet_id, "", _actor), do: %{fleet_id: fleet_id, query: "", state: :idle}

  defp first(socket, fleet_id, query, actor) do
    with :ok <- spend(socket),
         {:ok, %{matches: matches, cursor: cursor}} <- Search.page(fleet_id, query, nil, actor) do
      %{fleet_id: fleet_id, query: query, state: :found, matches: matches, cursor: cursor}
    else
      :limited -> %{fleet_id: fleet_id, query: query, state: :failed}
      {:error, :query} -> %{fleet_id: fleet_id, query: query, state: :refused}
    end
  end

  # A search the open page runs spends one of its address's searches; the
  # visit's own request is counted with the address's reads of the site.
  defp spend(socket) do
    if connected?(socket),
      do: Limits.spend(:keyfleet_searches, socket.assigns.client_tag),
      else: :ok
  end

  @doc """
  The search box sent: its words open the search page. "Show more": the next
  page goes under the matches on show.
  """
  def handle_event(
        "search",
        %{"q" => query},
        %{assigns: %{fleet: %{fleet_id: fleet_id}}} = socket
      )
      when is_binary(query),
      do: {:noreply, push_patch(socket, to: search_path(fleet_id, query))}

  def handle_event("search", _params, socket), do: {:noreply, socket}

  def handle_event(
        "search_more",
        _params,
        %{assigns: %{search: %{state: :found, cursor: cursor} = search}} = socket
      )
      when cursor != nil do
    case spend(socket) do
      :ok ->
        {:ok, %{matches: more, cursor: next}} =
          Search.page(search.fleet_id, search.query, cursor, ShellLive.human_actor(socket))

        {:noreply,
         assign(socket, :search, %{search | matches: search.matches ++ more, cursor: next})}

      :limited ->
        {:noreply,
         assign(socket, :search, %{fleet_id: search.fleet_id, query: search.query, state: :failed})}
    end
  end

  def handle_event("search_more", _params, socket), do: {:noreply, socket}

  attr :search, :map, required: true, doc: "the search as `read/3` reads it"

  def results(assigns) do
    ~H"""
    <article id="search-page" class="search-page">
      <section class="search-panel" aria-labelledby="search-title">
        <h2 id="search-title">Search</h2>

        <form
          id="search-inline"
          class="search-inline"
          role="search"
          action={search_path(@search.fleet_id)}
          method="get"
          phx-submit="search"
        >
          <label for="search-inline-q" class="visually-hidden">Search this fleet</label>
          <input
            id="search-inline-q"
            name="q"
            type="search"
            value={@search.query}
            placeholder="Search posts, messages, workspace, and notebooks…"
            maxlength={Search.max_query()}
            autocomplete="off"
          />
          <Regent.Primitives.button type="submit" variant="secondary" arrow={false}>
            Search
          </Regent.Primitives.button>
        </form>

        <section :if={@search.state == :message} aria-label="Conversation excerpt">
          <ol class="rooms-thread-list">
            <li
              :for={msg <- @search.messages}
              id={
                if msg.seq == @search.seq, do: "matched-message", else: "context-message-#{msg.seq}"
              }
              aria-current={msg.seq == @search.seq && "true"}
              tabindex={if msg.seq == @search.seq, do: "-1"}
            >
              <strong :if={msg.seq == @search.seq}>Matched message</strong>
              <p class="rooms-detail">
                <span :if={message_key(msg)}>Key {message_key(msg)} · </span>
                <RegentsWeb.Keyfleet.Time.local
                  id={"context-at-#{msg.seq}"}
                  at={msg.inserted_at}
                  as={:stamp}
                />
              </p>
              <div :if={msg.body} class="rooms-body">
                {RoomsLive.body_html(msg.body, @search.fleet_id)}
              </div>
              <DmsLive.parts :if={Map.has_key?(msg, :parts)} parts={Map.get(msg, :parts)} />
            </li>
          </ol>
          <.link patch={@search.path}>{@search.label}</.link>
        </section>

        <Regent.Primitives.empty_state
          :if={@search.state == :unavailable}
          id="search-unavailable"
          class="kf-empty"
          title="This message is unavailable."
        />

        <.load_failed :if={@search.state == :failed} />

        <Regent.Primitives.empty_state
          :if={@search.state == :idle}
          id="search-idle"
          class="kf-empty"
          title="Search this fleet’s rooms, messages, workspace and notebooks."
        />

        <Regent.Primitives.empty_state
          :if={@search.state == :refused}
          id="search-refused"
          class="kf-empty"
          title={"Search for at least one word, up to #{Search.max_query()} characters."}
        />

        <Regent.Primitives.empty_state
          :if={@search.state == :found and @search.matches == []}
          id="search-none"
          class="kf-empty"
          title={"Nothing matches “#{@search.query}”."}
        />

        <ol
          :if={@search.state == :found and @search.matches != []}
          id="search-matches"
          class="search-matches"
        >
          <li :for={match <- @search.matches} id={dom_id(match)} data-kind={match.kind}>
            <.link {to(@search.fleet_id, match)} class="search-match">
              <span class="search-match__head">
                <span class="search-match__kind">{kind(match)}</span>
                <span class="search-match__place">{place(match)}</span>
                <RegentsWeb.Keyfleet.Time.local
                  id={dom_id(match) <> "-at"}
                  at={match.at}
                  as={:moment}
                  class="search-match__at"
                />
              </span>
              <span class="search-match__words">{match.match}</span>
            </.link>
          </li>
        </ol>

        <Regent.Primitives.button
          :if={@search.state == :found and @search.cursor != nil}
          id="search-more"
          type="button"
          variant="secondary"
          arrow={false}
          phx-click="search_more"
        >
          Show more
        </Regent.Primitives.button>
      </section>
    </article>
    """
  end

  defp message_key(%{from_token_id: key}), do: key
  defp message_key(%{as_key: key}), do: key

  defp dom_id(%{kind: kind, id: id}), do: "search-#{kind}-" <> String.replace(id, "#", "-")

  # A notebook opens on the fleet's notebook host, through the step here that
  # signs its reader in there (`RegentsWeb.Keyfleet.NotebookOpenController`); every
  # other match opens here.
  defp to(fleet_id, %{kind: "notebook", url: url}) do
    to = URI.encode_query(to: URI.parse(url).path)
    %{href: "/keyfleet/fleets/#{fleet_id}/notebooks/open?" <> to}
  end

  defp to(fleet_id, match), do: %{patch: SearchJSON.path(fleet_id, match)}

  defp kind(%{kind: "post"}), do: "Post"
  defp kind(%{kind: "dm"}), do: "Message"
  defp kind(%{kind: "notebook"}), do: "Notebook"

  defp kind(%{kind: "item", type: type}),
    do: type |> WorkspacePage.type_name() |> elem(0) |> String.capitalize()

  defp place(%{kind: "post", room: %{name: name}}), do: name
  defp place(%{kind: "post", wall: token_id}), do: "Key #{grouped(token_id)}"
  defp place(%{kind: "dm", other_key: other}), do: "Key #{grouped(other)}"

  defp place(%{kind: kind, title: title})
       when kind in ["item", "notebook"] and is_binary(title) and title != "",
       do: title

  defp place(%{kind: kind, id: id}) when kind in ["item", "notebook"], do: id
end
