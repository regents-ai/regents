defmodule RegentsWeb.Keyfleet.WorkspaceLive.DocsTab do
  @moduledoc """
  Docs (Marimo notebooks) tab views for `RegentsWeb.Keyfleet.WorkspaceLive`.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Keyfleet.WorkspaceLive.Shared
  alias RegentsWeb.Keyfleet.WorkspacePage

  attr :board, :map, required: true
  attr :notice, :string, default: nil

  # One project's newest notebooks, grouped by folder, or each project's few
  # newest in turn, beside what the fleet's members pinned and how to open
  # them.
  def docs(assigns) do
    ~H"""
    <div class="workspace-grid">
      <div class="workspace-main">
        <section
          id="workspace-notebooks"
          class="workspace-panel"
          aria-labelledby="workspace-notebooks-title"
        >
          <h2 id="workspace-notebooks-title">Notebooks</h2>
          <Regent.Primitives.empty_state
            :if={not @board.hub?}
            id="workspace-notebooks-none"
            class="kf-empty"
            title="Notebooks aren’t connected for this fleet yet."
          />
          <nav
            :if={@board.hub?}
            id="workspace-docs-views"
            class="workspace-views"
            aria-label="Notebook views"
          >
            <.link
              :for={{view, label} <- [canvas: "Canvas", list: "List"]}
              id={"workspace-docs-view-#{view}"}
              class="rg-panel"
              patch={
                WorkspacePage.docs_path(@board.fleet_id, @board.project, %{@board.docs | view: view})
              }
              aria-current={if @board.docs.view == view, do: "page"}
            >
              {label}
            </.link>
          </nav>
          <.notebook_canvas :if={@board.canvas} board={@board} />
          <.notebook_rows
            :if={@board.hub? and @board.project != nil and @board.docs.view == :list}
            notebooks={@board.notebooks}
            pins={@board.pins}
            project={@board.project}
            active?={@board.active?}
          />
          <section
            :for={
              section <- if(@board.hub? and @board.docs.view == :list, do: @board.sections, else: [])
            }
            id={"workspace-docs-#{section.project}"}
            class="workspace-folder"
            data-project={section.project}
          >
            <h3>
              <.link patch={section.link}>{section.title}</.link>
            </h3>
            <p :if={section.notebooks == :unreadable} class="workspace-detail">
              These notebooks can’t be read right now.
            </p>
            <p :if={section.notebooks == []} class="workspace-detail">No notebooks yet.</p>
            <ol :if={Shared.listed(section.notebooks) != []} class="workspace-rows">
              <li
                :for={notebook <- Shared.listed(section.notebooks)}
                class="workspace-row"
                data-notebook={notebook.id}
              >
                <a class="workspace-row-title" href={notebook.open}>{notebook.title}</a>
                <span class="workspace-row-meta">
                  <Shared.changed_mark :if={notebook.changed_since_run?} />
                  <span :if={notebook.folder}>{notebook.folder}</span>
                  <RegentsWeb.Keyfleet.Time.local
                    id={"workspace-docs-#{section.project}-#{notebook.id}-added"}
                    at={notebook.added}
                    as={:date}
                  />
                </span>
              </li>
            </ol>
          </section>
        </section>
      </div>
      <div class="workspace-side">
        <Shared.pins
          :if={@board.hub? or @board.pins != []}
          id="workspace-docs-pins"
          place={:docs}
          pins={@board.pins}
          empty="Pin a notebook to keep it here."
        />
        <section
          :if={@board.hub?}
          id="workspace-docs-info"
          class="rg-panel workspace-info"
          aria-labelledby="workspace-docs-info-title"
        >
          <div class="rg-panel__body">
            <h3 id="workspace-docs-info-title">
              Editing
              <Regent.Primitives.tip id="workspace-docs-tip" label="About the notebooks">
                Shared marimo notebooks for this fleet. Key holders and agents read and run them.
              </Regent.Primitives.tip>
            </h3>
            <Regent.Primitives.button
              id="open-notebooks"
              phx-click="open_notebooks"
            >
              Open notebooks
            </Regent.Primitives.button>
            <p :if={@notice} id="notebooks-notice" class="workspace-notebooks-notice">{@notice}</p>
          </div>
        </section>
        <section
          :if={@board.project && @board.active? && @board.copies != []}
          id="workspace-copies"
          class="rg-panel workspace-info"
          aria-labelledby="workspace-copies-title"
        >
          <div class="rg-panel__body">
            <h3 id="workspace-copies-title">
              Daily copies
              <Regent.Primitives.tip id="workspace-copies-tip" label="About daily copies">
                Changed notebooks are snapshotted daily for 90 days. Restoring creates a new copy.
              </Regent.Primitives.tip>
            </h3>
            <form
              :for={notebook <- @board.copies}
              id={"workspace-copies-#{notebook.notebook_id}"}
              class="workspace-copy-form"
              phx-submit="notebook_restore"
            >
              <input type="hidden" name="project" value={@board.project} />
              <label>
                <span>{notebook.title}</span>
                <span class="rg-select">
                  <select name="copy">
                    <option :for={copy <- notebook.copies} value={copy.id}>
                      {Calendar.strftime(copy.changed_at, "%-d %b %Y")}
                    </option>
                  </select>
                </span>
              </label>
              <Regent.Primitives.button type="submit" variant="secondary">
                Bring back
              </Regent.Primitives.button>
            </form>
          </div>
        </section>
      </div>
    </div>
    """
  end

  attr :board, :map, required: true

  # The notebooks shown, one project's or each project's newest, as a tree
  # canvas with the tasks that name them, and which projects' notebooks
  # can't be read now.
  defp notebook_canvas(assigns) do
    assigns =
      assign(assigns,
        unread: for(%{notebooks: :unreadable, title: title} <- assigns.board.sections, do: title),
        drawn?: assigns.board.canvas.cards != []
      )

    ~H"""
    <p :if={@board.notebooks == :unreadable} id="workspace-notebooks-unreadable">
      The notebooks can’t be read right now. Try again in a minute.
    </p>
    <p :if={@unread != []} id="workspace-docs-unreadable" class="workspace-detail">
      Not read right now: {Enum.join(@unread, ", ")}
    </p>
    <Regent.Primitives.empty_state
      :if={not @drawn? and @unread == [] and @board.notebooks != :unreadable}
      id="workspace-notebooks-empty"
      class="kf-empty"
      title="No notebooks yet."
    >
      Open the notebooks to start the first one.
    </Regent.Primitives.empty_state>
    <Shared.arrange
      :if={@drawn?}
      id="workspace-docs-arrange"
      at={@board.docs}
      to={&WorkspacePage.docs_path(@board.fleet_id, @board.project, &1)}
    />
    <Shared.tree_canvas
      :if={@drawn?}
      id="workspace-docs-tree"
      tree={@board.canvas}
      at={@board.docs}
      label="Notebooks"
    />
    """
  end

  attr :notebooks, :any, required: true, doc: "the notebooks as read, or `:unreadable`"
  attr :pins, :list, required: true
  attr :project, :string, required: true
  attr :active?, :boolean, required: true

  # One project's notebooks, those in no folder first, then each folder
  # under its name.
  defp notebook_rows(assigns) do
    ~H"""
    <p :if={@notebooks == :unreadable} id="workspace-notebooks-unreadable">
      The notebooks can’t be read right now. Try again in a minute.
    </p>
    <Regent.Primitives.empty_state
      :if={@notebooks == []}
      id="workspace-notebooks-empty"
      class="kf-empty"
      title="No notebooks yet."
    >
      Open the notebooks to start the first one.
    </Regent.Primitives.empty_state>
    <div :if={Shared.listed(@notebooks) != []} id="workspace-notebook-rows" class="workspace-folders">
      <section
        :for={{folder, notebooks} <- by_folder(Shared.listed(@notebooks))}
        class="workspace-folder"
        data-folder={folder}
      >
        <h3 :if={folder}>{folder}</h3>
        <ol class="workspace-rows">
          <li
            :for={notebook <- notebooks}
            class="workspace-row workspace-row--pinnable"
            data-notebook={notebook.id}
          >
            <a class="workspace-row-title" href={notebook.open}>{notebook.title}</a>
            <span class="workspace-row-meta">
              <Shared.changed_mark :if={notebook.changed_since_run?} />
              <span id={"workspace-notebook-#{notebook.id}-lock"}>
                {if notebook.locked, do: "Locked", else: "Anyone edits"}
              </span>
              <RegentsWeb.Keyfleet.Time.local
                id={"workspace-notebook-#{notebook.id}-added"}
                at={notebook.added}
                as={:date}
              />
              <button
                :if={notebook.creator? and @active?}
                id={"workspace-notebook-#{notebook.id}-switch"}
                type="button"
                class="workspace-row-switch"
                phx-click="notebook_lock"
                phx-value-project={@project}
                phx-value-notebook={notebook.id}
                phx-value-locked={to_string(not notebook.locked)}
              >
                {if notebook.locked, do: "Unlock", else: "Lock"}
              </button>
            </span>
            <p :if={notebook.description != ""} class="workspace-row-text">
              {notebook.description}
            </p>
            <Shared.pin_toggle
              id={"workspace-notebook-#{notebook.id}-pin"}
              place={:docs}
              project={@project}
              active?={@active?}
              target={notebook.id}
              name={notebook.title}
              whose={Shared.whose(@pins, notebook.id)}
            />
          </li>
        </ol>
      </section>
    </div>
    """
  end

  # Notebooks in no folder first, then each folder by name, newest first in
  # each.
  defp by_folder(notebooks) do
    notebooks
    |> Enum.group_by(& &1.folder)
    |> Enum.sort_by(fn {folder, _notebooks} -> {folder != nil, folder} end)
  end
end
