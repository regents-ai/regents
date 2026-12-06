defmodule RegentsWeb.Autolaunch.ContractAbiController do
  @moduledoc false
  use RegentsWeb, :controller

  alias RegentsWeb.PublicResponse

  @abi_dir Application.app_dir(:regents, "priv/autolaunch/abi")
  @abi_files @abi_dir |> Path.join("*.json") |> Path.wildcard() |> Enum.sort()
  for file <- @abi_files, do: @external_resource(file)

  @abis Map.new(@abi_files, fn file ->
          filename = Path.basename(file)
          body = File.read!(file)
          sha256 = Base.encode16(:crypto.hash(:sha256, body), case: :lower)

          {filename,
           %{filename: filename, name: Path.basename(file, ".json"), body: body, sha256: sha256}}
        end)
  @filenames @abis |> Map.keys() |> Enum.sort()

  @manifest_path Application.app_dir(:regents, "priv/autolaunch/contracts/chain-contracts.yaml")
  @external_resource @manifest_path
  @contracts @manifest_path
             |> YamlElixir.read_from_file!()
             |> Map.fetch!("contracts")
             |> Enum.flat_map(fn entry ->
               status =
                 entry["deployment_status"] ||
                   get_in(entry, ["autolaunch_consumer_freeze", "deployment_status"])

               for ev <- entry["reviewed_action_evidence"] || [],
                   path = ev["abi_path"],
                   is_binary(path) do
                 {Path.basename(path),
                  %{
                    contract_id: ev["contract_id"],
                    contract_name: ev["contract_name"],
                    chain: entry["chain_target"],
                    target: ev["target"],
                    address: ev["address"],
                    deployment_status: status
                  }
                  |> Map.reject(fn {_, v} -> is_nil(v) end)}
               end
             end)
             |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

  def filenames, do: @filenames

  def index(conn, _) do
    origin = RegentsWeb.Endpoint.url()

    entries =
      Enum.map(@filenames, fn f ->
        e = Map.fetch!(@abis, f)

        %{
          name: e.name,
          filename: e.filename,
          url: "#{origin}/autolaunch/contracts/abi/#{e.filename}",
          sha256: e.sha256,
          contracts: Map.get(@contracts, f, [])
        }
      end)

    body =
      Jason.encode!(%{
        product: "autolaunch",
        count: length(entries),
        source: "https://github.com/regents-ai/autolaunch",
        abis: entries
      })

    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> PublicResponse.send_cached("application/json", body, nil)
  end

  def show(conn, %{"name" => raw}) do
    filename = if String.ends_with?(raw, ".json"), do: raw, else: raw <> ".json"

    case Map.get(@abis, filename) do
      %{body: body} ->
        conn
        |> put_resp_header("access-control-allow-origin", "*")
        |> PublicResponse.send_cached("application/json", body, nil)

      nil ->
        conn
        |> put_status(:not_found)
        |> json(%{
          error: %{
            code: "abi_not_found",
            message: "No Autolaunch contract ABI exists with that name.",
            hint: "Read GET /autolaunch/contracts/abi for the list of published ABI files."
          }
        })
    end
  end
end
