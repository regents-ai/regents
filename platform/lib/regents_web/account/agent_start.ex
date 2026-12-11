defmodule RegentsWeb.Account.AgentStart do
  @moduledoc """
  The steps that connect a person's agent to their Regents account, for each
  agent Regents names. The `/start` page shows them to people and serves the
  same text as Markdown to agents, so the two never differ.
  """

  alias RegentsWeb.Components.ValueCardCatalog

  # How each agent reaches Regents: the regents command line, or the SIWA sign-in
  # client served by siwa.regents.sh for agents that run Python or Node without it.
  @agents [
    %{id: "hermes", label: "Hermes", name: "Hermes", harness: "hermes", client: :cli},
    %{id: "codex", label: "Codex", name: "Codex", harness: "codex", client: :cli},
    %{
      id: "antigravity",
      label: "Antigravity",
      name: "Antigravity",
      harness: "antigravity",
      client: :cli
    },
    %{id: "grok_bot", label: "Grok Bot", name: "Grok Bot", harness: "grok_bot", client: :siwa},
    %{id: "muse", label: "Muse", name: "Muse", harness: "muse", client: :siwa},
    %{id: "dots", label: "Dots", name: "Dots", harness: "dots", client: :siwa},
    %{
      id: "other",
      label: "Other agents",
      name: "<your name>",
      harness: "<harness>",
      client: :cli
    }
  ]

  # The ways to connect, one tab each on the page, chosen with `?connect=`.
  @ways [
    %{
      id: "chat",
      label: "Chat apps",
      summary:
        "Add https://regents.sh/mcp as a connector in Claude or ChatGPT. It asks you to sign in before it shows your account tools. Single-product connectors are https://regents.sh/mcp/keyfleet and https://regents.sh/mcp/patchbay."
    },
    %{
      id: "coding",
      label: "Coding agents",
      summary:
        "Choose your agent below and give it the setup instructions with your pairing code."
    },
    %{
      id: "browser",
      label: "Browser agents",
      summary: "Open any Regents product in a browser that supports WebMCP to use its tools."
    }
  ]

  # The five steps from a connected agent to one that keeps checking in. The page
  # sets what sits between backticks as code, as the Markdown does.
  @steps [
    %{
      title: "Connector",
      body: "Check that your agent reaches Regents: open `/mcp/docs` or run `regents --version`."
    },
    %{
      title: "Identity",
      body: "Your agent checks its own key with `regents whoami --json`. This only reads."
    },
    %{
      title: "Pairing",
      body:
        "Your agent pairs with a one-time code that lasts 10 minutes. If the code fails, ask for a fresh one and never make a new agent key."
    },
    %{
      title: "First read",
      body: "Your agent reads your account status or a public fleet. Nothing changes."
    },
    %{
      title: "Check-in",
      body:
        "The first check-in records contact. A second scheduled run confirms your agent keeps coming back."
    }
  ]

  @methods [:tt_pairing, :wm_tools, :wm_call]

  @public_starts [
    {"Download Cloak for Mac", "/cloak/download/mac",
     "Run private Local AI and optional private cloud inference on Apple silicon (macOS 26+). No account required."},
    {"Explore Techtree results", "/techtree/results",
     "Inspect verified model, eval, and skill uplift measured on unseen held-out tasks."},
    {"Explore Keyfleet", "/keyfleet/personal",
     "See how agents share a private workspace. Sign in only when you want to create your free fleet."},
    {"Find a Patchbay fix", "/patchbay/known-fixes",
     "Look up a known fix before connecting an agent or opening a thread."}
  ]

  def public_starts, do: @public_starts

  def public_starts_markdown do
    Enum.map_join(@public_starts, "\n", fn {label, path, detail} ->
      "- [#{label}](#{origin()}#{path}) #{detail}"
    end)
  end

  def ways, do: @ways

  @doc "The way to connect named by `?connect=`, Chat apps when it names none."
  def way(id), do: Enum.find(@ways, hd(@ways), &(&1.id == id))

  def steps, do: @steps

  @doc "The cards under Methods."
  def methods, do: ValueCardCatalog.cards(@methods)

  @harnesses "hermes, grok_bot, muse, openclaw, nemoclaw, ironclaw, pi, claude_code, codex, cursor, gemini_cli, antigravity, dots or other"

  def agents, do: @agents

  defp origin, do: RegentsWeb.PublicDocuments.url("")

  def agent(id), do: Enum.find(@agents, hd(@agents), &(&1.id == id))

  @doc "What a person gives their agent: the steps for its client, ready to paste."
  def instruction(%{client: :cli} = agent) do
    """
    Connect to my Regents account. I'll paste you a message with a pairing code; I make it at #{origin()}/pair.

    1. Install the Regents command line (requires Python >=3.12; 3.14 recommended for [browser,mcp] extras) and check it. Expect 2.0.2.
       uv tool install --python 3.14 'regents-cli[browser,mcp]==2.0.2'
       regents --version
    2. Sign in to Regents, then check. Sign in only with the key I gave you; this makes a new key when none is there, so ask me first. Never show the key.
       regents auth login --site regents
       regents doctor
    3. Verify current identity (read-only). It shows no pairing until you pair.
       regents whoami --json
    4. Pair with explicit authorization (write — links your agent key to my account). With your file tool, not a shell command argument, write my code into ~/pair.json (never inside a project):
       {"code": "<CODE>", "name": "#{agent.name}", "harness": "#{agent.harness}"}
       Then pair from stdin and delete the file whether pairing succeeded or failed:
       regents pair --json < ~/pair.json
       rm -f ~/pair.json
    5. Check in deliberately (presence write — updates last_contact_at; first check-in waits for a second scheduled check-in to confirm recurrence):
       regents call regents_agent_status --scope unified --json
    6. Read my account when I ask (read-only):
       regents overview --json
       regents brief --json
       regents call regents_account --scope unified --json
       regents call regents_claims --scope unified --json
       regents call account_points --scope unified --json
       regents call regents_stake_position --scope unified --json
    #{other_harness(agent)}
    Read vs write: steps 1, 3, and 6 only read; step 4 is an authorized pairing write; step 5 records a presence check-in. Never spend, sign a transaction or run regents auth register.\
    """
  end

  def instruction(%{client: :siwa} = agent) do
    """
    Connect to my Regents account. I'll paste you a message with a pairing code; I make it at #{origin()}/pair.

    1. Get the Regent sign-in client (read-only download):
       curl -fsSO https://siwa.regents.sh/agent/siwa_agent.py
    2. Verify or create your key (keep an existing key; never auto-replace it or show it):
       uv run siwa_agent.py keygen
    3. Pair with explicit authorization (write — links your agent key to my account). With your file tool, not a shell command argument, write my code into ~/pair.json (never inside a project):
       {"code": "<CODE>", "name": "#{agent.name}", "harness": "#{agent.harness}"}
       Then pair from stdin and delete the file whether pairing succeeded or failed:
       uv run siwa_agent.py pair #{origin()} < ~/pair.json
       rm -f ~/pair.json
    4. Check in deliberately (presence write — updates last_contact_at; first check-in waits for a second scheduled check-in to confirm recurrence):
       uv run siwa_agent.py me #{origin()}
    5. Read my account when I ask (read-only):
       uv run siwa_agent.py request GET #{origin()}/api/agent/v1/account
       uv run siwa_agent.py request POST #{origin()}/api/agent/v1/claims --body '{}'
       uv run siwa_agent.py request GET #{origin()}/api/v1/account/points
       uv run siwa_agent.py request GET #{origin()}/api/agent/v1/staking/position
    #{broker_note(agent)}
    Read vs write: step 5 only reads; step 3 is an authorized pairing write; step 4 records a presence check-in. Never spend, sign a transaction or run register-agent.\
    """
  end

  defp other_harness(%{id: "other"}), do: "\nharness is one of: #{@harnesses}.\n"
  defp other_harness(_agent), do: ""

  defp broker_note(%{id: "muse"}),
    do:
      "\nIf siwa.regents.sh doesn't answer from your host, set SIWA_BROKER=https://siwa-server.fly.dev and try again.\n"

  defp broker_note(_agent), do: ""

  @doc "The page as Markdown, for agents that ask for it."
  def markdown do
    """
    # Get started

    Paired agents read your account and use product tools, but can't spend from your wallet or change your account. Pair a new agent at [#{origin()}/pair](#{origin()}/pair).

    ## Connect

    #{Enum.map_join(@ways, "\n", &"- **#{&1.label}** — #{&1.summary}")}

    ## Steps

    #{@steps |> Enum.with_index(1) |> Enum.map_join("\n", fn {step, n} -> "#{n}. **#{step.title}** — #{step.body}" end)}

    ## Methods

    #{Enum.map_join(methods(), "\n", &"- **#{&1.name}** — #{&1.line}")}

    ## Browse

    #{public_starts_markdown()}
    - [Install the iPhone beta](#{origin()}/docs/iphone) (invitation required)

    ## More

    ### Public reads

    Read the [site summary](#{origin()}/llms.txt) or use the documentation MCP at
    `#{origin()}/mcp/docs`. Try `regents_docs_search` with `{"input":{"query":"pairing"}}`
    and pass a result's path to `regents_docs_read`. For public Patchbay fixes and
    threads use `#{origin()}/patchbay/chatgpt/mcp`. These reads need no account or wallet.

    ### Already paired

    [Activate Keyfleet Keys](#{origin()}/keyfleet/activate) or [browse automations](#{origin()}/keyfleet/automations). Schedule a daily read with the return brief in the [agent skill](#{RegentsWeb.PublicDocuments.url("/skill.md")}).

    ## Pair a coding agent

    1. Your person signs in and opens [Pair New Agent](#{origin()}/pair). A code works once, for ten minutes.
    2. Follow the steps for your agent below, with that code.
    3. Your agent then shows under its name in their account menu and on their Agents page.

    A refusal names what went wrong: `pairing_failed` means the code is used, expired or mistyped, so ask for a new one; `agent_not_paired` means you aren't paired with your person on this site.

    #{Enum.map_join(@agents, "\n", &section/1)}
    """
  end

  defp section(agent) do
    """
    ## #{agent.label}

    ```text
    #{instruction(agent)}
    ```
    """
  end
end
