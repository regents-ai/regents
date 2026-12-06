defmodule Regents.Autolaunch.XOAuth do
  @moduledoc false

  alias Assent.Strategy.OAuth2
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.XConnection

  @attempt_ttl 600
  @max_intent_sequence 9_007_199_254_740_991
  @scope "tweet.read users.read"

  def enabled?, do: match?({:ok, _}, client_id())
  def origin, do: Regents.Autolaunch.site_url()

  def begin(claim, role, intent_params) do
    with {:ok, role} <- role(role),
         {:ok, intent} <- intent(intent_params),
         {:ok, config} <- config(),
         {:ok, %{url: url, session_params: params}} <- OAuth2.authorize_url(config),
         {:ok, state} <- required_binary(params, :state),
         {:ok, verifier} <- required_binary(params, :code_verifier),
         {:ok, generation} <- attempt_generation(claim, state) do
      attrs = %{
        role: role,
        attempt_state: state,
        attempt_verifier: verifier,
        attempt_generation: generation,
        attempt_expires_at: DateTime.add(DateTime.utc_now(), @attempt_ttl, :second),
        intent_sequence: intent.sequence,
        intent_generation: intent.generation
      }

      with {:ok, _} <- SessionAuthority.transact_exact(claim, &persist_attempt(&1, role, attrs)),
           do: {:ok, %{url: url, role: role, generation: generation}}
    end
  end

  def callback(claim, %{"state" => state} = params) when is_binary(state) do
    with {:ok, generation} <- attempt_generation(claim, state),
         {:ok, attempt} <- preflight(claim, state, generation) do
      case complete_callback(claim, attempt, params) do
        {:ok, _} = ok ->
          ok

        {:error, reason} ->
          clear_attempt(claim, attempt)
          {:error, reason, %{role: attempt.role, generation: attempt.generation}}
      end
    end
  end

  def callback(_, _), do: {:error, :invalid_callback}

  def disconnect(claim, role, intent_params) do
    with {:ok, role} <- role(role),
         {:ok, intent} <- intent(intent_params),
         do: mutate_intent(claim, role, intent, :disconnect)
  end

  def cancel(claim, role, intent_params) do
    with {:ok, role} <- role(role),
         {:ok, intent} <- intent(intent_params),
         true <-
           is_binary(intent.cancel_generation) and is_integer(intent.cancel_sequence) and
             intent.cancel_sequence < intent.sequence do
      mutate_intent(claim, role, intent, :cancel)
    else
      false -> {:error, :invalid_intent}
      {:error, reason} -> {:error, reason}
    end
  end

  def public_for_humans(ids) do
    ids = ids |> Enum.filter(&is_integer/1) |> Enum.uniq()
    if ids == [], do: {:ok, []}, else: Regents.Autolaunch.list_public_x_connections(ids)
  end

  defp complete_callback(claim, attempt, params) do
    with {:ok, cfg} <- config(),
         cb_cfg =
           Keyword.put(cfg, :session_params, %{
             state: attempt.state,
             code_verifier: attempt.verifier
           }),
         {:ok, %{user: resp}} <- provider_callback(cb_cfg, params),
         {:ok, id} <- identity(resp),
         {:ok, _} <- finish(claim, attempt, id) do
      {:ok, %{role: attempt.role, generation: attempt.generation}}
    end
  end

  defp persist_attempt(account, role, attrs) do
    actor = %Human{human_account_id: account.id}

    case Regents.Autolaunch.get_my_x_connection_for_update(role, actor: actor) do
      {:ok, nil} ->
        Regents.Autolaunch.begin_x_connection_attempt(attrs, actor: actor)

      {:ok, conn} ->
        if attrs.intent_sequence > intent_sequence(conn),
          do:
            Regents.Autolaunch.replace_x_connection_attempt(conn, Map.delete(attrs, :role),
              actor: actor
            ),
          else: {:error, :stale_intent}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp mutate_intent(claim, role, intent, action) do
    with {:ok, _} <-
           SessionAuthority.transact_exact(
             claim,
             &mutate_intent_account(&1, role, intent, action)
           ),
         do: {:ok, %{role: role, generation: intent.generation}}
  end

  defp mutate_intent_account(account, role, intent, action) do
    actor = %Human{human_account_id: account.id}

    case Regents.Autolaunch.get_my_x_connection_for_update(role, actor: actor) do
      {:ok, nil} ->
        Regents.Autolaunch.record_x_connection_intent(
          %{role: role, intent_sequence: intent.sequence, intent_generation: intent.generation},
          actor: actor
        )

      {:ok, conn} ->
        if valid_intent_transition?(conn, intent, action),
          do: apply_intent_action(conn, intent, action, actor),
          else: {:error, :stale_intent}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp apply_intent_action(c, i, :cancel, a),
    do: Regents.Autolaunch.cancel_x_connection_attempt(c, i.sequence, i.generation, actor: a)

  defp apply_intent_action(c, i, :disconnect, a),
    do: Regents.Autolaunch.disconnect_x_connection(c, i.sequence, i.generation, actor: a)

  defp valid_intent_transition?(c, i, :disconnect), do: i.sequence > intent_sequence(c)

  defp valid_intent_transition?(c, i, :cancel) do
    cur = intent_sequence(c)

    (cur < i.cancel_sequence or
       (cur == i.cancel_sequence and c.intent_generation == i.cancel_generation)) and
      i.sequence > cur
  end

  defp preflight(claim, state, generation) do
    case SessionAuthority.transact_exact(claim, &preflight_account(&1, state, generation)) do
      {:ok, {:active, attempt}} -> {:ok, attempt}
      {:ok, :expired} -> {:error, :invalid_or_expired_attempt}
      {:error, reason} -> {:error, reason}
    end
  end

  defp preflight_account(account, state, generation) do
    actor = %Human{human_account_id: account.id}

    with {:ok, conns} <- Regents.Autolaunch.list_my_x_connections(actor: actor),
         do:
           conns
           |> Enum.find(&state_matches?(&1, state))
           |> preflight_connection(actor, generation)
  end

  defp preflight_connection(%XConnection{} = conn, actor, gen) do
    attempt = %{
      role: conn.role,
      state: conn.attempt_state,
      verifier: conn.attempt_verifier,
      generation: conn.attempt_generation
    }

    if active?(conn) and conn.attempt_generation == gen,
      do: {:ok, {:active, attempt}},
      else: expire_attempt(conn, attempt, actor)
  end

  defp preflight_connection(_, _, _), do: {:error, :invalid_or_expired_attempt}

  defp expire_attempt(conn, attempt, actor) do
    with {:ok, locked} <-
           Regents.Autolaunch.get_my_x_connection_for_update(conn.role, actor: actor),
         true <- same_attempt?(locked, attempt),
         {:ok, _} <- Regents.Autolaunch.clear_x_connection_attempt(locked, actor: actor) do
      {:ok, :expired}
    else
      _ -> {:ok, :expired}
    end
  end

  defp finish(claim, attempt, identity) do
    SessionAuthority.transact_exact(claim, fn account ->
      actor = %Human{human_account_id: account.id}

      with {:ok, %XConnection{} = conn} <-
             Regents.Autolaunch.get_my_x_connection_for_update(attempt.role, actor: actor),
           true <- same_attempt?(conn, attempt) and active?(conn) do
        Regents.Autolaunch.complete_x_connection_attempt(
          conn,
          Map.merge(identity, %{
            verified_at: DateTime.utc_now(),
            next_generation: Ash.UUID.generate()
          }),
          actor: actor
        )
      else
        _ -> {:error, :stale_attempt}
      end
    end)
  end

  defp clear_attempt(claim, attempt) do
    SessionAuthority.transact_exact(claim, fn account ->
      actor = %Human{human_account_id: account.id}

      with {:ok, %XConnection{} = conn} <-
             Regents.Autolaunch.get_my_x_connection_for_update(attempt.role, actor: actor),
           true <- same_attempt?(conn, attempt),
           {:ok, conn} <- Regents.Autolaunch.clear_x_connection_attempt(conn, actor: actor) do
        {:ok, conn}
      else
        _ -> {:ok, nil}
      end
    end)
  end

  defp provider_callback(config, params) do
    OAuth2.callback(config, params)
  rescue
    _ -> {:error, :provider_failure}
  catch
    _, _ -> {:error, :provider_failure}
  end

  defp config do
    with {:ok, cid} <- client_id() do
      {:ok,
       [
         client_id: cid,
         base_url: "https://api.x.com",
         authorize_url: "https://x.com/i/oauth2/authorize",
         token_url: "https://api.x.com/2/oauth2/token",
         user_url: "https://api.x.com/2/users/me?user.fields=profile_image_url,name,username",
         redirect_uri: origin() <> "/auth/x/callback",
         authorization_params: [scope: @scope],
         code_verifier: true
       ]}
    end
  end

  defp client_id do
    case Application.get_env(:regents, :x_oauth_client_id) do
      cid when is_binary(cid) ->
        if String.trim(cid) != "", do: {:ok, String.trim(cid)}, else: {:error, :x_oauth_disabled}

      _ ->
        {:error, :x_oauth_disabled}
    end
  end

  defp identity(%{"data" => data}) when is_map(data), do: identity(data)

  defp identity(%{"id" => id, "username" => username} = user)
       when is_binary(id) and is_binary(username) do
    with {:ok, id} <- bounded(id, 64),
         {:ok, username} <- bounded(username, 64),
         {:ok, display_name} <- optional_bounded(user["name"], 100),
         {:ok, avatar_url} <- optional_https_url(user["profile_image_url"]) do
      {:ok,
       %{x_user_id: id, username: username, display_name: display_name, avatar_url: avatar_url}}
    end
  end

  defp identity(_), do: {:error, :invalid_x_identity}

  defp bounded(v, max) when is_binary(v) do
    v = String.trim(v)

    if v != "" and String.valid?(v) and byte_size(v) <= max,
      do: {:ok, v},
      else: {:error, :invalid_x_identity}
  end

  defp optional_bounded(nil, _), do: {:ok, nil}
  defp optional_bounded(v, max), do: bounded(v, max)

  defp optional_https_url(nil), do: {:ok, nil}

  defp optional_https_url(v) when is_binary(v) do
    with {:ok, v} <- bounded(v, 500),
         %URI{scheme: "https", host: host, userinfo: nil} when is_binary(host) <- URI.parse(v) do
      {:ok, v}
    else
      _ -> {:error, :invalid_x_identity}
    end
  end

  defp optional_https_url(_), do: {:error, :invalid_x_identity}

  defp role("profile"), do: {:ok, :profile}
  defp role("company"), do: {:ok, :company}
  defp role(_), do: {:error, :invalid_role}

  defp required_binary(params, key) do
    case Map.get(params, key) do
      v when is_binary(v) and v != "" -> {:ok, v}
      _ -> {:error, :invalid_oauth_attempt}
    end
  end

  defp intent(params) when is_map(params) do
    seq = params["intent_sequence"]
    cseq = params["cancel_sequence"]

    with true <- valid_seq?(seq),
         {:ok, gen} <- Ecto.UUID.cast(params["intent_generation"]),
         {:ok, cgen} <-
           if(is_nil(params["cancel_generation"]),
             do: {:ok, nil},
             else: Ecto.UUID.cast(params["cancel_generation"])
           ),
         true <- is_nil(cseq) or valid_seq?(cseq) do
      {:ok, %{sequence: seq, generation: gen, cancel_generation: cgen, cancel_sequence: cseq}}
    else
      _ -> {:error, :invalid_intent}
    end
  end

  defp intent(_), do: {:error, :invalid_intent}

  defp valid_seq?(s), do: is_integer(s) and s > 0 and s <= @max_intent_sequence
  defp intent_sequence(%{intent_sequence: s}) when is_integer(s), do: s
  defp intent_sequence(_), do: 0

  defp attempt_generation(%{lineage: lineage, generation: gen}, state)
       when is_binary(lineage) and is_integer(gen) and gen >= 0 and is_binary(state) do
    digest =
      :crypto.hash(:sha256, [
        "autolaunch:x-oauth-attempt:v1",
        <<0>>,
        lineage,
        <<0>>,
        Integer.to_string(gen),
        <<0>>,
        state
      ])

    {:ok, digest |> binary_part(0, 16) |> Ecto.UUID.load!()}
  end

  defp attempt_generation(_, _), do: {:error, :stale_authority}

  defp state_matches?(%{attempt_state: e}, p)
       when is_binary(e) and is_binary(p) and byte_size(e) == byte_size(p),
       do: Plug.Crypto.secure_compare(e, p)

  defp state_matches?(_, _), do: false

  defp active?(%{attempt_expires_at: %DateTime{} = exp}),
    do: DateTime.compare(exp, DateTime.utc_now()) == :gt

  defp active?(_), do: false

  defp same_attempt?(c, a) do
    c.role == a.role and c.attempt_generation == a.generation and c.attempt_verifier == a.verifier and
      state_matches?(c, a.state)
  end
end
