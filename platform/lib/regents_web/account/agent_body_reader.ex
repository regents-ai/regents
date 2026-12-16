defmodule RegentsWeb.Account.AgentBodyReader do
  @moduledoc """
  Keeps the exact bytes of every body the API takes, so the sign-in service can
  check them against the request's signature (`RegentsWeb.Account.PairedAgent`,
  `RegentAgents.HTTP`): any of them may come from an agent. The pages' own form
  bodies are read as before.
  """

  # Ordinary signed bodies use the same limit as RegentIdentity.BodyReader.
  @limit 8192
  # Keyfleet notebook creation advertises up to 20,480 bytes of Python code plus JSON metadata.
  @notebook_create_limit 64 * 1024
  # These routes accept a 64 KiB field and additional JSON and signature data.
  @patchbay_limit 128 * 1024
  # Lockfile/SBOM scans accept up to 2 MiB manifests (or before+after for diff-crypto) plus JSON escaping.
  @patchbay_scan_limit 5 * 1024 * 1024
  @mcp_limit 2_621_440
  # A 2 MiB picture expands to this size in base64, plus the draft's text.
  @draft_limit 4 * div(2 * 1024 * 1024 + 2, 3) + @limit
  # A 5 MiB .tar.gz order intake archive in base64, plus order metadata JSON.
  @techtree_order_limit 4 * div(5 * 1024 * 1024 + 2, 3) + 16_384
  # The optional 2 MiB trace is JSON text escaped inside the bridge's JSON envelope.
  @techtree_result_metadata_limit 2 * (2 * 1024 * 1024) + 65_536
  @techtree_deliver_limit 4 * div(128 * 1024 * 1024 + 2, 3) + @techtree_result_metadata_limit
  # Stripe webhook deliveries are strictly capped at 64 KiB and verified over exact raw bytes.
  @techtree_stripe_webhook_limit 65_536

  def read_body(conn, opts) do
    cond do
      techtree_stripe_webhook_post?(conn) ->
        techtree_stripe_webhook_body(conn, opts)

      techtree_publication_post?(conn) ->
        publication_body(conn, opts)

      limit = bounded_raw_limit(conn) ->
        read_bounded_body(conn, opts, limit, [])

      limit = siwa_signed_limit(conn) ->
        Siwa.AgentAuthPlug.read_body(conn, opts, limit)

      true ->
        RegentIdentity.BodyReader.read_body(conn, opts)
    end
  end

  defp bounded_raw_limit(conn) do
    techtree_factory_result_limit(conn) ||
      if(patchbay_scan_post?(conn), do: @patchbay_scan_limit)
  end

  defp siwa_signed_limit(conn) do
    cond do
      techtree_model_climb_post?(conn) -> Regents.Techtree.ModelClimb.Proof.maximum_bytes()
      techtree_order_post?(conn) -> @techtree_order_limit
      autolaunch_draft_patch?(conn) -> @draft_limit
      true -> signed_limit(conn)
    end
  end

  defp read_bounded_body(conn, opts, remaining, acc) do
    read_opts = Keyword.merge(opts, length: min(remaining, 1_000_000))

    case Plug.Conn.read_body(conn, read_opts) do
      {:ok, chunk, conn} ->
        {:ok, IO.iodata_to_binary(Enum.reverse([chunk | acc])), conn}

      {:more, chunk, conn} ->
        next = remaining - byte_size(chunk)

        if next <= 0 do
          {:more, IO.iodata_to_binary(Enum.reverse([chunk | acc])), conn}
        else
          read_bounded_body(conn, opts, next, [chunk | acc])
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp techtree_stripe_webhook_body(conn, opts) do
    case read_bounded_body(conn, opts, @techtree_stripe_webhook_limit, []) do
      {:ok, body, conn} ->
        {:ok, body, Plug.Conn.put_private(conn, :techtree_stripe_raw_body, body)}

      other ->
        other
    end
  end

  defp techtree_stripe_webhook_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "stripe", "webhook"]
       }),
       do: true

  defp techtree_stripe_webhook_post?(_conn), do: false

  defp publication_body(conn, opts) do
    case Siwa.AgentAuthPlug.read_body(conn, opts, Regents.Techtree.Network.maximum_body_bytes()) do
      {:ok, body, conn} -> {:ok, body, Plug.Conn.assign(conn, :submitted_bytes, body)}
      other -> other
    end
  end

  defp techtree_publication_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "publications"]
       }),
       do: true

  defp techtree_publication_post?(_conn), do: false

  defp techtree_model_climb_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "model-climb", "reports"]
       }),
       do: true

  defp techtree_model_climb_post?(_conn), do: false

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "account", "orders"]
       }),
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "account", "orders", "skills-promo"]
       }),
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "account", "orders", _id, "materials"]
       }),
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", lane, "uplift"]
       })
       when lane in ["skills", "environments"],
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", lane, "uplift", rail]
       })
       when lane in ["skills", "environments"] and rail in ["x402", "mpp", "stripe"],
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "agent-bench"]
       }),
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "agent-bench", rail]
       })
       when rail in ["x402", "mpp", "stripe"],
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "trace-diagnosis"]
       }),
       do: true

  defp techtree_order_post?(%{
         method: "POST",
         path_info: ["api", "v1", "techtree", "trace-diagnosis", rail]
       })
       when rail in ["x402", "mpp", "stripe"],
       do: true

  defp techtree_order_post?(_conn), do: false

  # Verify the operator Bearer token before raising a result's body limit,
  # so unauthenticated or invalid requests are cut off at @limit (8 KiB).
  defp techtree_factory_result_limit(
         %{
           method: "POST",
           path_info: ["api", "v1", "techtree", "factory", "orders", _id, action]
         } = conn
       )
       when action in ["deliver", "fail"] do
    if Regents.Techtree.Factory.valid_operator_headers?(
         Plug.Conn.get_req_header(conn, "authorization")
       ) do
      if action == "deliver", do: @techtree_deliver_limit, else: @techtree_result_metadata_limit
    end
  end

  defp techtree_factory_result_limit(_conn), do: nil

  defp autolaunch_draft_patch?(%{
         method: "PATCH",
         path_info: ["api", "agent", "v1", "autolaunch", "drafts", kind]
       })
       when kind in ["revstake", "memestock"],
       do: true

  defp autolaunch_draft_patch?(_conn), do: false

  defp patchbay_scan_post?(%{
         method: "POST",
         path_info: ["api", "v1", "patchbay", "security", action]
       })
       when action in ["check-stack", "check-crypto", "diff-crypto"],
       do: true

  defp patchbay_scan_post?(_conn), do: false

  defp signed_limit(%{method: "POST", path_info: ["api", "v1", "techtree", "formal-proofs"]}),
    do: Regents.Techtree.PostMath.Proof.maximum_bytes()

  defp signed_limit(%{method: "POST", path_info: ["mcp"]}), do: @mcp_limit
  defp signed_limit(%{method: "POST", path_info: ["mcp", _connector]}), do: @mcp_limit
  defp signed_limit(%{method: "POST", path_info: ["patchbay", "chatgpt", "mcp"]}), do: @mcp_limit
  defp signed_limit(%{method: "POST", path_info: ["a2a", "v1" | _]}), do: @patchbay_limit

  defp signed_limit(%{
         method: "POST",
         path_info: [
           "api",
           "v1",
           "keyfleet",
           "agent",
           "fleets",
           _,
           "projects",
           _,
           "notebooks",
           "create"
         ]
       }),
       do: @notebook_create_limit

  defp signed_limit(%{
         method: "POST",
         path_info: [
           "api",
           "v1",
           "keyfleet",
           "agent",
           "fleets",
           _,
           "projects",
           _,
           "notebooks",
           _,
           "files",
           operation
         ]
       })
       when operation in ["add", "write"],
       do: Application.fetch_env!(:regents, :keyfleet_notebooks)[:max_request_bytes]

  defp signed_limit(%{method: "POST", path_info: ["patchbay", "known-fixes", _]}),
    do: @patchbay_limit

  defp signed_limit(%{method: method, path_info: ["api", "v1", "patchbay" | _]})
       when method in ["POST", "PATCH"],
       do: @patchbay_limit

  defp signed_limit(%{method: method, path_info: ["api", "agent", "v1", "patchbay" | _]})
       when method in ["POST", "PATCH"],
       do: @patchbay_limit

  defp signed_limit(%{method: method, path_info: ["api" | _]}) when method in ["POST", "PATCH"],
    do: @limit

  defp signed_limit(_conn), do: nil
end
