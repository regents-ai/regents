defmodule Regents.Siwa.TokensCrossMachineTest do
  @moduledoc """
  Regression tests for R03: SIWA control token handoff across Fly web machines.

  Verifies that a token traded on one machine (`Tokens.keep/4`) is stored
  encrypted at rest in shared Postgres and retrieved cleanly by another machine
  whose local Nebulex cache is empty, with strict account binding, expiry
  enforcement (including ciphertext-bound expiry against tampered DB columns),
  and immediate cross-machine invalidation on `Tokens.forget/1`.
  """
  use ExUnit.Case, async: false

  alias Regents.Repo
  alias Regents.SiwaControl.Tokens
  alias Regents.Test.GoldenPathDB

  setup_all do
    GoldenPathDB.ensure_started!()

    if is_nil(Process.whereis(Tokens)) do
      {:ok, pid} = Tokens.start_link()
      Process.unlink(pid)
    end

    :ok
  end

  test "hands off encrypted SIWA control token across machines with cleared local cache" do
    GoldenPathDB.in_rollback(fn ->
      topic = "session_authority:cross-machine-#{System.unique_integer([:positive])}"
      account_id = 10_001
      other_account_id = 10_002
      raw_token = "siwa_ctrl_secret_#{System.unique_integer([:positive])}"
      expires_at = DateTime.add(DateTime.utc_now(), 900, :second)

      assert :ok == Tokens.keep(topic, account_id, raw_token, expires_at)

      # Raw token and raw session topic must never appear in plaintext in Postgres.
      digest = :crypto.hash(:sha256, topic)

      assert {:ok, %{rows: [[account_key, ciphertext]]}} =
               Repo.query(
                 "SELECT account_key, encrypted_token FROM regents_app.siwa_control_tokens WHERE topic_digest = $1",
                 [digest]
               )

      assert account_key == Integer.to_string(account_id)
      refute String.contains?(ciphertext, raw_token)
      refute String.contains?(ciphertext, topic)

      # Simulate reading on a sibling Fly machine whose local Nebulex cache has never seen the token.
      Tokens.delete_all!()

      assert {:ok, ^raw_token} = Tokens.token(topic, account_id)
      assert :error == Tokens.token(topic, other_account_id)

      # Overwriting the topic for another account invalidates the previous account immediately.
      replacement_token = "siwa_ctrl_replacement_#{System.unique_integer([:positive])}"
      assert :ok == Tokens.keep(topic, other_account_id, replacement_token, expires_at)
      assert :error == Tokens.token(topic, account_id)
      assert {:ok, ^replacement_token} = Tokens.token(topic, other_account_id)
    end)
  end

  test "enforces token expiry even if DB expires_at column is extended, and invalidates on forget/1" do
    GoldenPathDB.in_rollback(fn ->
      topic = "session_authority:expiry-forget-#{System.unique_integer([:positive])}"
      account_id = 20_001
      raw_token = "siwa_ctrl_expiring_#{System.unique_integer([:positive])}"

      # Already-ended tokens are refused before writing.
      past = DateTime.add(DateTime.utc_now(), -5, :second)
      assert {:error, :ended} == Tokens.keep(topic, account_id, raw_token, past)
      assert :error == Tokens.token(topic, account_id)

      # Short-lived token expires cleanly and cannot be revived by mutating expires_at in SQL.
      short_exp = DateTime.add(DateTime.utc_now(), 80, :millisecond)
      assert :ok == Tokens.keep(topic, account_id, raw_token, short_exp)
      Process.sleep(120)
      assert :error == Tokens.token(topic, account_id)

      digest = :crypto.hash(:sha256, topic)
      far_future = DateTime.add(DateTime.utc_now(), 3_600, :second)

      assert {:ok, _} =
               Repo.query(
                 "UPDATE regents_app.siwa_control_tokens SET expires_at = $1 WHERE topic_digest = $2",
                 [far_future, digest]
               )

      # Authenticated ciphertext carries the original expiry, so tampering fails closed.
      assert :error == Tokens.token(topic, account_id)

      # Active token is removed across machines by forget/1.
      valid_exp = DateTime.add(DateTime.utc_now(), 600, :second)
      active_token = "siwa_ctrl_active_#{System.unique_integer([:positive])}"
      assert :ok == Tokens.keep(topic, account_id, active_token, valid_exp)
      assert {:ok, ^active_token} = Tokens.token(topic, account_id)

      assert :ok == Tokens.forget(nil)
      assert :ok == Tokens.forget(topic)
      assert :error == Tokens.token(topic, account_id)

      assert {:ok, %{rows: []}} =
               Repo.query(
                 "SELECT 1 FROM regents_app.siwa_control_tokens WHERE topic_digest = $1",
                 [digest]
               )
    end)
  end
end
