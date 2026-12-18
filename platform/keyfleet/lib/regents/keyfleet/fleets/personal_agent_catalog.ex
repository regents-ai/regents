defmodule Regents.Keyfleet.Fleets.PersonalAgentCatalog do
  @moduledoc """
  Canonical catalog of personal AI agent runtimes across the ecosystem
  (including the 66+ personal agents tracked on personalagentbench.com/landscape
  alongside local coding harnesses), mapped into five connection surfaces:

    * `:cli` — Local CLI & self-hosted agents
    * `:desktop` — Desktop apps (macOS / Windows / Linux)
    * `:cloud` — Cloud & web VM assistants
    * `:messaging` — Message-thread assistants (iMessage, SMS, WhatsApp, Slack)
    * `:phone_email` — Phone, email & dedicated hardware assistants

  Every agent still pairs strictly via cryptographic SIWA (`RegentAgents.PairedAgent`);
  this catalog maps any runtime slug into its canonical `RegentAgents.Harness`
  atom plus a human-readable `runtime_label`, connection `surface`, and default
  `role_group` for the adaptive Personal Fleet Roster UI.
  """

  alias RegentAgents.Harness

  @type surface :: :cli | :desktop | :cloud | :messaging | :phone_email | :other

  @surfaces [
    {:cli, "Local CLI"},
    {:desktop, "Desktop"},
    {:cloud, "Cloud & Web"},
    {:messaging, "Messaging"},
    {:phone_email, "Phone & Email"},
    {:other, "Other"}
  ]

  @surface_atoms Enum.map(@surfaces, &elem(&1, 0))
  @surface_labels Map.new(@surfaces)

  @role_groups [
    {"general", "General"},
    {"coding", "Coding"},
    {"research", "Research"},
    {"comms", "Comms & Inbox"},
    {"errands", "Errands & Ops"},
    {"calendar", "Calendar & Life"},
    {"finance", "Finance & Bills"}
  ]

  @role_group_labels Map.new(@role_groups)

  # Native RegentAgents.Harness defaults (used when an already-paired agent has
  # no explicit Fleet AgentAssignment row yet).
  @native_defaults %{
    claude_code: %{label: "Claude Code", surface: :cli, role: "coding"},
    codex: %{label: "Codex", surface: :cli, role: "coding"},
    antigravity: %{label: "Antigravity", surface: :cli, role: "coding"},
    cursor: %{label: "Cursor", surface: :cli, role: "coding"},
    gemini_cli: %{label: "Gemini CLI", surface: :cli, role: "coding"},
    hermes: %{label: "Hermes Agent", surface: :cli, role: "research"},
    openclaw: %{label: "OpenClaw", surface: :cli, role: "errands"},
    ironclaw: %{label: "IronClaw", surface: :cli, role: "coding"},
    nemoclaw: %{label: "NemoClaw", surface: :cli, role: "coding"},
    pi: %{label: "Pi", surface: :cli, role: "coding"},
    claude: %{label: "Claude", surface: :cloud, role: "research"},
    chatgpt: %{label: "ChatGPT", surface: :cloud, role: "research"},
    dots: %{label: "OpenAI Dot", surface: :cloud, role: "errands"},
    muse: %{label: "Meta Muse", surface: :cloud, role: "errands"},
    grok_bot: %{label: "Grok Bot", surface: :messaging, role: "research"},
    other: %{label: "Personal Agent", surface: :other, role: "general"}
  }

  # Extended catalog covering personalagentbench.com/landscape/ personal agents
  # and local/desktop/cloud/messaging assistants beyond the 16 native harness icons.
  @landscape_entries %{
    # Local CLI & self-hosted
    "zeroclaw" => %{label: "ZeroClaw", surface: :cli, role: "errands", native: :other},
    "nanoclaw" => %{label: "NanoClaw", surface: :cli, role: "errands", native: :other},
    "nanobot" => %{label: "nanobot", surface: :cli, role: "errands", native: :other},
    "nanomuse" => %{label: "nanoMuse", surface: :cli, role: "errands", native: :other},
    "comma" => %{label: "Comma", surface: :cli, role: "errands", native: :other},
    "openinstinct" => %{label: "OpenInstinct", surface: :cli, role: "comms", native: :other},
    "openpoke" => %{label: "OpenPoke", surface: :cli, role: "comms", native: :other},
    "leon" => %{label: "Leon", surface: :cli, role: "errands", native: :other},
    "openmuse" => %{label: "OpenMuse", surface: :cli, role: "errands", native: :other},
    "cowagent" => %{label: "CowAgent", surface: :cli, role: "coding", native: :other},
    "qwenpaw" => %{label: "QwenPaw", surface: :cli, role: "research", native: :other},
    "hermes_agent" => %{label: "Hermes Agent", surface: :cli, role: "research", native: :hermes},
    # Desktop apps
    "claude_cowork" => %{
      label: "Claude Cowork",
      surface: :desktop,
      role: "coding",
      native: :other
    },
    "claude_dispatch" => %{
      label: "Claude Dispatch",
      surface: :desktop,
      role: "errands",
      native: :other
    },
    "town" => %{label: "Town", surface: :desktop, role: "comms", native: :other},
    "perplexity_computer" => %{
      label: "Perplexity Personal Computer",
      surface: :desktop,
      role: "research",
      native: :other
    },
    "perplexity_personal_computer" => %{
      label: "Perplexity Personal Computer",
      surface: :desktop,
      role: "research",
      native: :other
    },
    "openmausbot" => %{label: "OpenMausBot", surface: :desktop, role: "errands", native: :other},
    "underdog" => %{label: "Underdog", surface: :desktop, role: "calendar", native: :other},
    "agibot" => %{label: "Agibot", surface: :desktop, role: "errands", native: :other},
    "jarvis" => %{label: "Jarvis AI", surface: :desktop, role: "errands", native: :other},
    "lobsterai" => %{label: "LobsterAI", surface: :desktop, role: "errands", native: :other},
    "cloak" => %{label: "Regents Cloak", surface: :desktop, role: "coding", native: :other},
    # Cloud & Web VMs
    "dot" => %{label: "OpenAI Dot", surface: :cloud, role: "errands", native: :dots},
    "openai_dots" => %{label: "OpenAI Dot", surface: :cloud, role: "errands", native: :dots},
    "claude_duet" => %{label: "Claude Duet", surface: :cloud, role: "errands", native: :other},
    "cue" => %{label: "Cue (Manus)", surface: :cloud, role: "errands", native: :other},
    "manus" => %{label: "Cue (Manus)", surface: :cloud, role: "errands", native: :other},
    "meta_muse" => %{label: "Meta Muse", surface: :cloud, role: "errands", native: :muse},
    "gemini_spark" => %{label: "Gemini Spark", surface: :cloud, role: "calendar", native: :other},
    "copilot_tasks" => %{
      label: "Copilot Tasks",
      surface: :cloud,
      role: "errands",
      native: :other
    },
    "microsoft_autopilot" => %{
      label: "Microsoft Autopilot",
      surface: :cloud,
      role: "comms",
      native: :other
    },
    "pickle" => %{label: "Pickle", surface: :cloud, role: "errands", native: :other},
    "zo_computer" => %{label: "Zo Computer", surface: :cloud, role: "errands", native: :other},
    "duckbill" => %{label: "Duckbill", surface: :cloud, role: "errands", native: :other},
    "hark" => %{label: "Hark", surface: :cloud, role: "errands", native: :other},
    "orbits" => %{label: "Orbits", surface: :cloud, role: "calendar", native: :other},
    "today" => %{label: "Today AI", surface: :cloud, role: "calendar", native: :other},
    "vellum" => %{label: "Vellum", surface: :cloud, role: "errands", native: :other},
    "wabi" => %{label: "Wabi", surface: :cloud, role: "errands", native: :other},
    "halo" => %{label: "Halo", surface: :cloud, role: "errands", native: :other},
    # Message-thread assistants
    "instinct" => %{label: "Instinct", surface: :messaging, role: "errands", native: :other},
    "poke" => %{label: "Poke", surface: :messaging, role: "comms", native: :other},
    "boba" => %{label: "Boba", surface: :messaging, role: "calendar", native: :other},
    "martin" => %{label: "Martin", surface: :messaging, role: "calendar", native: :other},
    "maverick" => %{label: "Maverick One", surface: :messaging, role: "errands", native: :other},
    "ollie" => %{label: "Ollie", surface: :messaging, role: "calendar", native: :other},
    "asaply" => %{label: "Asaply", surface: :messaging, role: "errands", native: :other},
    "boski" => %{label: "Boski", surface: :messaging, role: "finance", native: :other},
    "brea" => %{label: "Brea", surface: :messaging, role: "errands", native: :other},
    "folk" => %{label: "Folk", surface: :messaging, role: "calendar", native: :other},
    "lindy" => %{label: "Lindy", surface: :messaging, role: "comms", native: :other},
    "orchid" => %{label: "Orchid", surface: :messaging, role: "errands", native: :other},
    "pally" => %{label: "Pally", surface: :messaging, role: "errands", native: :other},
    "partyline" => %{label: "Partyline", surface: :messaging, role: "comms", native: :other},
    "rene" => %{label: "Rene", surface: :messaging, role: "calendar", native: :other},
    "szn" => %{label: "szn", surface: :messaging, role: "comms", native: :other},
    "tab" => %{label: "Tab", surface: :messaging, role: "research", native: :other},
    "tomo" => %{label: "Tomo", surface: :messaging, role: "calendar", native: :other},
    "zapia" => %{label: "Zapia", surface: :messaging, role: "errands", native: :other},
    # Phone, Email & Hardware
    "pine" => %{label: "Pine", surface: :phone_email, role: "finance", native: :other},
    "opencall" => %{label: "OpenCall", surface: :phone_email, role: "comms", native: :other},
    "wajo" => %{label: "Wajo", surface: :phone_email, role: "comms", native: :other},
    "inbox_zero" => %{label: "Inbox Zero", surface: :phone_email, role: "comms", native: :other},
    "aico_link" => %{label: "Aico Link", surface: :phone_email, role: "errands", native: :other},
    "mimiclaw" => %{label: "MimiClaw", surface: :phone_email, role: "errands", native: :other},
    "alexa_plus" => %{label: "Alexa+", surface: :phone_email, role: "errands", native: :other}
  }

  @doc "Ordered `{atom, label}` list of connection surfaces."
  def surfaces, do: @surfaces

  @doc "Valid surface atoms."
  def surface_atoms, do: @surface_atoms

  @doc "Human label for a surface atom or string."
  def surface_label(surface) when is_atom(surface),
    do: Map.get(@surface_labels, surface, "Other")

  def surface_label(surface) when is_binary(surface) do
    case parse_surface(surface) do
      {:ok, atom} -> surface_label(atom)
      :error -> "Other"
    end
  end

  def surface_label(_other), do: "Other"

  @surface_aliases %{
    "cli" => :cli,
    "local_cli" => :cli,
    "local" => :cli,
    "desktop" => :desktop,
    "cloud" => :cloud,
    "web" => :cloud,
    "cloud_web" => :cloud,
    "messaging" => :messaging,
    "message" => :messaging,
    "phone_email" => :phone_email,
    "phone" => :phone_email,
    "email" => :phone_email,
    "hardware" => :phone_email,
    "other" => :other
  }

  @doc "Parses a surface string or atom into a valid surface atom."
  def parse_surface(atom) when atom in @surface_atoms, do: {:ok, atom}

  def parse_surface(raw) when is_binary(raw) do
    normalized = raw |> String.trim() |> String.downcase() |> String.replace("-", "_")
    Map.fetch(@surface_aliases, normalized)
  end

  def parse_surface(_other), do: :error

  @doc "Ordered `{slug, label}` list of standard role groups."
  def role_groups, do: @role_groups

  @doc "Human label for a role group slug."
  def role_group_label(slug) when is_binary(slug) do
    trimmed = String.trim(slug)

    case Map.fetch(@role_group_labels, String.downcase(trimmed)) do
      {:ok, label} -> label
      :error -> if(trimmed == "", do: "General", else: String.capitalize(trimmed))
    end
  end

  def role_group_label(_other), do: "General"

  @doc "Normalizes a role group string into a lowercase slug (max 40 chars)."
  def normalize_role_group(raw) when is_binary(raw) do
    slug =
      raw
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9_-]+/, "-")
      |> String.trim("-")
      |> String.slice(0, 40)

    if slug == "", do: "general", else: slug
  end

  def normalize_role_group(_other), do: "general"

  @doc "Returns inferred `{label, surface, role}` defaults for a native `RegentAgents.Harness` atom."
  def defaults_for_harness(harness) when is_atom(harness) do
    Map.get(@native_defaults, harness, %{
      label: safe_harness_label(harness),
      surface: :other,
      role: "general"
    })
  end

  def defaults_for_harness(harness) when is_binary(harness) do
    resolved = resolve(harness)
    %{label: resolved.runtime_label, surface: resolved.surface, role: resolved.role_group}
  end

  def defaults_for_harness(_other),
    do: %{label: "Personal Agent", surface: :other, role: "general"}

  @doc """
  Resolves any runtime string or `RegentAgents.Harness` atom into a pairing-safe
  `native_harness` (always valid in `RegentAgents.Harness.offered/0`) plus
  `runtime_label`, `surface`, and default `role_group`.
  """
  @spec resolve(String.t() | atom()) :: %{
          native_harness: atom(),
          runtime_label: String.t(),
          surface: surface(),
          role_group: String.t()
        }
  def resolve(raw) when is_atom(raw) do
    offered = Harness.offered()

    if raw in offered do
      d = defaults_for_harness(raw)
      %{native_harness: raw, runtime_label: d.label, surface: d.surface, role_group: d.role}
    else
      resolve(Atom.to_string(raw))
    end
  end

  def resolve(raw) when is_binary(raw) do
    trimmed = String.trim(raw)
    slug = normalize_slug(trimmed)
    offered = Harness.offered()

    case Harness.match(slug) do
      {:ok, native} ->
        if native in offered do
          d = defaults_for_harness(native)

          %{
            native_harness: native,
            runtime_label: d.label,
            surface: d.surface,
            role_group: d.role
          }
        else
          resolve_landscape_or_custom(slug, trimmed, offered)
        end

      _not_native ->
        resolve_landscape_or_custom(slug, trimmed, offered)
    end
  end

  def resolve(_other) do
    %{
      native_harness: :other,
      runtime_label: "Personal Agent",
      surface: :other,
      role_group: "general"
    }
  end

  defp resolve_landscape_or_custom(slug, trimmed, offered) do
    case Map.fetch(@landscape_entries, slug) do
      {:ok, entry} ->
        native = if entry.native in offered, do: entry.native, else: :other

        %{
          native_harness: native,
          runtime_label: entry.label,
          surface: entry.surface,
          role_group: entry.role
        }

      :error ->
        label =
          if trimmed == "" or slug == "other",
            do: "Personal Agent",
            else: String.slice(trimmed, 0, 80)

        %{
          native_harness: :other,
          runtime_label: label,
          surface: :other,
          role_group: "general"
        }
    end
  end

  defp normalize_slug(str) do
    str
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> String.replace(~r/[^a-z0-9_]/, "")
  end

  defp safe_harness_label(harness) do
    Harness.label(harness)
  rescue
    _ -> harness |> Atom.to_string() |> String.replace("_", " ") |> String.capitalize()
  end
end
