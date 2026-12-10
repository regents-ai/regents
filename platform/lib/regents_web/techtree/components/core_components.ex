defmodule RegentsWeb.Techtree.CoreComponents do
  @moduledoc """
  The small set of pieces every page is built from.

  Each one is presentation only: it decides how something reads, never what is
  true. Values arrive already resolved from the imported catalog, and every one
  of them is escaped as text — nothing on this site renders markup that came
  from a document.

  Commands are the one place that needs care. An installation or run
  instruction is always held as a list of arguments, because that is the only
  form a machine should ever be handed. Turning it into a single line is a
  courtesy for a human reader, done here, at the last moment, and never used as
  the thing that runs.
  """

  use Phoenix.Component

  alias RegentsWeb.Techtree.Format

  @doc """
  Compact LiveView pagination bar for lists exceeding their page size.
  Uses `phx-click` events so URL query parameters (such as `?data=huge&dir=rtl`)
  are preserved automatically.
  """
  attr :id, :string, required: true
  attr :pagination, :map, required: true
  attr :event, :string, required: true
  attr :noun, :string, default: "items"

  def pager(assigns) do
    ~H"""
    <nav
      :if={@pagination.paginated?}
      id={@id}
      class="tt-pager"
      aria-label={"Pagination for #{@noun}"}
    >
      <p class="tt-pager__summary">
        Showing {Format.int(@pagination.start_index)}–{Format.int(@pagination.end_index)} of {Format.int(
          @pagination.total
        )} {@noun}
      </p>
      <div class="tt-pager__controls">
        <button
          type="button"
          class="tt-pager__btn"
          phx-click={@event}
          phx-value-page={max(1, @pagination.page - 1)}
          disabled={@pagination.page <= 1}
        >
          Previous
        </button>
        <span class="tt-pager__page">
          Page {Format.int(@pagination.page)} of {Format.int(@pagination.total_pages)}
        </span>
        <button
          type="button"
          class="tt-pager__btn"
          phx-click={@event}
          phx-value-page={min(@pagination.total_pages, @pagination.page + 1)}
          disabled={@pagination.page >= @pagination.total_pages}
        >
          Next
        </button>
      </div>
    </nav>
    """
  end

  @doc """
  Show the fingerprint a document is filed under, optionally linking to it.

  The value wraps rather than overflowing: on a phone a fingerprint is four
  lines of characters, and a reader comparing one against another needs to see
  all of it.
  """
  attr :value, :string, required: true
  attr :href, :string, default: nil

  def digest(assigns) do
    ~H"""
    <span class="digest">
      <%= if @href do %>
        <a href={@href}>{@value}</a>
      <% else %>
        {@value}
      <% end %>
    </span>
    """
  end

  @doc """
  Show one command, built from the arguments that make it up.

  The copy control hands over exactly the characters shown, and nothing on this
  site ever runs them: what a reader copies is what the release published, and
  where it is run is their business.
  """
  attr :argv, :list, default: nil

  attr :lines, :list,
    default: nil,
    doc:
      "ordered {:command, argv}, {:chain, [argv, ...]}, and {:comment, text} lines for one copyable shell block"

  attr :label, :string, default: nil
  attr :copy, :boolean, default: true
  attr :id, :string, default: nil

  def command_block(assigns) do
    command = command_text(assigns)

    assigns =
      assigns
      |> assign(:command, command)
      |> assign(:copy_id, assigns.id || command_id(command, assigns.label))

    ~H"""
    <Regent.Structure.panel class="command rg-support-panel">
      <div class="command__head">
        <p class="command__label">{@label || "Command"}</p>
        <Regent.Primitives.copy_button
          :if={@copy}
          id={@copy_id}
          target={"#{@copy_id}-text"}
          class="command__copy"
        >
          Copy
        </Regent.Primitives.copy_button>
      </div>
      <pre
        id={"#{@copy_id}-text"}
        class="command__block"
        tabindex="0"
        role="region"
        aria-label="Command"
      ><code>{@command}</code></pre>
    </Regent.Structure.panel>
    """
  end

  @doc """
  Show one line of instruction meant for an agent rather than a shell.

  It carries the same copy control a command does, because a reader hands it
  over the same way. It is drawn differently on purpose: no prompt character in
  front of it, prose rather than mono, and it wraps instead of running off the
  side, because it is a sentence and a reader has to be able to read all of it.
  """
  attr :text, :string, required: true
  attr :label, :string, required: true
  attr :id, :string, required: true
  attr :copy_variant, :string, default: "secondary"

  def prompt_block(assigns) do
    ~H"""
    <Regent.Structure.panel class="command command--prose rg-support-panel">
      <div class="command__head">
        <p class="command__label">{@label}</p>
        <Regent.Primitives.copy_button
          id={@id}
          target={"#{@id}-text"}
          variant={@copy_variant}
          class="command__copy"
        >
          Copy
        </Regent.Primitives.copy_button>
      </div>
      <p id={"#{@id}-text"} class="command__block">{@text}</p>
    </Regent.Structure.panel>
    """
  end

  @doc """
  What a machine needs before a Climb can run on it, from the release's
  published minimums, with any needs particular to one page added after them.
  """
  attr :minimums, :map, required: true
  attr :provider, :boolean, required: true
  attr :hermes, :boolean, required: true
  slot :inner_block

  def requirements(assigns) do
    ~H"""
    <ul class="needs">
      <li>macOS or Linux</li>
      <li :if={@minimums["uv"]}>uv {@minimums["uv"]} or later</li>
      <li :if={@minimums["python"]}>Python {@minimums["python"]}, installed for you by uv</li>
      <li :if={@minimums["docker_required"]}>Docker, running</li>
      <li :if={@hermes && @minimums["hermes_version"]}>
        Hermes {@minimums["hermes_version"]} or later
      </li>
      <li :if={@provider}>An account with a model provider you choose; its calls may cost money</li>
      {render_slot(@inner_block)}
    </ul>
    """
  end

  @doc """
  A list of short facts, one per row.
  """
  slot :fact do
    attr :term, :string, required: true
  end

  def definition_list(assigns) do
    ~H"""
    <dl class="facts">
      <%= for fact <- @fact do %>
        <dt class="facts__term">{fact.term}</dt>
        <dd class="facts__value">{render_slot(fact)}</dd>
      <% end %>
    </dl>
    """
  end

  @doc """
  Say something the reader would be worse off for missing.
  """
  attr :title, :string, required: true
  attr :attention, :boolean, default: false
  slot :inner_block, required: true

  def warning_callout(assigns) do
    ~H"""
    <aside class={["callout", @attention && "callout--attention"]}>
      <p class="callout__title">{@title}</p>
      {render_slot(@inner_block)}
    </aside>
    """
  end

  @doc """
  What a Climb is measuring, said as a question a reader can answer.
  """
  @spec purpose_words(String.t()) :: String.t()
  def purpose_words("component_uplift"), do: "Does one added component make the agent better?"
  def purpose_words("harness_comparison"), do: "Does one harness do better than another?"
  def purpose_words(other), do: plain_words(other)

  @doc """
  What is allowed to differ between the two runs.
  """
  @spec mutation_words(String.t()) :: String.t()
  def mutation_words("skill_insertion"), do: "One skill is added. Nothing else may differ."

  def mutation_words("skill_replacement"),
    do: "One skill is replaced by another. Nothing else may differ."

  def mutation_words("model_substitution"),
    do: "Only the model's weights change. Nothing else may differ."

  def mutation_words(other), do: plain_words(other)

  defp plain_words(value) when is_binary(value) do
    value |> String.replace("_", " ") |> String.capitalize()
  end

  defp plain_words(value), do: to_string(value)

  @doc """
  Ordered CLI lines for turning a NeMo-Relay trajectory into an Everystate trace,
  emitting a formal proof draft, signing it with hybrid PQ keys, and submitting it.
  """
  @spec nemo_relay_cli_lines() :: [
          {:command, [String.t()]} | {:chain, [[String.t()]]}
        ]
  def nemo_relay_cli_lines do
    [
      {:command,
       [
         "python3",
         "runners/eval_build/nemo_relay_import.py",
         "--input",
         "relay.json",
         "--out-everystate",
         "trace.jsonl",
         "--emit-formal-draft",
         "draft.json",
         "--tla-spec",
         "formal/models/SessionHistoryIsolation.tla"
       ]},
      {:chain,
       [
         [
           "regents",
           "techtree",
           "formal",
           "sign",
           "draft.json",
           "--algorithm",
           "hybrid",
           "--out",
           "proof.json"
         ],
         ["regents", "techtree", "formal", "submit", "--file", "proof.json"]
       ]}
    ]
  end

  @doc "The NeMo-Relay → Everystate → PQ sign CLI handoff formatted as shell lines."
  @spec nemo_relay_cli_text() :: String.t()
  def nemo_relay_cli_text, do: command_text(%{argv: nil, lines: nemo_relay_cli_lines()})

  # Display only. An argument that would need quoting in a shell is shown
  # quoted, so that what a reader copies is what the argument list means.
  defp display_command(argv), do: Enum.map_join(argv, " ", &quote_argument/1)

  defp command_text(%{argv: argv, lines: nil}) when is_list(argv),
    do: display_command(argv)

  defp command_text(%{argv: nil, lines: lines}) when is_list(lines) do
    Enum.map_join(lines, "\n", fn
      {:command, argv} when is_list(argv) ->
        display_command(argv)

      {:chain, argvs} when is_list(argvs) and argvs != [] ->
        Enum.map_join(argvs, " && ", &display_command/1)

      {:comment, text} when is_binary(text) ->
        "# " <> text
    end)
  end

  defp command_text(_assigns) do
    raise ArgumentError, "command_block requires exactly one of :argv or :lines"
  end

  # A stable name for the copy control, derived from what it copies, so that a
  # page holding several commands does not have to name each one by hand.
  defp command_id(command, label) do
    digest = :crypto.hash(:sha256, [label || "", command]) |> Base.encode16(case: :lower)
    "copy-command-" <> String.slice(digest, 0, 12)
  end

  defp quote_argument(argument) do
    if String.match?(argument, ~r|\A[A-Za-z0-9_@%+=:,./-]+\z|) do
      argument
    else
      "'" <> String.replace(argument, "'", "'\\''") <> "'"
    end
  end
end
