defmodule RegentsWeb.Autolaunch.PublicPagesController do
  @moduledoc false
  use RegentsWeb, :controller
  alias RegentChain.Address
  alias Regents.Autolaunch.{ReadFailure, StoredImage}
  alias RegentsWeb.Autolaunch.{Paths, PublicDocuments, ShareCard}
  alias RegentsWeb.Live.Session
  alias RegentsWeb.{NotFoundError, PublicResponse}

  @image_types ["image/png", "image/jpeg", "image/webp"]
  @image_headers %{
    "content-security-policy" => "default-src 'none'; frame-ancestors 'none'",
    "x-frame-options" => "DENY",
    "referrer-policy" => "no-referrer"
  }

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
  @abi_filenames @abis |> Map.keys() |> Enum.sort()
  @manifest_path Application.app_dir(:regents, "priv/autolaunch/contracts/chain-contracts.yaml")
  @external_resource @manifest_path
  @abi_contracts @manifest_path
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

  def show(conn, _params) do
    path = conn.request_path

    case PublicDocuments.document(path) do
      %{markdown: markdown} ->
        render_page(conn, :show, path, document: PublicDocuments.html(markdown))

      nil ->
        raise NotFoundError
    end
  end

  def unavailable(conn, _params), do: render_page(conn, :unavailable, "/autolaunch/unavailable")

  def image_launch(conn, _params), do: picture(conn, "images", conn.path_params)
  def image_stock(conn, _params), do: picture(conn, "stock-images", conn.path_params)

  def old_upcoming(conn, _),
    do: move(conn, :to, with_query("/autolaunch/stocks", conn.query_string))

  def old_docs(conn, _), do: move(conn, :to, with_query("/docs/autolaunch", conn.query_string))

  def old_base_auction(conn, %{"auction_id" => id}), do: old(conn, :base, :auction, id)
  def old_robinhood_auction(conn, %{"auction" => a}), do: old(conn, :rh, :auction, a)
  def old_base_auction_image(conn, %{"auction_id" => id}), do: old(conn, :base, :image, id)
  def old_robinhood_auction_image(conn, %{"auction" => a}), do: old(conn, :rh, :image, a)
  def old_base_token(conn, %{"token_id" => id}), do: old(conn, :base, :token, id)
  def old_robinhood_token(conn, %{"token" => a}), do: old(conn, :rh, :token, a)

  def abi_index(conn, _) do
    origin = RegentsWeb.Endpoint.url()

    entries =
      Enum.map(@abi_filenames, fn f ->
        e = Map.fetch!(@abis, f)

        %{
          name: e.name,
          filename: e.filename,
          url: "#{origin}/autolaunch/contracts/abi/#{e.filename}",
          sha256: e.sha256,
          contracts: Map.get(@abi_contracts, f, [])
        }
      end)

    send_abi_json(
      conn,
      Jason.encode!(%{
        product: "autolaunch",
        count: length(entries),
        source: "https://github.com/regents-ai/regents/tree/main/platform/autolaunch/priv/abi",
        abis: entries
      })
    )
  end

  def abi_show(conn, %{"name" => raw}) do
    filename = if String.ends_with?(raw, ".json"), do: raw, else: raw <> ".json"

    case Map.get(@abis, filename) do
      %{body: body} ->
        send_abi_json(conn, body)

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

  defp render_page(conn, template, path, extra \\ []) do
    render(
      conn,
      template,
      extra ++
        [
          current_path: conn.request_path,
          account_control: Session.account_control_for(conn.assigns[:current_human_account])
        ] ++ PublicDocuments.page(path)
    )
  end

  defp picture(conn, lane, %{"id" => id, "digest" => digest, "size" => size}) do
    with {:ok, width} <- StoredImage.width(size),
         {:ok, key} <- StoredImage.key(lane, id, digest),
         {:ok, webp} <- StoredImage.sized_bytes(key, width) do
      send_picture(conn, "image/webp", webp, ~s("sha256-#{digest}-#{width}"))
    else
      _ -> send_resp(conn, :not_found, "Not found")
    end
  end

  defp picture(conn, lane, %{"id" => id, "digest" => digest}) do
    with {:ok, key} <- StoredImage.key(lane, id, digest),
         {:ok, %{content_type: type, bytes: bytes}} when type in @image_types <-
           StoredImage.original(key) do
      send_picture(conn, type, bytes, ~s("sha256-#{digest}"))
    else
      _ -> send_resp(conn, :not_found, "Not found")
    end
  end

  # The type is one of the three above and nosniff keeps the browser to it;
  # the policy lets the bytes run nothing.
  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  defp send_picture(conn, type, bytes, etag) do
    conn
    |> put_resp_content_type(type, nil)
    |> put_resp_header("cache-control", "public, max-age=31536000, immutable")
    |> put_resp_header("etag", etag)
    |> merge_resp_headers(@image_headers)
    |> send_resp(200, bytes)
  end

  defp old(conn, chain, kind, raw) do
    cast = if chain == :base, do: Ecto.UUID.cast(raw), else: Address.normalize(raw)
    move_record(conn, cast, old_reader(chain, kind), old_target(kind, conn.query_string))
  end

  defp old_reader(:base, :token), do: &Regents.Autolaunch.get_public_token(&1, actor: nil)
  defp old_reader(:rh, :token), do: &Regents.Autolaunch.get_robinhood_token(&1, actor: nil)

  defp old_reader(:base, _),
    do: &Regents.Autolaunch.get_public_auction(&1, actor: nil, load: [:fdv])

  defp old_reader(:rh, _),
    do: &Regents.Autolaunch.get_robinhood_auction(&1, actor: nil, load: [:fdv])

  defp old_target(:auction, q), do: &with_query(Paths.auction(&1), q)
  defp old_target(:token, q), do: &with_query(Paths.token(&1.auction), q)
  defp old_target(:image, _), do: &ShareCard.auction_image_url(&1, DateTime.utc_now())

  defp move_record(conn, {:ok, key}, read, target_fn) do
    case read.(key) do
      {:ok, %{} = rec} -> move(conn, :external, target_fn.(rec))
      {:ok, nil} -> raise NotFoundError
      {:error, %Ash.Error.Invalid{}} -> raise NotFoundError
      {:error, error} -> ReadFailure.raise!("old link read", error)
    end
  end

  defp move_record(_, :error, _, _), do: raise(NotFoundError)

  defp move(conn, mode, target),
    do: conn |> put_status(:moved_permanently) |> redirect([{mode, target}])

  defp with_query(path, ""), do: path
  defp with_query(path, q), do: path <> "?" <> q

  defp send_abi_json(conn, body),
    do:
      conn
      |> put_resp_header("access-control-allow-origin", "*")
      |> PublicResponse.send_cached("application/json", body, nil)
end
