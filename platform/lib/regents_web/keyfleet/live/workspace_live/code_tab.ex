defmodule RegentsWeb.Keyfleet.WorkspaceLive.CodeTab do
  @moduledoc """
  Code tab, commit detail, commit history, and file browser views for
  `RegentsWeb.Keyfleet.WorkspaceLive`.
  """

  use RegentsWeb, :html

  alias Regents.Keyfleet.Fleets.Rules
  alias RegentsWeb.Keyfleet.KeyLinks
  alias RegentsWeb.Keyfleet.WorkspaceLive.Shared
  alias RegentsWeb.Keyfleet.WorkspacePage

  attr :board, :map, required: true
  attr :password, :map, default: nil, doc: "the git password just made, and until when"
  attr :notice, :string, default: nil

  # One project's code: its top folder and the changes sent lately, beside
  # what the members pinned, where git copies it from, and a password for a
  # holder of one of the fleet's Keys. Across all projects, each project's
  # repository in turn, and every pin.
  def code(assigns) do
    ~H"""
    <div class="workspace-grid">
      <div class="workspace-main">
        <section
          :if={is_nil(@board.project)}
          id="workspace-code"
          class="workspace-panel"
          aria-labelledby="workspace-code-title"
        >
          <h2 id="workspace-code-title">Repositories</h2>
          <ol id="workspace-repositories" class="workspace-rows">
            <li
              :for={repository <- @board.repositories}
              class="workspace-row"
              data-project={repository.project}
            >
              <.link class="workspace-row-title" patch={repository.link}>{repository.title}</.link>
              <span class="workspace-row-meta">
                {Shared.holder(repository.key)}
                <span :if={repository.state == :archived} class="workspace-badge">Archived</span>
              </span>
              <div class="workspace-copy-box">
                <code id={"workspace-code-address-#{repository.project}"}>
                  {repository.clone_url}
                </code>
                <Regent.Primitives.copy_icon
                  id={"workspace-code-address-#{repository.project}-copy"}
                  target={"workspace-code-address-#{repository.project}"}
                  label={"Copy the address of #{repository.title}’s code"}
                />
              </div>
            </li>
          </ol>
        </section>

        <section
          :if={@board.project}
          id="workspace-code"
          class="workspace-panel"
          aria-labelledby="workspace-code-title"
        >
          <h2 id="workspace-code-title">Files</h2>
          <p :if={@board.files == :unreadable} id="workspace-code-unreadable">
            The code can’t be read right now. Try again in a minute.
          </p>
          <Regent.Primitives.empty_state
            :if={@board.files == [] and @board.pushes == []}
            id="workspace-code-empty"
            class="kf-empty"
            title="No code has been sent yet."
          />
          <Regent.Primitives.empty_state
            :if={@board.files == [] and @board.pushes != []}
            id="workspace-code-main-empty"
            class="kf-empty"
            title="No files on main yet."
          />
          <ol :if={Shared.entries(@board.files) != []} id="workspace-code-rows" class="workspace-rows">
            <li
              :for={entry <- Shared.entries(@board.files)}
              class="workspace-row workspace-row--pinnable"
              data-file={entry.path}
            >
              <span class="workspace-kind">{if entry.folder?, do: "Folder", else: "File"}</span>
              <.link class="workspace-row-title" patch={entry.link}>{entry.name}</.link>
              <span :if={entry.size} class="workspace-row-meta">{Shared.size(entry.size)}</span>
              <Shared.pin_toggle
                id={"workspace-code-#{Shared.entry_id(entry.path)}-pin"}
                place={:code}
                project={@board.project}
                active?={@board.active?}
                target={entry.path}
                name={entry.path}
                whose={Shared.whose(@board.pins, entry.path)}
              />
            </li>
          </ol>
          <p :if={Shared.entries(@board.files) != []} class="code-actions">
            <.link
              id="workspace-code-files"
              patch={Regents.Keyfleet.Code.files_path(@board.fleet_id, @board.repository, "")}
            >
              Browse the code
            </.link>
            <.link id="workspace-code-history" patch={@board.history_link}>History</.link>
          </p>
        </section>

        <section
          :if={@board.project}
          class="workspace-panel"
          aria-labelledby="workspace-code-pushes-title"
        >
          <h2 id="workspace-code-pushes-title">Pushes</h2>
          <Regent.Primitives.empty_state
            :if={@board.pushes == []}
            id="code-pushes-empty"
            class="kf-empty"
            title="No changes have been sent yet."
          />
          <Shared.feed
            :let={push}
            :if={@board.pushes != []}
            id="code-pushes"
            rows={@board.pushes}
            key={:id}
          >
            <p>
              <Shared.key fleet_id={@board.fleet_id} token_id={push.token_id} agent={push.agent} />
              sent {push.what}, ending at
              <Shared.value value={push.commit} fleet_id={@board.fleet_id} />
            </p>
          </Shared.feed>
        </section>
      </div>
      <div class="workspace-side">
        <Shared.pins
          id="workspace-code-pins"
          place={:code}
          pins={@board.pins}
          empty="Pin a file or folder to keep it here."
        />
        <section
          id="workspace-code-info"
          class="rg-panel workspace-info"
          aria-labelledby="workspace-code-info-title"
        >
          <div class="rg-panel__body">
            <h3 id="workspace-code-info-title">
              Clone
              <Regent.Primitives.tip id="workspace-code-tip" label="About the code">
                Shared Git repository for this fleet. Key holders and agents clone and push changes.
              </Regent.Primitives.tip>
            </h3>
            <div :if={@board.project} class="workspace-copy-box">
              <code id="workspace-code-address">{@board.clone_url}</code>
              <Regent.Primitives.copy_icon
                id="workspace-code-address-copy"
                target="workspace-code-address"
                label="Copy the code’s address"
              />
            </div>
            <Regent.Primitives.button id="get-code-password" phx-click="get_code_password">
              Get a git password
            </Regent.Primitives.button>
            <div :if={@password} id="code-password" class="workspace-code-password">
              <p>
                Good until
                <RegentsWeb.Keyfleet.Time.local
                  id="code-password-until"
                  at={@password.until}
                  as={:stamp}
                />.
                <Regent.Primitives.tip id="code-password-tip" label="About the git password">
                  Paste when git asks for a password. Expires sooner if you sign out.
                </Regent.Primitives.tip>
              </p>
              <div class="workspace-copy-box">
                <code id="code-password-text">{@password.password}</code>
                <Regent.Primitives.copy_icon
                  id="code-password-copy"
                  target="code-password-text"
                  label="Copy the git password"
                />
              </div>
            </div>
            <p :if={@notice} id="code-notice" class="workspace-notebooks-notice">{@notice}</p>
          </div>
        </section>
      </div>
    </div>
    """
  end

  attr :commit, :any, required: true, doc: "the commit as read, or `:unreadable`"
  attr :publish_notice, :string, default: nil, doc: "why making the code public was refused"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def commit(%{commit: :unreadable} = assigns),
    do: ~H|<Shared.unreadable id="workspace-commit-page" />|

  def commit(%{commit: %{members_only?: true}} = assigns) do
    ~H"""
    <article id="workspace-commit-page" class="workspace-page">
      <header class="workspace-heading">
        <h2>Commit</h2>
        <p id="workspace-commit-members-only" class="workspace-lede">
          This commit is in {@commit.fleet_name}’s shared code. Its Key holders and their paired agents can read it.
        </p>
        <p class="workspace-detail"><code>{@commit.hash}</code></p>
        <.link patch={KeyLinks.members_path(@commit.fleet_id)}>See this fleet’s Keys</.link>
        <Regent.Primitives.button
          :if={@signed_out?}
          id="workspace-commit-sign-in"
          type="button"
          variant="secondary"
          data-account-target="sign-in"
        >
          Sign in
        </Regent.Primitives.button>
      </header>
    </article>
    """
  end

  def commit(assigns) do
    ~H"""
    <article id="workspace-commit-page" class="workspace-page code-commit">
      <header class="workspace-heading code-commit-heading">
        <p class="workspace-kicker">
          <.link patch={"#{Regents.Keyfleet.Fleets.path(@commit.fleet_id)}/workspace"}>Workspace</.link>
          <span aria-hidden="true">/</span>
          <.link id="workspace-commit-history" patch={@commit.history_link}>History</.link>
        </p>
        <h2 id="workspace-commit-subject">
          {if is_map(@commit.change),
            do: subject(@commit.change.subject),
            else: "Commit #{String.slice(@commit.hash, 0, 12)}"}
        </h2>
        <.byline
          id="workspace-commit-byline"
          fleet_id={@commit.fleet_id}
          sent={@commit.sent}
          author={is_map(@commit.change) && @commit.change.author}
          at={is_map(@commit.change) && @commit.change.at}
          hash={@commit.hash}
        />
      </header>

      <section
        :if={@commit.public.id || @commit.public.make? || @publish_notice}
        id="workspace-commit-public"
        class="workspace-panel workspace-item-public"
      >
        <p :if={@commit.public.id} class="workspace-detail">
          Everyone can read <.link patch={@commit.public.link}>the code at this commit</.link>, signed in or not.
        </p>
        <p :if={@commit.public.make?} class="workspace-detail">
          Show the code at this commit to everyone, read-only. Later changes stay with members.
        </p>
        <Regent.Primitives.button
          :if={@commit.public.make?}
          id="workspace-commit-publish"
          type="button"
          phx-click="publish_commit"
        >
          Make public
        </Regent.Primitives.button>
        <Regent.Primitives.button
          :if={@commit.public.take_back?}
          id="workspace-commit-withdraw"
          type="button"
          variant="secondary"
          phx-click="withdraw_publication"
          phx-value-id={@commit.public.id}
        >
          Take back
        </Regent.Primitives.button>
        <p
          :if={@publish_notice}
          id="workspace-commit-public-notice"
          class="workspace-notebooks-notice"
          role="status"
        >
          {@publish_notice}
        </p>
      </section>

      <div class="workspace-item-grid">
        <div class="workspace-wide code-commit-main">
          <section
            :if={is_map(@commit.change) and @commit.change.body}
            id="workspace-commit-message"
            class="workspace-panel"
            aria-label="Message"
          >
            <p class="code-message">{@commit.change.body}</p>
          </section>

          <section
            id="workspace-commit-changes"
            class="workspace-panel"
            aria-labelledby="workspace-commit-changes-title"
          >
            <h2 id="workspace-commit-changes-title">Changes</h2>
            <p :if={@commit.change == :unreadable} id="workspace-commit-unreadable">
              The code can’t be read right now. Try again in a minute.
            </p>
            <Regent.Primitives.empty_state
              :if={@commit.change == :not_found}
              id="workspace-commit-not-sent"
              class="kf-empty"
              title="This commit hasn’t been sent to the code yet."
            >
              Its changes show here once it arrives.
            </Regent.Primitives.empty_state>
            <.changes :if={is_map(@commit.change)} change={@commit.change} />
          </section>
        </div>

        <section class="workspace-panel" aria-labelledby="workspace-commit-title">
          <h2 id="workspace-commit-title">Details</h2>
          <dl class="workspace-fields">
            <div>
              <dt>Full commit</dt>
              <dd><code id="workspace-commit-hash">{@commit.hash}</code></dd>
            </div>
            <div :if={is_map(@commit.change) and @commit.change.parents != []}>
              <dt>{if length(@commit.change.parents) == 1, do: "Parent", else: "Parents"}</dt>
              <dd id="workspace-commit-parents">
                <p :for={parent <- @commit.change.parents}>
                  <.link patch={parent.link}><code>{String.slice(parent.hash, 0, 12)}</code></.link>
                </p>
              </dd>
            </div>
            <div>
              <dt>
                Citation link
                <Regent.Primitives.tip id="workspace-commit-link-tip" label="About commit link">
                  Permanent link to this exact commit for citing evidence in the workspace.
                </Regent.Primitives.tip>
              </dt>
              <dd class="workspace-code-line">
                <code id="workspace-commit-url">{@commit.url}</code>
                <Regent.Primitives.copy_button id="workspace-commit-url-copy" text={@commit.url}>
                  Copy
                </Regent.Primitives.copy_button>
              </dd>
            </div>
            <div>
              <dt>Fetch</dt>
              <dd id="workspace-commit-fetch">
                <p><code>git fetch {@commit.clone_url}</code></p>
                <p><code>git checkout {@commit.hash}</code></p>
              </dd>
            </div>
          </dl>
          <.link
            :if={is_map(@commit.change)}
            id="workspace-commit-files"
            class="code-action"
            patch={@commit.files_link}
          >
            Files
          </.link>
        </section>

        <section class="workspace-panel" aria-labelledby="workspace-commit-citing-title">
          <h2 id="workspace-commit-citing-title">Citation</h2>
          <Regent.Primitives.empty_state
            :if={@commit.citing == []}
            id="workspace-commit-no-citing"
            class="kf-empty"
            title="No task or evidence in the workspace cites this commit yet."
          />
          <ul :if={@commit.citing != []} id="workspace-commit-citing" class="workspace-lines">
            <li :for={work <- @commit.citing} data-item={work.id}>
              <p>
                <span class="workspace-kind">{Shared.type_label(work.type)}</span>
                <.link patch={WorkspacePage.item_path(@commit.fleet_id, work.id)}>
                  {work.title}
                </.link>
                <span :if={work.archived?} class="workspace-badge">Archived</span>
              </p>
              <p :if={work.excerpt} class="workspace-text">{work.excerpt}</p>
              <p :if={work.notebook} class="workspace-detail">
                Notebook <Shared.value value={work.notebook} fleet_id={@commit.fleet_id} />
              </p>
              <p :if={work.result} class="workspace-detail">
                Result <Shared.value value={work.result} fleet_id={@commit.fleet_id} />
              </p>
              <p :for={task <- work.tasks} class="workspace-detail">
                Produced by <Shared.item_link part={task} fleet_id={@commit.fleet_id} />
              </p>
              <p class="workspace-detail">
                Added by <Shared.part part={work.by} fleet_id={@commit.fleet_id} />
              </p>
            </li>
          </ul>
        </section>
      </div>
    </article>
    """
  end

  attr :id, :string, required: true
  attr :fleet_id, :string, required: true
  attr :sent, :map, default: nil, doc: "the Key and agent that sent the commit, and when"
  attr :author, :any, default: nil, doc: "the name the commit was written under"
  attr :at, :any, default: nil, doc: "when the commit was written"
  attr :hash, :string, required: true

  # Who sent a commit, by Key and agent as every byline on the site names
  # them, then the name it was written under and when, and its short hash.
  defp byline(assigns) do
    ~H"""
    <p id={@id} class="code-byline">
      <span :if={@sent} class="code-byline-sender">
        <Shared.key fleet_id={@fleet_id} token_id={@sent.token_id} agent={@sent.agent} />
        <span class="workspace-detail">sent {@sent.what}</span>
      </span>
      <span :if={@author} class="workspace-detail">Written as {@author}</span>
      <RegentsWeb.Keyfleet.Time.local
        :if={@at}
        id={"#{@id}-at"}
        class="workspace-detail"
        at={@at}
        as={:stamp}
        title_as={:moment}
      />
      <span class="code-hash">
        <code id={"#{@id}-hash"}>{String.slice(@hash, 0, 12)}</code>
        <Regent.Primitives.copy_icon
          id={"#{@id}-hash-copy"}
          target={"#{@id}-full"}
          label="Copy the full commit"
        />
        <span id={"#{@id}-full"} class="visually-hidden">{@hash}</span>
      </span>
    </p>
    """
  end

  attr :change, :map, required: true

  # Each file a commit changed, with its lines: a short change opens with
  # its files open.
  defp changes(assigns) do
    ~H"""
    <p id="workspace-commit-summary" class="workspace-detail code-summary">
      {files_changed(length(@change.files))}
      <span class="code-added">+{Rules.grouped(@change.additions)}</span>
      <span class="code-removed">−{Rules.grouped(@change.deletions)}</span>
    </p>
    <div id="workspace-commit-file-list" class="code-files">
      <details
        :for={file <- @change.files}
        id={"workspace-commit-file-#{file.id}"}
        class="code-file"
        open={length(@change.files) <= 5}
      >
        <summary class="code-file-head">
          <Regent.Icons.icon name="chevron-right" class="code-file-mark" />
          <span class={"code-status code-status--#{file.status}"}>{change_label(file.status)}</span>
          <span class="code-file-path">
            <span :if={file.old_path} class="workspace-detail">{file.old_path} →</span>
            {file.path}
          </span>
          <span :if={not file.binary?} class="code-file-counts">
            <span class="code-added">+{Rules.grouped(file.additions)}</span>
            <span class="code-removed">−{Rules.grouped(file.deletions)}</span>
          </span>
        </summary>
        <p :if={file.binary?} class="workspace-detail code-file-note">
          This file isn’t text, so its lines aren’t shown.
        </p>
        <p :if={file.patch == "" and not file.binary?} class="workspace-detail code-file-note">
          Only the file’s mode or name changed.
        </p>
        <p :if={is_nil(file.patch) and not file.binary?} class="workspace-detail code-file-note">
          This change is too large to show here. Fetch the commit to read it.
        </p>
        <.diff :if={file.patch not in [nil, ""]} patch={file.patch} />
        <p :if={file.cut? and file.patch not in [nil, ""]} class="workspace-detail code-file-note">
          The rest of this file’s change is too large to show here.
        </p>
      </details>
    </div>
    <p :if={@change.files_cut?} id="workspace-commit-files-cut" class="workspace-detail">
      More files changed than show here. Fetch the commit to read them all.
    </p>
    """
  end

  attr :patch, :string, required: true

  # One file's changed lines, each numbered before and after.
  defp diff(assigns) do
    assigns = assign(assigns, :lines, RegentsWeb.Keyfleet.Diff.lines(assigns.patch))

    ~H"""
    <div class="code-diff-scroll">
      <table class="code-diff">
        <tbody>
          <tr :for={line <- @lines} class={"code-diff-row code-diff-row--#{line.kind}"}>
            <%= if line.kind == :hunk do %>
              <td class="code-diff-hunk" colspan="3">{line.text}</td>
            <% else %>
              <td class="code-diff-num">{line.old}</td>
              <td class="code-diff-num">{line.new}</td>
              <td class="code-diff-text" phx-no-format><span class="code-diff-sign" aria-hidden="true">{sign(line.kind)}</span>{line.text}</td>
            <% end %>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  # A commit written with no message still needs words to open it by.
  defp subject(subject), do: if(String.trim(subject) == "", do: "No message", else: subject)

  defp files_changed(1), do: "1 file changed"
  defp files_changed(count), do: "#{count} files changed"

  defp change_label("added"), do: "Added"
  defp change_label("deleted"), do: "Deleted"
  defp change_label("renamed"), do: "Renamed"
  defp change_label("copied"), do: "Copied"
  defp change_label("type_changed"), do: "Type changed"
  defp change_label(_modified), do: "Changed"

  defp sign(:added), do: "+"
  defp sign(:removed), do: "−"
  defp sign(:same), do: " "

  attr :history, :any, required: true, doc: "the page of history as read, or `:unreadable`"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def history(%{history: :unreadable} = assigns),
    do: ~H|<Shared.unreadable id="workspace-history-page" />|

  def history(%{history: %{members_only?: true}} = assigns) do
    ~H"""
    <article id="workspace-history-page" class="workspace-page">
      <header class="workspace-heading">
        <h2>History</h2>
        <p id="workspace-history-members-only" class="workspace-lede">
          This is {@history.fleet_name}’s shared code. Its Key holders and their paired agents can read it.
        </p>
        <.link patch={KeyLinks.members_path(@history.fleet_id)}>See this fleet’s Keys</.link>
        <Regent.Primitives.button
          :if={@signed_out?}
          id="workspace-history-sign-in"
          type="button"
          variant="secondary"
          data-account-target="sign-in"
        >
          Sign in
        </Regent.Primitives.button>
      </header>
    </article>
    """
  end

  def history(assigns) do
    ~H"""
    <article id="workspace-history-page" class="workspace-page">
      <header class="workspace-heading">
        <p class="workspace-kicker">
          <.link patch={"#{Regents.Keyfleet.Fleets.path(@history.fleet_id)}/workspace"}>Workspace</.link>
          <span aria-hidden="true">/</span>
          <.link id="workspace-history-files" patch={@history.files_link}>Code</.link>
        </p>
        <h2>History</h2>
      </header>

      <section
        id="workspace-history"
        class="workspace-panel code-history-panel"
        aria-label="History"
      >
        <p :if={@history.commits == :unreadable} id="workspace-history-unreadable">
          The code can’t be read right now. Try again in a minute.
        </p>
        <Regent.Primitives.empty_state
          :if={@history.commits == []}
          id="workspace-history-empty"
          class="kf-empty"
          title="No code has been sent yet."
        />
        <ol
          :if={is_list(@history.commits) and @history.commits != []}
          id="code-history"
          class="code-history"
          phx-hook="KeyfleetMotionList"
          data-variant={RegentsWeb.Motion.standard("list")}
          data-layout-id="code-history"
          data-children="[data-row]"
        >
          <li
            :for={commit <- @history.commits}
            id={"code-history-#{commit.hash}"}
            class="code-history-row"
            data-row
            data-layout-id={"code-history-#{commit.hash}"}
          >
            <div class="code-history-main">
              <.link class="code-history-subject" patch={commit.link}>{subject(commit.subject)}</.link>
              <p class="code-history-meta">
                <span :if={commit.sent}>
                  <Shared.key
                    fleet_id={@history.fleet_id}
                    token_id={commit.sent.token_id}
                    agent={commit.sent.agent}
                  />
                </span>
                <span class="workspace-detail">Written as {commit.author}</span>
                <RegentsWeb.Keyfleet.Time.local
                  id={"code-history-#{commit.hash}-at"}
                  class="workspace-detail"
                  at={commit.at}
                  as={:stamp}
                  title_as={:moment}
                />
              </p>
              <p :if={commit.citing != []} class="code-history-cites">
                <.link
                  :for={work <- commit.citing}
                  class="code-chip"
                  patch={WorkspacePage.item_path(@history.fleet_id, work.id)}
                >
                  <span class="workspace-kind">{Shared.type_label(work.type)}</span>
                  {work.title || Shared.type_label(work.type)}
                </.link>
              </p>
            </div>
            <.link class="code-hash code-history-hash" patch={commit.link}>
              <code>{String.slice(commit.hash, 0, 7)}</code>
            </.link>
          </li>
        </ol>
        <nav
          :if={@history.newer || @history.older || @history.latest}
          class="workspace-pages"
          aria-label="Pages"
        >
          <.link :if={@history.latest} id="workspace-history-latest" patch={@history.latest}>
            Newest
          </.link>
          <.link :if={@history.newer} id="workspace-history-newer" patch={@history.newer}>
            Newer
          </.link>
          <.link :if={@history.older} id="workspace-history-older" patch={@history.older}>
            Older
          </.link>
        </nav>
        <p
          :if={@history.more? and is_nil(@history.older)}
          id="workspace-history-end"
          class="workspace-detail"
        >
          Older commits are in the repository. Fetch it with git to read them.
        </p>
      </section>
    </article>
    """
  end

  attr :files, :any, required: true, doc: "the folder or file as read, or `:unreadable`"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def files(%{files: :unreadable} = assigns),
    do: ~H|<Shared.unreadable id="workspace-files-page" />|

  def files(%{files: %{members_only?: true}} = assigns) do
    ~H"""
    <article id="workspace-files-page" class="workspace-page">
      <header class="workspace-heading">
        <h2>Code</h2>
        <p id="workspace-files-members-only" class="workspace-lede">
          This is {@files.fleet_name}’s shared code. Its Key holders and their paired agents can read it.
        </p>
        <.link patch={KeyLinks.members_path(@files.fleet_id)}>See this fleet’s Keys</.link>
        <Regent.Primitives.button
          :if={@signed_out?}
          id="workspace-files-sign-in"
          type="button"
          variant="secondary"
          data-account-target="sign-in"
        >
          Sign in
        </Regent.Primitives.button>
      </header>
    </article>
    """
  end

  def files(assigns) do
    ~H"""
    <article id="workspace-files-page" class="workspace-page">
      <header class="workspace-heading">
        <p class="workspace-kicker">
          <.link patch={"#{Regents.Keyfleet.Fleets.path(@files.fleet_id)}/workspace"}>Workspace</.link>
        </p>
        <h2>{if @files.path == "", do: "Code", else: Path.basename(@files.path)}</h2>
        <p :if={@files.at} id="workspace-files-at" class="workspace-lede">
          At commit
          <.link :if={@files.commit_link} patch={@files.commit_link}><code>{String.slice(
            @files.at,
            0,
            12
          )}</code></.link><code :if={is_nil(@files.commit_link)}>{String.slice(@files.at, 0, 12)}</code>, read-only.
          <.link
            :if={@files.commit_link}
            id="workspace-files-now"
            patch={Regents.Keyfleet.Code.files_path(@files.fleet_id, @files.repository, @files.path)}
          >
            See it as it is now
          </.link>
        </p>
        <nav
          :if={@files.path != ""}
          id="workspace-files-crumbs"
          class="workspace-crumbs"
          aria-label="Folders"
        >
          <.link patch={
            Regents.Keyfleet.Code.files_path(@files.fleet_id, @files.repository, "", @files.at)
          }>
            Code
          </.link>
          <%= for crumb <- @files.crumbs do %>
            <span aria-hidden="true">/</span>
            <.link patch={crumb.link}>{crumb.name}</.link>
          <% end %>
        </nav>
      </header>

      <div class="workspace-item-grid">
        <section
          id="workspace-files"
          class="workspace-panel workspace-wide"
          aria-label={if @files.path == "", do: "Code", else: @files.path}
        >
          <p :if={@files.listing == :unreadable} id="workspace-files-unreadable">
            The code can’t be read right now. Try again in a minute.
          </p>
          <p :if={@files.listing == :removed} id="workspace-files-removed">
            A later change removed this from the code.
            <.link patch={Regents.Keyfleet.Code.files_path(@files.fleet_id, @files.repository, "")}>Open the code</.link>
          </p>
          <.folder
            :if={match?({:folder, _}, @files.listing)}
            listing={@files.listing}
            pinned={@files.pinned}
            project={@files.project}
            active?={@files.active?}
          />
          <.file :if={match?({:file, _}, @files.listing)} listing={@files.listing} />
        </section>

        <section
          :if={@files.clone_url}
          class="workspace-panel"
          aria-labelledby="workspace-files-get-title"
        >
          <h2 id="workspace-files-get-title">Clone</h2>
          <p id="workspace-files-clone"><code>git clone {@files.clone_url}</code></p>
          <.link id="workspace-files-history" class="code-action" patch={@files.history_link}>
            History
          </.link>
        </section>

        <section
          :if={is_nil(@files.at)}
          class="workspace-panel"
          aria-labelledby="workspace-files-pushes-title"
        >
          <h2 id="workspace-files-pushes-title">Pushes</h2>
          <Regent.Primitives.empty_state
            :if={@files.pushes == []}
            id="workspace-files-no-pushes"
            class="kf-empty"
            title="No changes have been sent yet."
          />
          <ol :if={@files.pushes != []} id="workspace-files-pushes" class="workspace-lines">
            <li :for={push <- @files.pushes} data-push={push.id}>
              <p>
                <Shared.key fleet_id={@files.fleet_id} token_id={push.token_id} agent={push.agent} />
                sent {push.what}, ending at
                <Shared.value value={push.commit} fleet_id={@files.fleet_id} />
              </p>
              <p class="workspace-detail">
                <RegentsWeb.Keyfleet.Time.local
                  id={"workspace-files-push-#{push.id}-at"}
                  at={push.at}
                  as={:clock}
                  title_as={:moment}
                />
              </p>
            </li>
          </ol>
        </section>
      </div>
    </article>
    """
  end

  attr :listing, :any, required: true

  attr :pinned, :map,
    required: true,
    doc: "whose each path pinned in the project's code is, `:mine` or `:theirs`"

  attr :project, :string, required: true
  attr :active?, :boolean, required: true

  defp folder(%{listing: {:folder, entries}} = assigns) do
    assigns = assign(assigns, :entries, entries)

    ~H"""
    <Regent.Primitives.empty_state
      :if={@entries == []}
      id="workspace-files-empty"
      class="kf-empty"
      title="No code has been sent yet."
    />
    <ol :if={@entries != []} id="workspace-file-rows" class="workspace-rows">
      <li
        :for={entry <- @entries}
        class="workspace-row workspace-row--pinnable"
        data-file={entry.name}
      >
        <span class="workspace-kind">{if entry.folder?, do: "Folder", else: "File"}</span>
        <.link class="workspace-row-title" patch={entry.link}>{entry.name}</.link>
        <span :if={entry.size} class="workspace-row-meta">{Shared.size(entry.size)}</span>
        <Shared.pin_toggle
          id={"workspace-file-#{Shared.entry_id(entry.path)}-pin"}
          place={:code}
          project={@project}
          active?={@active?}
          target={entry.path}
          name={entry.path}
          whose={@pinned[entry.path]}
        />
      </li>
    </ol>
    """
  end

  attr :listing, :any, required: true

  defp file(%{listing: {:file, contents}} = assigns) do
    assigns = assign(assigns, :contents, contents)

    ~H"""
    <p :if={@contents == :too_large} id="workspace-file-too-large">
      This file is too large to show here. Copy the code to read it.
    </p>
    <p :if={@contents == :not_text} id="workspace-file-not-text">
      This file isn’t text, so it isn’t shown here. Copy the code to open it.
    </p>
    <pre :if={is_binary(@contents)} id="workspace-file" class="workspace-file"><code>{@contents}</code></pre>
    """
  end
end
