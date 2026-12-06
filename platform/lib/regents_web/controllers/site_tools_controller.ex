defmodule RegentsWeb.SiteToolsController do
  @moduledoc """
  Every browser tool each Regent site offers agents, one site at a time or all
  of them at once, and how an agent connects to siwa-server, for anyone to
  read. The site's own browser tools and its list of tools read them here.
  """

  use RegentsWeb, :controller

  alias Regents.SiteTools
  alias RegentsWeb.BrowserTools

  @errors %{
    "site_not_found" =>
      {404, "There is no site with that name.",
       "Use regents, patchbay, autolaunch, techtree, keyfleet or siwa."},
    "site_unreachable" =>
      {503, "That site's tools could not be read right now.", "Try again in a minute."}
  }

  @doc "Canonical payload for every site's browser tools and SIWA connection help."
  @spec all_sites_payload() :: map()
  def all_sites_payload do
    {read, unreachable} =
      Enum.split_with(BrowserTools.every_site(), &match?({_site, {:ok, _}}, &1))

    %{
      sites: for({site, {:ok, tools}} <- read, do: %{site: SiteTools.name(site), tools: tools}),
      unreachable: for({site, _failure} <- unreachable, do: SiteTools.name(site)),
      connection: SiteTools.connection_help()
    }
  end

  @doc "Canonical SIWA connection help payload."
  @spec siwa_payload() :: map()
  def siwa_payload, do: %{site: "siwa-server", connection: SiteTools.connection_help()}

  @doc "Reads one site's browser tools or returns `{:error, code, {status, message, hint}}`."
  @spec read_site(String.t()) ::
          {:ok, map()} | {:error, String.t(), {pos_integer(), String.t(), String.t()}}
  def read_site("siwa"), do: {:ok, siwa_payload()}

  def read_site(site) do
    case BrowserTools.tools(site) do
      {:ok, tools} ->
        {:ok, %{site: SiteTools.name(site), tools: tools}}

      {:error, :unknown_site} ->
        {:error, "site_not_found", Map.fetch!(@errors, "site_not_found")}

      {:error, :unreachable} ->
        {:error, "site_unreachable", Map.fetch!(@errors, "site_unreachable")}
    end
  end

  # Every site in one answer: the sites read, the ones that could not be read
  # right now, and how an agent connects to siwa-server.
  def index(conn, _params), do: json(conn, all_sites_payload())

  def show(conn, %{"site" => site}) do
    case read_site(site) do
      {:ok, payload} ->
        json(conn, payload)

      {:error, code, {status, message, hint}} ->
        conn |> put_status(status) |> json(%{error: %{code: code, message: message, hint: hint}})
    end
  end
end
