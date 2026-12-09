defmodule RegentsWeb.Components.SiteFooter do
  @moduledoc "The product footer with its own guides, legal pages and the shared agent inspector."
  use Phoenix.Component

  alias RegentsWeb.Components.{AgentTools, RegentLinks}

  attr :product, :string,
    default: "regents",
    values: ~w(regents keyfleet patchbay autolaunch techtree)

  attr :rest, :global
  slot :directory
  slot :inner_block

  def footer(assigns) do
    prefix = if assigns.product == "regents", do: "", else: "/" <> assigns.product
    assigns = assign(assigns, prefix: prefix)

    ~H"""
    <footer class="regent-footer" {@rest}>
      {render_slot(@directory)}
      <div class="regent-footer__social">
        <RegentLinks.social_links />
        <AgentTools.button
          id="shell-agent-tools-button"
          dialog="shell-agent-tools"
          product={@product}
        />
      </div>
      <nav class="regent-footer__links" aria-label="Product and developer links">
        <a href={RegentsWeb.Stake.TokenLinks.buy()} target="_blank" rel="noopener noreferrer">
          Buy $REGENT
        </a>
        {render_slot(@inner_block)}
        <a href={@prefix <> "/about"}>About</a>
        <a href={if @prefix == "", do: "/docs", else: "/docs" <> @prefix}>Developer docs</a>
        <span class="rg-tip">
          <button type="button" class="regent-footer__guide" popovertarget="footer-agent-guide">
            Agent guide
          </button>
          <span id="footer-agent-guide" class="rg-tip-body regent-footer__guide-body" popover>
            <a href={@prefix <> "/skill.md"}>skill.md</a>
            <a href={@prefix <> "/agents.md"}>agents.md</a>
            <a href={@prefix <> "/llms.txt"}>llms.txt</a>
          </span>
        </span>
        <span class="regent-footer__legal">
          <a href={@prefix <> "/privacy"}>Privacy policy</a>
          <a href={@prefix <> "/terms"}>Terms of use</a>
          <button type="button" class="regent-footer__cookie-btn" data-cookie-consent-open>
            Cookies
          </button>
        </span>
      </nav>
      <p class="regent-footer__copyright">© 2026 Regents Labs</p>
    </footer>
    <AgentTools.dialog id="shell-agent-tools" product={@product} />
    """
  end
end
