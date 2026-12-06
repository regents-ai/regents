defmodule RegentsWeb.Autolaunch.Components.LearnNavigation do
  @moduledoc false
  use RegentsWeb, :html

  @pages [
    {"How it works", "/autolaunch/how-it-works"},
    {"REGENT", "/autolaunch/regent"},
    {"Fees", "/autolaunch/convert"},
    {"Docs", "/autolaunch/docs"},
    {"About", "/autolaunch/about"},
    {"Blog", "/autolaunch/blog"},
    {"Changelog", "/autolaunch/changelog"},
    {"Privacy", "/autolaunch/privacy"},
    {"Terms", "/autolaunch/terms"}
  ]

  def paths, do: Enum.map(@pages, &elem(&1, 1))

  attr :current_path, :string, required: true

  def navigation(assigns) do
    assigns = assign(assigns, :pages, @pages)

    ~H"""
    <header :if={learn?(@current_path)} class="learn-navigation">
      <p class="learn-navigation__title">Learn</p>
      <nav aria-label="Learn pages">
        <.link
          :for={{label, path} <- @pages}
          href={path}
          aria-current={if current?(@current_path, path), do: "page"}
        >
          {label}
        </.link>
      </nav>
    </header>
    """
  end

  defp learn?(path), do: Enum.any?(@pages, fn {_, page} -> current?(path, page) end)
  defp current?(path, page), do: path == page or String.starts_with?(path, page <> "/")
end
