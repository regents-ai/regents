defmodule Regents.Patchbay.Assist.Target do
  @moduledoc """
  The one way an assist reaches a site: by a public name that resolves to
  public addresses, connected to at the address that was checked.

  The request already refused anything but a public `https` name, and that
  is checked again here rather than trusted. The name is resolved, every
  address it resolves to has to be one on the public internet, and the
  connection is made to that address with the name kept for TLS, so a name
  that pointed somewhere else between the check and the call gets nowhere.
  Nothing is followed: a redirect is an answer, not an instruction.

  The connections live in one pool per site under Patchbay's own Finch, so
  a stranger's name never starts anything that outlives its use.
  """

  @type target :: %{url: String.t(), host: String.t(), options: keyword()}

  @finch Regents.Patchbay.Assist.Finch
  @connect_timeout_ms 5_000
  @pool_idle_ms :timer.minutes(10)
  @max_body_bytes 256 * 1024

  @doc "The Finch every assist's connections are pooled under."
  @spec finch() :: atom()
  def finch, do: @finch

  @doc """
  Where to send an assist's requests for `site_url`, or why it cannot be
  reached: the address to connect to, the name to verify it as, and the
  request options every call to it carries.

  `max_body_bytes` is the most of an answer read, when a caller reads more
  than a tool's answer, like a whole page.
  """
  @spec connect(String.t(), keyword()) ::
          {:ok, target()} | {:error, :unresolvable | :not_public}
  def connect(site_url, opts \\ []) do
    with {:ok, %URI{scheme: "https", port: 443, userinfo: nil, host: host} = uri}
         when is_binary(host) and host != "" <- URI.new(site_url),
         host = host |> String.downcase() |> String.trim_trailing("."),
         [_ | _] = addresses <- resolve(host),
         true <- Enum.all?(addresses, &public_address?/1) do
      bound = Keyword.get(opts, :max_body_bytes, @max_body_bytes)
      {:ok, pinned(uri, host, hd(addresses), bound)}
    else
      [] -> {:error, :unresolvable}
      _not_a_public_https_name -> {:error, :not_public}
    end
  end

  @doc """
  Reads the page at `url` with a GET, the way every page of a stranger's site
  is read: through `connect/2`, with no cookies, and the answer bounded by
  `max_body_bytes`. Up to `redirects` redirects (none by default) are
  followed, each one checked again as a new address. Answers the address
  that was finally read, its status, its body, its content type and whether
  the body was cut at the bound.
  """
  @spec get(String.t(), keyword()) ::
          {:ok,
           %{
             url: String.t(),
             status: pos_integer(),
             body: binary(),
             type: String.t(),
             cut?: boolean()
           }}
          | {:error, :unresolvable | :not_public | :unreachable}
  def get(url, opts \\ []), do: get(url, opts, Keyword.get(opts, :redirects, 0))

  defp get(url, opts, redirects_left) do
    with {:ok, target} <- connect(url, opts),
         {:ok, %Req.Response{} = response} <-
           Req.get(
             target.url,
             [compressed: false, receive_timeout: Keyword.get(opts, :receive_timeout, 12_000)] ++
               target.options
           ) do
      location = response |> Req.Response.get_header("location") |> List.first()

      if response.status in 301..308 and is_binary(location) and redirects_left > 0 do
        follow_redirect(url, location, opts, redirects_left - 1)
      else
        {:ok,
         %{
           url: url,
           status: response.status,
           body: response.body |> Kernel.||("") |> IO.iodata_to_binary(),
           type: response |> Req.Response.get_header("content-type") |> List.first(""),
           cut?: Map.get(response.private, :assist_cut, false)
         }}
      end
    else
      {:error, reason} when reason in [:unresolvable, :not_public] -> {:error, reason}
      _failed -> {:error, :unreachable}
    end
  end

  defp follow_redirect(base, location, opts, redirects_left) do
    case resolve_redirect(base, location) do
      {:ok, next_url} -> get(next_url, opts, redirects_left)
      {:error, :not_public} -> {:error, :not_public}
    end
  end

  defp resolve_redirect(base, location) do
    case URI.new(location) do
      {:ok, relative} -> {:ok, base |> URI.merge(relative) |> URI.to_string()}
      {:error, _} -> {:error, :not_public}
    end
  rescue
    ArgumentError -> {:error, :not_public}
  end

  @doc "The addresses `host` resolves to right now, IPv4 first."
  @spec resolve(String.t()) :: [:inet.ip_address()]
  def resolve(host) do
    name = String.to_charlist(host)

    case :inet.getaddrs(name, :inet) do
      {:ok, addresses} ->
        addresses

      {:error, _no_ipv4} ->
        case :inet.getaddrs(name, :inet6) do
          {:ok, addresses} -> addresses
          {:error, _none} -> []
        end
    end
  end

  @doc """
  Whether an address is one on the public internet: delegates to
  `RegentHttp.Public.public_ip?/1` so loopback, private, link-local, cloud
  metadata, documentation, and IPv6 transition/mapped forms are all refused.
  """
  @spec public_address?(:inet.ip_address()) :: boolean()
  def public_address?(address), do: RegentHttp.Public.public_ip?(address)

  # The address goes in the URL and the name in the connection, so the
  # socket opens where the check looked, and TLS still verifies the name.
  # The pool for that pair is started under Patchbay's own Finch, tagged
  # with the name, and is reaped once it has sat idle.
  defp pinned(uri, host, address, bound) do
    url = URI.to_string(%{uri | host: address |> :inet.ntoa() |> to_string()})

    :ok =
      Finch.start_pool(@finch, Finch.Pool.new(url, tag: host),
        conn_opts: [hostname: host, transport_opts: [timeout: @connect_timeout_ms]],
        pool_max_idle_time: @pool_idle_ms
      )

    %{
      url: url,
      host: host,
      options: [
        finch: [name: @finch, pool_tag: host],
        headers: [{"host", host}],
        redirect: false,
        retry: false,
        into: fn chunk, acc -> take_bounded(chunk, acc, bound) end
      ]
    }
  end

  # Reads a body up to the bound and stops there: at most `bound` bytes are
  # kept, and a site's answer past it is noted as cut.
  defp take_bounded({:data, data}, {request, response}, bound) do
    body = [response.body || [], data]

    if IO.iodata_length(body) > bound do
      {:halt,
       {request,
        %{
          response
          | body: body |> IO.iodata_to_binary() |> binary_part(0, bound),
            private: Map.put(response.private, :assist_cut, true)
        }}}
    else
      {:cont, {request, %{response | body: body}}}
    end
  end
end
