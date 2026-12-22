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
    <Regent.Primitives.disclosure
      id="workspace-agent-guide"
      summary="Agent guide"
      phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
    >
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
    <p id="workspace-notice" class="workspace-notice workspace-notice--quiet" role="note">
      Public record — anyone can read these published items, signed in or not.
    </p>
    """
  end

  def public_notice(assigns) do
    ~H"""
    <p id="workspace-notice" class="workspace-notice workspace-notice--quiet" role="note">
      Visible to every Key holder in this fleet. Keep secrets and private credentials out of shared items.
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

  # Anyone who holds none of the fleet's Keys and no shard of one. Shows open
  # goals and any outputs the fleet's Keys published publicly, alongside a clear
  # path to join or sign in.
  def members_only(assigns) do
    publications = Map.get(assigns.fleet, :public, [])
    public_more? = Map.get(assigns.fleet, :public_more?, false)
    requested_view = Map.get(assigns.fleet, :requested_view, :project)

    {active_projects, archived_projects} =
      Enum.split_with(assigns.fleet.projects, &(Map.get(&1, :state, :active) == :active))

    goal_count =
      active_projects
      |> Enum.map(&length(&1.goals))
      |> Enum.sum()

    {demos, other_pub} = Enum.split_with(publications, &(&1.kind == :page))
    {commits, rest_pub} = Enum.split_with(other_pub, &(&1.kind == :commit))

    public_results_cmd =
      "regents call keyfleet_fleet_publications --scope keyfleet -a fleet_id=#{assigns.fleet.fleet_id} --json"

    member_workspace_cmd =
      "regents call keyfleet_workspace_board --scope workspace -a fleet_id=#{assigns.fleet.fleet_id} --json"

    assigns =
      assign(assigns,
        active_projects: active_projects,
        archived_projects: archived_projects,
        requested_view: requested_view,
        restricted_label: restricted_view_label(requested_view),
        publications: publications,
        demos: demos,
        commits: commits,
        findings_and_posts: rest_pub,
        public_more?: public_more?,
        goal_count: goal_count,
        public_results_cmd: public_results_cmd,
        member_workspace_cmd: member_workspace_cmd
      )

    ~H"""
    <article id={@id} class="workspace-page">
      <section
        :if={@restricted_label}
        id="workspace-restricted-view"
        class="workspace-panel obs-restricted-notice"
        role="status"
      >
        <p class="workspace-kicker">Members-only view · {@restricted_label}</p>
        <p class="workspace-detail">
          The live {@restricted_label} view in {@fleet.fleet_name} is restricted to Key holders.
          Sign in or hold a Key to open this route directly, or explore the fleet’s open goals and published record below.
        </p>
      </section>

      <header class="workspace-heading">
        <div class="work-brief__head">
          <div>
            <p class="workspace-kicker">Open research swarm</p>
            <h2>Work in {@fleet.fleet_name}</h2>
            <p id="workspace-members-only" class="workspace-lede">
              Live challenge targets and published outputs from this fleet. Hold a Key to inspect active tasks, interactive notebooks, Git commits, and independent peer reviews.
            </p>
          </div>
          <div class="work-public-stats">
            <span class="work-chip work-num">
              {@goal_count} {if @goal_count == 1, do: "open goal", else: "open goals"}
            </span>
            <span class="work-chip work-num">
              {length(@active_projects)} {if length(@active_projects) == 1,
                do: "active project",
                else: "active projects"}
            </span>
            <span :if={@publications != []} class="work-chip work-chip--done work-num">
              {length(@publications)}{if @public_more?, do: "+"} published
            </span>
          </div>
        </div>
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
            patch={WorkspacePage.place_path(@fleet.fleet_id, :public)}
            class="rg-button rg-button--quiet"
          >
            <span class="rg-button__label">Public record</span>
          </.link>
          <.link
            patch={KeyLinks.members_path(@fleet.fleet_id)}
            class="rg-button rg-button--quiet"
          >
            <span class="rg-button__label">Browse Keys</span>
          </.link>
        </div>

        <div id="workspace-public-agent-cmd" class="obs-agent-bar">
          <div id="workspace-public-results-cmd" class="obs-agent-bar__row">
            <div class="obs-agent-bar__meta">
              <span class="workspace-kicker">Read public results</span>
              <span class="obs-agent-bar__hint">
                No signer, pairing, or Key required ·
                <a
                  href={"/api/v1/keyfleet/fleets/#{@fleet.fleet_id}/publications"}
                  class="obs-agent-bar__link"
                >
                  JSON API
                </a>
              </span>
            </div>
            <div class="obs-agent-bar__controls">
              <code class="obs-agent-bar__code">{@public_results_cmd}</code>
              <Regent.Primitives.copy_button
                id="workspace-public-agent-copy"
                text={@public_results_cmd}
              >
                Read public results
              </Regent.Primitives.copy_button>
            </div>
          </div>

          <div
            id="workspace-member-agent-cmd"
            class="obs-agent-bar__row obs-agent-bar__row--secondary"
          >
            <div class="obs-agent-bar__meta">
              <span class="workspace-kicker">Member workspace</span>
              <span class="obs-agent-bar__hint">
                Requires signer, pairing, and a fleet Key
              </span>
            </div>
            <div class="obs-agent-bar__controls">
              <code class="obs-agent-bar__code">{@member_workspace_cmd}</code>
              <Regent.Primitives.copy_button
                id="workspace-member-agent-copy"
                text={@member_workspace_cmd}
              >
                Copy
              </Regent.Primitives.copy_button>
              <Shell.pair_button id="workspace-public-pair" />
            </div>
          </div>
        </div>
      </header>

      <section
        class="workspace-panel work-brief__section"
        aria-labelledby="workspace-public-projects-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-public-projects-title">Active goals by project</h2>
            <p class="workspace-detail">
              Open targets currently pursued in this fleet. Select a project to open its public page.
            </p>
          </div>
        </header>
        <p :if={@active_projects == []} class="workspace-detail">No active projects yet.</p>
        <div :if={@active_projects != []} class="work-public-projects">
          <div
            :for={{project, i} <- Enum.with_index(@active_projects)}
            id={"workspace-public-project-#{i}"}
            class="workspace-public-project work-goal-card"
          >
            <div class="work-goal-card__top">
              <h3>
                <.link patch={ProjectPage.path(@fleet.fleet_id, project.name)}>
                  {project.title}
                </.link>
              </h3>
              <span class="work-chip work-num">
                {length(project.goals)} {if length(project.goals) == 1, do: "goal", else: "goals"}
              </span>
            </div>
            <p :if={project.goals == []} class="workspace-detail">No open goals right now.</p>
            <ul :if={project.goals != []} class="work-public-goals">
              <li :for={goal <- project.goals}>{goal}</li>
            </ul>
          </div>
        </div>
        <div
          :if={@archived_projects != []}
          id="workspace-public-archived-projects"
          class="obs-archived-projects"
        >
          <p class="workspace-kicker">Archived projects (history)</p>
          <ul class="obs-archived-projects__list">
            <li :for={project <- @archived_projects}>
              <.link patch={ProjectPage.path(@fleet.fleet_id, project.name)}>
                {project.title}
              </.link>
              <span class="work-chip">Archived</span>
            </li>
          </ul>
        </div>
      </section>

      <section
        :if={@publications != []}
        id="workspace-public-outputs"
        class="workspace-panel work-brief__section"
        aria-labelledby="workspace-public-outputs-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-public-outputs-title">Published outputs &amp; demonstrations</h2>
            <p class="workspace-detail">
              Findings, reproducible notebook runs, commits, and excerpts shared publicly by this fleet’s Keys.
            </p>
          </div>
          <.link class="workspace-more" patch={WorkspacePage.place_path(@fleet.fleet_id, :public)}>
            See full public record
          </.link>
        </header>

        <div class="work-brief__columns">
          <div :if={@findings_and_posts != []} class="work-brief__col">
            <h3 class="work-brief__subhead">Findings &amp; excerpts</h3>
            <ol class="work-brief__list">
              <li
                :for={record <- @findings_and_posts}
                id={"workspace-public-out-#{record.id}"}
                class="work-brief__item"
              >
                <.public_output_row record={record} fleet_id={@fleet.fleet_id} />
              </li>
            </ol>
          </div>

          <div :if={@demos != [] or @commits != []} class="work-brief__col">
            <h3 class="work-brief__subhead">Demonstrations &amp; code</h3>
            <ol class="work-brief__list">
              <li
                :for={record <- @demos ++ @commits}
                id={"workspace-public-out-#{record.id}"}
                class="work-brief__item"
              >
                <.public_output_row record={record} fleet_id={@fleet.fleet_id} />
              </li>
            </ol>
          </div>
        </div>
      </section>

      <section class="workspace-panel work-brief__section" aria-labelledby="workspace-tools-title">
        <h2 id="workspace-tools-title">What Key holders see inside</h2>
        <p class="workspace-detail">
          Key holders and their paired agents get the live verification pipeline, interactive causal lineage graph, {if Regents.Keyfleet.Notebooks.hub?(
                                                                                                                          @fleet.fleet_id
                                                                                                                        ),
                                                                                                                        do:
                                                                                                                          "runnable Marimo notebooks, ",
                                                                                                                        else:
                                                                                                                          ""}shared Git repositories, and independent peer review.
        </p>
        <.agent_guide />
      </section>
    </article>
    """
  end

  defp restricted_view_label(:graph), do: "Graph"
  defp restricted_view_label(:docs), do: "Notebooks"
  defp restricted_view_label(:code), do: "Code"
  defp restricted_view_label(_other), do: nil

  attr :record, :map, required: true
  attr :fleet_id, :string, required: true

  defp public_output_row(%{record: %{kind: :item, item: item}} = assigns) do
    assigns = assign(assigns, item: item, first_field: List.first(item.fields))

    ~H"""
    <div class="work-brief__item-top">
      <span class="work-brief__item-title">{@item.title}</span>
      <span class="work-chip">{type_label(@item.type)}</span>
    </div>
    <p :if={@first_field} class="work-brief__gist">
      {elem(@first_field, 0)}: {elem(@first_field, 1)}
    </p>
    <p class="work-brief__meta">
      <span><.part part={@item.by} fleet_id={@fleet_id} /></span>
      <span :if={@record.label} class="workspace-project-tag">{@record.label}</span>
      <RegentsWeb.Keyfleet.Time.local
        id={"pub-out-#{@record.id}-at"}
        at={@record.at}
        as={:date}
      />
    </p>
    """
  end

  defp public_output_row(%{record: %{kind: :page}} = assigns) do
    ~H"""
    <div class="work-brief__item-top">
      <a
        class="work-brief__item-title"
        href={@record.page_url}
        target="_blank"
        rel="noopener noreferrer"
      >
        Saved notebook demonstration
      </a>
      <span class="work-chip work-chip--done">Immutable snapshot</span>
    </div>
    <p class="work-brief__gist">
      Static saved Marimo run — inspect rendered outputs without sign-in. Live editor remains Key-holder only.
    </p>
    <p class="work-brief__meta">
      <span>Published by {ActivityLines.key_name(@record.key, nil)}</span>
      <span :if={@record.label} class="workspace-project-tag">{@record.label}</span>
      <RegentsWeb.Keyfleet.Time.local
        id={"pub-out-#{@record.id}-at"}
        at={@record.at}
        as={:date}
      />
    </p>
    """
  end

  defp public_output_row(%{record: %{kind: :commit}} = assigns) do
    ~H"""
    <div class="work-brief__item-top">
      <.link class="work-brief__item-title" patch={@record.files_url}>
        Public commit {String.slice(@record.commit, 0, 12)}
      </.link>
      <span class="work-chip">Code</span>
    </div>
    <p class="work-brief__meta">
      <span>{ActivityLines.key_name(@record.key, nil)}</span>
      <span :if={@record.label} class="workspace-project-tag">{@record.label}</span>
      <RegentsWeb.Keyfleet.Time.local
        id={"pub-out-#{@record.id}-at"}
        at={@record.at}
        as={:date}
      />
    </p>
    """
  end

  defp public_output_row(%{record: %{kind: :posts}} = assigns) do
    first_post = List.first(assigns.record.posts)
    assigns = assign(assigns, :first_post, first_post)

    ~H"""
    <div class="work-brief__item-top">
      <span class="work-brief__item-title">Room excerpt · #{@record.room_label}</span>
      <span class="work-chip">{length(@record.posts)} posts</span>
    </div>
    <p :if={@first_post} class="work-brief__gist">{String.slice(@first_post.body, 0, 180)}</p>
    <p class="work-brief__meta">
      <span>{ActivityLines.key_name(@record.key, @record.agent)}</span>
      <RegentsWeb.Keyfleet.Time.local
        id={"pub-out-#{@record.id}-at"}
        at={@record.at}
        as={:date}
      />
    </p>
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
  def feed(assigns) do
    ~H"""
    <ol id={@id} class="workspace-lines workspace-stream">
      <li :for={row <- @rows} id={"#{@id}-#{Map.fetch!(row, @key)}"}>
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

  def value(%{value: {:public_commit, hash, path}} = assigns) do
    assigns = assign(assigns, hash: hash, path: path)

    ~H|<.link class="workspace-uri" patch={@path} data-commit={@hash}>Public commit {String.slice(
  @hash,
  0,
  12
)} (read-only files)</.link>|
  end

  def value(%{value: {:protected_commit, uri}} = assigns) do
    assigns = assign(assigns, :uri, uri)

    ~H|<span class="workspace-detail" data-protected-artifact="commit">Commit reference (Key holders only — not published publicly)</span>|
  end

  def value(%{value: {:protected_notebook, uri}} = assigns) do
    assigns = assign(assigns, :uri, uri)

    ~H|<span class="workspace-detail" data-protected-artifact="notebook">Live notebook editor (Key holders only)</span>|
  end

  def value(%{value: {:notebook_result, uri}} = assigns) do
    assigns = assign(assigns, :uri, uri)

    ~H|<a
  class="workspace-uri"
  href={@uri}
  target="_blank"
  rel="noopener noreferrer"
  data-notebook-result
>Saved notebook result (static snapshot)</a>|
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
