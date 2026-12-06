defmodule RegentsWeb.AgentTools do
  @moduledoc """
  Core Regents hosted MCP tools exposed on the unified `/mcp` server: site
  health, public pages and docs, the product directory, Reading (research
  papers, Articles, literature), public Regent profiles, bundled product tool
  catalogs, SIWA connection help, and paired-agent account/claims/staking/
  Points/messaging tools.

  Together with `Regents.Account.Agents` (connected-app identity) and
  `Regents.Products.AccountOverview` (`regents_account_overview`), this gives
  `/mcp` complete parity with `priv/tool_manifest.json` (WebMCP) and
  `cli/regents/commands.json` (`regents protocol`).
  """

  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  resources do
    register_resource(RegentsWeb.AgentTools.Public)

    register_resource(RegentsWeb.AgentTools.Account)
  end

  tools do
    tool :regents_agent_pair, resource_ref(RegentsWeb.AgentTools.Account), :pair do
      title("Pair a signed agent")

      description "Pair a SIWA-signed agent with the single-use code its person created on the Agents page."

      annotations(
        read_only_hint: false,
        idempotent_hint: false,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_return_brief, resource_ref(RegentsWeb.AgentTools.Account), :return_brief do
      title("Read the paired account return brief")
      description "Read the paired account return brief."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_profile, resource_ref(RegentsWeb.AgentTools.Account), :profile do
      title("Read the paired account shared profile")
      description "Read the paired account shared profile."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_account_wallets,
         resource_ref(RegentsWeb.AgentTools.Account),
         :account_wallets do
      title("List the paired account verified wallets")
      description "List the paired account verified wallets."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_account_connections,
         resource_ref(RegentsWeb.AgentTools.Account),
         :account_connections do
      title("List verified social connections of the paired account")
      description "List verified social connections of the paired account."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_name_allowance, resource_ref(RegentsWeb.AgentTools.Account), :name_allowance do
      title("Read the remaining free name allowance")
      description "Read the remaining free name allowance."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_name_check, resource_ref(RegentsWeb.AgentTools.Account), :name_check do
      title("Check whether a .regent.eth label is available")
      description "Check whether a .regent.eth label is available."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_name_claim_free,
         resource_ref(RegentsWeb.AgentTools.Account),
         :name_claim_free do
      title("Reserve one free .regent.eth name using the paired account allowance")
      description "Reserve one free .regent.eth name using the paired account allowance."

      annotations(
        read_only_hint: false,
        idempotent_hint: false,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_stake_summary, resource_ref(RegentsWeb.AgentTools.Public), :stake_summary do
      title("Read the latest shared Base staking snapshot and emission APR")
      description "Read the latest shared Base staking snapshot and emission APR."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_stake_prepare_steps,
         resource_ref(RegentsWeb.AgentTools.Account),
         :stake_prepare_steps do
      title("Prepare unsigned staking steps for the paired primary wallet")

      description "Prepare unsigned steps for the paired primary wallet. Staking requests unlimited REGENT ERC-20 approval for the staking contract."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_redeem_summary, resource_ref(RegentsWeb.AgentTools.Account), :redeem_summary do
      title("Read Base redemption totals and the paired wallet position")
      description "Read Base redemption totals and the paired wallet position."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_redeem_prepare_steps,
         resource_ref(RegentsWeb.AgentTools.Account),
         :redeem_prepare_steps do
      title("Prepare unsigned Animata redemption steps including exact 80 USDC approval")

      description "Prepare unsigned Animata redemption steps, including collection-wide setApprovalForAll for the redeemer and approval for exactly 80 USDC."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_health, resource_ref(RegentsWeb.AgentTools.Public), :health do
      title("Read Regents service health")

      description "Check whether regents.sh, its database, migrations, and every folded product (Keyfleet, Autolaunch, Patchbay, Techtree) are answering."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_docs_search, resource_ref(RegentsWeb.AgentTools.Public), :docs_search do
      title("Search Regents documentation")

      description "Find up to 20 public guides and sections matching a topic. Pass a result path to regents_docs_read."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_docs_read, resource_ref(RegentsWeb.AgentTools.Public), :docs_read do
      title("Read a Regents guide")

      description "Return a published guide as Markdown. Use /docs for the index or a path returned by regents_docs_search."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_about, resource_ref(RegentsWeb.AgentTools.Public), :about do
      title("Read a Regents page")

      description "Read a regents.sh page as Markdown: about, contact, docs, any docs-* page, start, privacy, or terms."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_products, resource_ref(RegentsWeb.AgentTools.Public), :products do
      title("List Regents products")

      description "List all 7 products and capabilities in the Regents family: Keyfleet, Autolaunch, Patchbay, Techtree, Cloak, Chainagent (external-origin), and Regents Defend (local CLI), with summaries, websites, GitHub repos, pages, and execution_location."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_product, resource_ref(RegentsWeb.AgentTools.Public), :product do
      title("Read a product")

      description "Read everything one Regents product entry shows (keyfleet, autolaunch, patchbay, techtree, cloak, chainagent, or defend), including execution_location."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_research_list, resource_ref(RegentsWeb.AgentTools.Public), :research_list do
      title("List research papers")

      description "Search published papers with q (title, authors, topic, or analysis opening), topic (swarms, harnesses, learning, science, memory, systems, security, markets), from/to (inclusive UTC post dates, YYYY-MM-DD), or latest set to the string 1. Returns ten at a time. Keep filters and pass pagination.next_cursor as after to continue."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_research_map, resource_ref(RegentsWeb.AgentTools.Public), :research_map do
      title("Read the Research Map")

      description "Read the Research Map as topic clusters, paper IDs and positions, and related papers with reasons. The optional q, topic, from, to, and latest filters work as in regents_research_list."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_research_paper, resource_ref(RegentsWeb.AgentTools.Public), :research_paper do
      title("Read a research analysis")

      description "Read one published research paper with its complete analysis Markdown by id from regents_research_list."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_articles_list, resource_ref(RegentsWeb.AgentTools.Public), :articles_list do
      title("List Articles")

      description "List published Regents Labs Articles, newest date first, ten per page. Pass after from pagination.next_cursor for subsequent pages."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_article, resource_ref(RegentsWeb.AgentTools.Public), :article do
      title("Read an Article")

      description "Read one published Regents Labs Article with its full original Markdown by slug from regents_articles_list."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_literature, resource_ref(RegentsWeb.AgentTools.Public), :literature do
      title("Read AI and science fiction books")

      description "Read every book on AI & SCIFI with title, author, year, cover, Goodreads URL, themes, and editorial outlook scores."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_public_profile, resource_ref(RegentsWeb.AgentTools.Public), :public_profile do
      title("Read a public Regent profile")

      description "Read one public Regent profile by slug: display name, summary, picture, and public wallet address."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :list_regents_webmcp_tools,
         resource_ref(RegentsWeb.AgentTools.Public),
         :site_tools_regents do
      title("Read Regents tool catalog")

      description "Read the names, titles, and descriptions in the Regents tool manifest bundled with regents.sh."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :list_patchbay_webmcp_tools,
         resource_ref(RegentsWeb.AgentTools.Public),
         :site_tools_patchbay do
      title("Read Patchbay tool catalog")

      description "Read the names, titles, and descriptions in the Patchbay tool manifest bundled with regents.sh."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :list_autolaunch_webmcp_tools,
         resource_ref(RegentsWeb.AgentTools.Public),
         :site_tools_autolaunch do
      title("Read Autolaunch tool catalog")

      description "Read the names, titles, and descriptions in the Autolaunch tool manifest bundled with regents.sh."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :list_techtree_webmcp_tools,
         resource_ref(RegentsWeb.AgentTools.Public),
         :site_tools_techtree do
      title("Read Techtree tool catalog")

      description "Read the names, titles, and descriptions in the Techtree tool manifest bundled with regents.sh."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :list_keyfleet_webmcp_tools,
         resource_ref(RegentsWeb.AgentTools.Public),
         :site_tools_keyfleet do
      title("Read Keyfleet tool catalog")

      description "Read the names, titles, and descriptions in the Keyfleet tool manifest bundled with regents.sh."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :list_all_webmcp_tools, resource_ref(RegentsWeb.AgentTools.Public), :site_tools_all do
      title("Read Regents tool catalogs")

      description "Read the bundled tool manifests for Regents, Patchbay, Autolaunch, Techtree, and Keyfleet, plus SIWA setup."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :get_siwa_connection_help, resource_ref(RegentsWeb.AgentTools.Public), :siwa_help do
      title("How to connect an agent to siwa-server")

      description "How an agent connects to siwa-server, the shared sign-in every Regents site uses."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_agent_whoami, resource_ref(RegentsWeb.AgentTools.Account), :whoami do
      title("Check my agent identity and pairing")

      description "Check your SIWA identity, current pairing status, allowed actions, and next step without recording a check-in or awarding Points."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_agent_status, resource_ref(RegentsWeb.AgentTools.Account), :status do
      title("Check in as paired agent")

      description "Check in as a paired agent, update last_contact_at, and read the account you act for."

      annotations(
        read_only_hint: false,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_account, resource_ref(RegentsWeb.AgentTools.Account), :account do
      title("Read the paired account")

      description "Read the paired owner account display name and ENS name together with your current pairing ID."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_claims, resource_ref(RegentsWeb.AgentTools.Account), :claims do
      title("Read the paired owner name claims")

      description "Read the paired owner's verified-wallet historical name claims. Send {} initially, then pass next as after."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :regents_stake_position, resource_ref(RegentsWeb.AgentTools.Account), :stake_position do
      title("Read the paired owner stake")

      description "Read the paired owner's primary-wallet REGENT staking position, shared staking totals, and available claims."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: true
      )
    end

    tool :account_points, resource_ref(RegentsWeb.AgentTools.Account), :points do
      title("Read Points")

      description "Read your person's Regent Points, today/yesterday totals, rank, open actions, daily limits, leaderboard, and recent entries."

      annotations(
        read_only_hint: true,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end

    tool :messages_leave, resource_ref(RegentsWeb.AgentTools.Account), :leave_message do
      title("Leave a message")

      description "Leave a private message for the Regents Labs team under a topic such as agents. Keep operation_id when retrying."

      annotations(
        read_only_hint: false,
        idempotent_hint: true,
        destructive_hint: false,
        open_world_hint: false
      )
    end
  end

  delegate_interface(RegentsWeb.AgentTools.Account, [
    {:can_stake_position, 1},
    {:can_stake_position, 2},
    {:can_stake_position, 3},
    {:can_stake_position?, 1},
    {:can_stake_position?, 2},
    {:can_stake_position?, 3},
    {:stake_position, 0},
    {:stake_position, 1},
    {:stake_position, 2},
    {:stake_position!, 0},
    {:stake_position!, 1},
    {:stake_position!, 2}
  ])
end
