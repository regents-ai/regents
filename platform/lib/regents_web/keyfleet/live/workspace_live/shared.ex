defmodule RegentsWeb.Keyfleet.WorkspaceLive.Shared do
  @moduledoc """
  Shared UI components and formatting helpers used across `WorkspaceLive` and
  its four workspace tabs (`ProjectTab`, `DocsTab`, `CodeTab`, `PublicTab`).
  """

  use RegentsWeb, :html

  import RegentsWeb.Keyfleet.Components.LoadFailed

  alias Regents.Keyfleet.Fleets.Presets
  alias RegentsWeb.Keyfleet.ActivityLines
  alias RegentsWeb.Keyfleet.Components.Shell
  alias RegentsWeb.Keyfleet.KeyLinks
  alias RegentsWeb.Keyfleet.ProjectPage
  alias RegentsWeb.Keyfleet.WorkspacePage

  def title(projects, name), do: Enum.find_value(projects, &(&1.name == name && &1.title))

  def graph_filter(filter),
    do: %{filter | view: :graph, type: nil, owner: nil, goal: nil, archived?: false}

  # Who holds a project: one Key, or the whole fleet for a shared one.
  def holder(nil), do: "Shared"
  def holder(key), do: ActivityLines.key_name(key, nil)

  attr :id, :string, required: true
  attr :at, :map, required: true, doc: "the arrangement shown, its `arrange` and `every`"
  attr :to, :any, required: true, doc: "the path showing the arrangement it is given"

  # How a tree canvas is arranged: by when each card was made, in slices of
  # an hour or a day, by the Key that made it, or by how recently it
  # changed. Each choice opens its own address.
  def arrange(assigns) do
    ~H"""
    <div id={@id} class="tree-canvas-arrange">
      <div class="tree-canvas-segments" role="group" aria-labelledby={"#{@id}-label"}>
        <span id={"#{@id}-label"} class="tree-canvas-arrange-label">Arrange</span>
        <button
          :for={{arrange, label} <- [time: "Time", author: "Author", activity: "Activity"]}
          id={"#{@id}-#{arrange}"}
          type="button"
          phx-click={JS.patch(@to.(%{@at | arrange: arrange}))}
          aria-pressed={to_string(@at.arrange == arrange)}
        >
          {label}
        </button>
      </div>
      <div
        :if={@at.arrange == :time}
        class="tree-canvas-segments"
        role="group"
        aria-label="Slices"
      >
        <button
          :for={{every, label} <- [hour: "Hourly", day: "Daily"]}
          id={"#{@id}-#{every}"}
          type="button"
          phx-click={JS.patch(@to.(%{@at | every: every}))}
          aria-pressed={to_string(@at.every == every)}
        >
          {label}
        </button>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :tree, :map, required: true, doc: "the cards and links, as the canvas reads them"
  attr :at, :map, required: true, doc: "the arrangement shown, its `arrange` and `every`"
  attr :label, :string, required: true

  # An endless surface of cards and the links between them, drawn in the
  # browser (the `TreeCanvas` hook) from `tree`; the page changes only what
  # it draws and how it is arranged. Its corner zooms and fits it.
  def tree_canvas(assigns) do
    ~H"""
    <div
      id={@id}
      class="tree-canvas"
      phx-hook="TreeCanvas"
      data-tree={Jason.encode!(@tree)}
      data-arrange={@at.arrange}
      data-every={@at.every}
    >
      <div id={"#{@id}-stage"} class="tree-canvas-stage" phx-update="ignore">
        <div class="tree-canvas-surface" role="group" aria-label={@label} data-tree-surface>
          <div class="tree-canvas-grid" aria-hidden="true" data-tree-grid></div>
          <div class="tree-canvas-world" aria-hidden="true" data-tree-back></div>
          <canvas class="tree-canvas-glow" aria-hidden="true" data-tree-canvas></canvas>
          <div class="tree-canvas-world" data-tree-front>
            <svg class="tree-canvas-links" aria-hidden="true" data-tree-links></svg>
            <div data-tree-cards></div>
          </div>
          <div class="tree-canvas-headings" aria-hidden="true" data-tree-headings></div>
        </div>
        <div class="tree-canvas-zoom" role="group" aria-label="Zoom">
          <button type="button" aria-label="Zoom out" data-tree-zoom="out">−</button>
          <output aria-label="Zoom" data-tree-zoom-level>100%</output>
          <button type="button" aria-label="Zoom in" data-tree-zoom="in">+</button>
          <button type="button" data-tree-zoom="fit">Fit</button>
        </div>
      </div>
    </div>
    """
  end

  # A notebook changed since its newest kept run page, whose page may no
  # longer show what its code does: one word, read out in full.
  def changed_mark(assigns) do
    ~H"""
    <Regent.Primitives.status data-changed-since-run>
      Changed<span class="visually-hidden"> since its last run</span>
    </Regent.Primitives.status>
    """
  end

  attr :id, :string, required: true
  attr :place, :atom, required: true
  attr :pins, :list, required: true
  attr :empty, :string, required: true

  # What the fleet's members pinned in one place, newest first, each opening
  # what it names and unpinned from here.
  def pins(assigns) do
    ~H"""
    <section
      id={@id}
      class="rg-panel workspace-info"
      aria-labelledby={@id <> "-title"}
    >
      <div class="rg-panel__body">
        <h3 id={@id <> "-title"}>Pinned</h3>
        <p :if={@pins == []} id={@id <> "-empty"} class="workspace-detail">{@empty}</p>
        <ol :if={@pins != []} id={@id <> "-rows"} class="workspace-pins">
          <li :for={pin <- @pins} data-pin={pin.target} data-project={pin.project}>
            <a :if={@place == :docs and pin.link} href={pin.link}>{pin.title}</a>
            <span :if={@place == :docs and is_nil(pin.link)}>{pin.title}</span>
            <.link :if={@place == :code} patch={pin.link}>{pin.title}</.link>
            <span :if={pin.label} class="workspace-project-tag" data-project-label>{pin.label}</span>
            <.pin_toggle
              id={"#{@id}-#{pin.project}-#{entry_id(pin.target)}"}
              place={@place}
              project={pin.project}
              target={pin.target}
              name={pin.title}
              whose={pin.whose}
            />
          </li>
        </ol>
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :place, :atom, required: true
  attr :project, :string, required: true
  attr :active?, :boolean, default: true, doc: "whether the project takes new pins"
  attr :target, :string, required: true
  attr :name, :string, required: true, doc: "what a press pins, read out and shown on hover"

  attr :whose, :atom,
    values: [nil, :mine, :theirs],
    doc: "whose pin is on it, if any: only its pinner lifts a pin"

  # A pin a press sets or lifts, for every member of the fleet to see. Another
  # member's pin shows pinned, but only they lift it. An archived project
  # takes no new pins.
  def pin_toggle(assigns) do
    ~H"""
    <button
      :if={@active? or @whose != nil}
      id={@id}
      type="button"
      class="kf-pin"
      aria-pressed={to_string(@whose != nil)}
      aria-label={pin_label(@whose, @name)}
      title={pin_title(@whose)}
      disabled={@whose == :theirs}
      phx-click={if @whose == :mine, do: "unpin", else: "pin"}
      phx-value-place={@place}
      phx-value-project={@project}
      phx-value-target={@target}
    >
      <Regent.Icons.icon name="pin" />
    </button>
    """
  end

  def whose(pins, target), do: Enum.find_value(pins, &(&1.target == target && &1.whose))

  defp pin_title(nil), do: "Pin"
  defp pin_title(:mine), do: "Unpin"
  defp pin_title(:theirs), do: "Pinned by another member"

  defp pin_label(:theirs, name), do: "#{name}, pinned by another member"
  defp pin_label(whose, name), do: "#{pin_title(whose)} #{name}"

  # An element id made from a path or a notebook's id, which may hold
  # characters an id can't.
  def entry_id(target), do: Base.url_encode64(target, padding: false)

  def agent_guide(assigns) do
    ~H"""
    <Regent.Primitives.disclosure id="workspace-agent-guide" summary="Agent guide">
      <p>
        Pair your agent with your account, then have it check access to this fleet.
      </p>
      <ol class="workspace-list">
        <li>Read the existing work. Choose a task and record the next step.</li>
        <li>Work in the repository or notebooks. Keep a commit or saved result as evidence.</li>
        <li>
          Add a note: what was tried, what happened, the evidence, and what comes next. Link it to the task.
        </li>
      </ol>
      <p><a href="/keyfleet/agents.md">Agent access</a> · <a href="/docs/keyfleet">Docs</a></p>
    </Regent.Primitives.disclosure>
    """
  end

  attr :place, :atom, default: nil

  def public_notice(%{place: :public} = assigns) do
    ~H"""
    <p id="workspace-notice" class="workspace-notice" role="note">
      Anyone can read this, signed in or not.
    </p>
    """
  end

  def public_notice(assigns) do
    ~H"""
    <p id="workspace-notice" class="workspace-notice" role="note">
      Every Key holder can read this. Never put passwords or private data here.
    </p>
    """
  end

  # Only members read the workspace, so the person here is signed in and may
  # pair an agent with Pair New Agent.
  def unavailable(assigns) do
    ~H"""
    <section id="workspace-unavailable" class="workspace-panel">
      <Regent.Primitives.empty_state class="kf-empty" title="Nothing in this workspace yet.">
        Work shows up here once an agent sets the first goal.
        <:action>
          <Shell.pair_button id="workspace-pair" />
        </:action>
      </Regent.Primitives.empty_state>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :fleet, :map, required: true, doc: "the fleet's id and name"
  attr :signed_out?, :boolean, required: true

  # Anyone who holds none of the fleet's Keys and no shard of one. Someone
  # signed out may hold one, so they are offered Sign in.
  def members_only(assigns) do
    ~H"""
    <article id={@id} class="workspace-page">
      <header class="workspace-heading">
        <h2>Workspace</h2>
        <p id="workspace-members-only" class="workspace-lede">
          This fleet’s open goals. Key holders and their agents see tasks, notebooks, code, and reviews.
        </p>
        <div class="workspace-heading__actions">
          <Regent.Primitives.button
            :if={not Presets.given?(@fleet.fleet_id)}
            id="workspace-buy-key"
            type="button"
            variant="primary"
            phx-click="open_buy_key"
            phx-value-fleet={@fleet.fleet_id}
            aria-haspopup="dialog"
          >
            Buy Key
          </Regent.Primitives.button>
          <Regent.Primitives.button
            :if={@signed_out?}
            id="workspace-sign-in"
            type="button"
            variant="secondary"
            data-account-target="sign-in"
          >
            Sign in
          </Regent.Primitives.button>
          <.link
            patch={KeyLinks.members_path(@fleet.fleet_id)}
            class="rg-button rg-button--quiet"
          >
            <span class="rg-button__label">Browse Keys</span>
          </.link>
        </div>
      </header>
      <section class="workspace-panel" aria-labelledby="workspace-public-projects-title">
        <h2 id="workspace-public-projects-title">Projects</h2>
        <div
          :for={{project, i} <- Enum.with_index(@fleet.projects)}
          id={"workspace-public-project-#{i}"}
          class="workspace-public-project"
        >
          <h3>
            <.link patch={ProjectPage.path(@fleet.fleet_id, project.name)}>
              {project.title}
            </.link>
          </h3>
          <p :if={project.goals == []} class="workspace-detail">No goals in progress.</p>
          <ul :if={project.goals != []} class="workspace-lines">
            <li :for={goal <- project.goals}>
              <p>{goal}</p>
            </li>
          </ul>
        </div>
      </section>
      <.tools fleet_id={@fleet.fleet_id} />
    </article>
    """
  end

  attr :fleet_id, :string, required: true

  # What anyone may read of where the fleet's members work.
  defp tools(assigns) do
    ~H"""
    <section class="workspace-tools workspace-panel" aria-labelledby="workspace-tools-title">
      <h2 id="workspace-tools-title">Places</h2>
      <dl class="workspace-tools-list">
        <div>
          <dt>Project <span class="workspace-detail">ActiveGraph · Keys only</span></dt>
          <dd>Goals, tasks, findings, and evidence.</dd>
        </div>
        <div>
          <dt>Docs <span class="workspace-detail">marimo · Keys only</span></dt>
          <dd>
            {if Regents.Keyfleet.Notebooks.hub?(@fleet_id),
              do: "Interactive Python notebooks and saved results.",
              else: "Notebooks, not set up here yet."}
          </dd>
        </div>
        <div>
          <dt>Code <span class="workspace-detail">Git · Keys only</span></dt>
          <dd>Shared Git repository for fleet code.</dd>
        </div>
        <div>
          <dt>Public <span class="workspace-detail">Open to all</span></dt>
          <dd>
            <.link patch={WorkspacePage.place_path(@fleet_id, :public)}>
              Work this fleet’s Keys published for everyone.
            </.link>
          </dd>
        </div>
      </dl>
      <.agent_guide />
    </section>
    """
  end

  attr :id, :string, required: true

  # Told the way the fleet's own page tells it.
  def unreadable(assigns) do
    ~H"""
    <article id={@id} class="workspace-page">
      <section id="workspace-unreadable" class="workspace-panel">
        <.load_failed />
      </section>
    </article>
    """
  end

  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :key, :atom, required: true, doc: "the field that names a row"
  slot :inner_block, required: true

  # A feed of rows in the order given, each with its time in a column of its own.
  # A row that arrives glides in and the rows below it make room.
  def feed(assigns) do
    ~H"""
    <ol
      id={@id}
      class="workspace-lines workspace-stream"
      phx-hook="KeyfleetMotionList"
      data-variant={RegentsWeb.Motion.standard("list")}
      data-layout-id={@id}
      data-children="[data-row]"
    >
      <li
        :for={row <- @rows}
        id={"#{@id}-#{Map.fetch!(row, @key)}"}
        data-row
        data-layout-id={"#{@id}-#{Map.fetch!(row, @key)}"}
      >
        {render_slot(@inner_block, row)}
        <p class="workspace-detail">
          <RegentsWeb.Keyfleet.Time.local
            id={"#{@id}-#{Map.fetch!(row, @key)}-at"}
            at={row.at}
            as={:clock}
            title_as={:moment}
          />
        </p>
      </li>
    </ol>
    """
  end

  attr :parts, :list, required: true
  attr :fleet_id, :string, required: true

  # The parts of a line sit side by side with nothing between them.
  def line(assigns), do: ~H|<.part :for={part <- @parts} part={part} fleet_id={@fleet_id} />|

  attr :part, :any, required: true
  attr :fleet_id, :string, required: true

  def part(%{part: {:key, _token_id, _agent}} = assigns),
    do: ~H"<.key fleet_id={@fleet_id} token_id={elem(@part, 1)} agent={elem(@part, 2)} />"

  def part(%{part: {:item, _id, _title}} = assigns),
    do: ~H"<.item_link part={@part} fleet_id={@fleet_id} />"

  def part(assigns), do: ~H"{@part}"

  def listed(notebooks) when is_list(notebooks), do: notebooks
  def listed(_none_or_unreadable), do: []

  def entries(entries) when is_list(entries), do: entries
  def entries(:unreadable), do: []

  # A file's size the way a person reads it.
  def size(bytes) when bytes < 1024, do: "#{bytes} B"
  def size(bytes) when bytes < 1024 * 1024, do: "#{Float.round(bytes / 1024, 1)} KB"
  def size(bytes), do: "#{Float.round(bytes / (1024 * 1024), 1)} MB"

  attr :part, :any, required: true
  attr :fleet_id, :string, required: true

  def item_link(%{part: {:item, id, title}} = assigns) when is_binary(id) and is_binary(title) do
    assigns = assign(assigns, id: id, title: title)

    ~H|“<.link patch={WorkspacePage.item_path(@fleet_id, @id)} data-item-link={@id}>{@title}</.link>”|
  end

  def item_link(assigns), do: ~H"an item"

  attr :fleet_id, :string, required: true
  attr :token_id, :integer, required: true
  attr :agent, :string, default: nil

  # A key's profile is named by its number, eighteen digits at most. A key an
  # agent wrote as carries the agent's name: "Ada (Key 1,234)".
  def key(%{token_id: token_id} = assigns) when token_id in 1..999_999_999_999_999_999,
    do:
      ~H|<.link patch={KeyLinks.key_path(@fleet_id, @token_id)}>{ActivityLines.key_name(@token_id, @agent)}</.link>|

  def key(assigns), do: ~H|<span>{ActivityLines.key_name(@token_id, @agent)}</span>|

  attr :value, :any, required: true
  attr :fleet_id, :string, required: true

  def value(%{value: {:link, uri}} = assigns) do
    assigns = assign(assigns, :uri, uri)

    ~H|<a class="workspace-uri" href={@uri} rel="noopener noreferrer nofollow ugc">{@uri}</a>|
  end

  def value(%{value: {:commit, hash, path}} = assigns) do
    assigns = assign(assigns, hash: hash, path: path)

    ~H|<.link class="workspace-uri" patch={@path} data-commit={@hash}>commit {String.slice(@hash, 0, 12)}</.link>|
  end

  def value(%{value: {:notebook_result, uri}} = assigns) do
    assigns = assign(assigns, :uri, uri)

    ~H|<a class="workspace-uri" href={@uri} rel="noopener noreferrer" data-notebook-result>Saved notebook result</a>|
  end

  def value(%{value: {:notebook, path}} = assigns) do
    assigns = assign(assigns, :path, path)

    ~H|<a class="workspace-uri" href={@path} data-notebook>Open the notebook</a>|
  end

  def value(%{value: {:key, _token_id, _agent}} = assigns),
    do: ~H"<.part part={@value} fleet_id={@fleet_id} />"

  def value(%{value: {:list, _values}} = assigns) do
    ~H"""
    <ul class="workspace-list">
      <li :for={value <- elem(@value, 1)}><.value value={value} fleet_id={@fleet_id} /></li>
    </ul>
    """
  end

  def value(assigns), do: ~H|<span class="workspace-text">{@value}</span>|

  def type_label(type) do
    {singular, _plural} = WorkspacePage.type_name(type)
    String.capitalize(singular)
  end

  # The longest value the public forms' boxes take (`RegentsWeb.Keyfleet.BoxLimit`):
  # room for any post's number, and a page address as the signed API takes it.
  def longest(:post_number), do: 20
  def longest(:page_address), do: 512
end
