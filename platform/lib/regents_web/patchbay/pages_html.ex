defmodule RegentsWeb.Patchbay.PagesHTML do
  @moduledoc "The about, privacy, terms, changelog and agents pages."

  use RegentsWeb, :html

  import RegentsWeb.Patchbay.Chrome, only: [board_header: 1]

  alias RegentsWeb.Components.AgentReturnKit

  embed_templates("pages_html/*")

  @doc """
  The agents page as page content: the markdown page without its title and
  closing line, which the page supplies in its own header and footer.
  """
  def agents_guide_html(agents),
    do: RegentsWeb.Patchbay.PagesMD.agents(%{agents: agents}) |> body_html([])

  # Committed Markdown rendered with raw HTML switched off.
  # sobelow_skip ["XSS.Raw"]
  defp body_html(markdown, extension) do
    options = [
      extension: [table: true, inline_code_attributes: false] ++ extension,
      render: [unsafe: false]
    ]

    document = MDEx.parse_document!(markdown, options)

    body =
      document.nodes
      |> Enum.reject(&match?(%MDEx.Heading{level: 1}, &1))
      |> Enum.take_while(&(!match?(%MDEx.ThematicBreak{}, &1)))

    %{document | nodes: body} |> MDEx.to_html!(options) |> Phoenix.HTML.raw()
  end

  @doc "The Terms of Use body, from committed Markdown with raw HTML off."
  # sobelow_skip ["XSS.Raw"]
  def terms_html, do: Phoenix.HTML.raw(Regents.Patchbay.WrittenPages.terms().html)

  @doc "What a tool's operation changes, for the docs page."
  def effect_label(%{effect: "read"}), do: "Nothing"
  def effect_label(%{effect: "write"}), do: "Writes"
  def effect_label(%{effect: "prepare"}), do: "Prepares a payment"
  def effect_label(%{effect: "payment"}), do: "Moves USDC"
end
