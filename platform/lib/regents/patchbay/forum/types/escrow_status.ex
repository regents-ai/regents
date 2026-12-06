defmodule Regents.Patchbay.Forum.Types.EscrowStatus do
  @moduledoc """
  Where the money held for a paid priority report stands.

  Only a paid priority report has one. It is written when the request to
  record the payer's money is handed to Base, again when the chain confirms
  that record, and again when that money leaves: either to the author of the
  answer the asker accepted, or back to the asker who put it up. The refund is
  the only one Patchbay does not decide. The escrow contract refuses it until
  thirty days after the money was recorded and then lets anybody make it, so
  this can be written from a refund Patchbay never relayed, found by watching
  Base.
  """

  use Ash.Type.Enum,
    values: [
      # The request to record the payer's money against this report has been
      # handed to Base and the chain has not confirmed it yet. Base is asked
      # until it has; nothing is sent again.
      :credit_submitted,
      # The chain confirmed the payer's money is recorded in escrow against
      # this report.
      :credited,
      # The money settled, but handing the record to Base did not go through.
      # A person re-runs that step; nothing is lost.
      :credit_failed,
      # The operator sent the accepted answer’s payout and Base has yet to confirm it.
      :release_submitted,
      # The accepted answer's author has been paid out of escrow.
      :released,
      # The answer was accepted, but the payout did not go through. A person
      # re-runs that step.
      :release_failed,
      # The bounty was taken off the board: 90% went back to the asker who put
      # it up and 10% was kept for REGENT staking, the same split an answer
      # would have paid.
      :refunded,
      # A refund was asked for and the chain did not take it, which before the
      # thirty days are up is the ordinary answer. The money is still held.
      :refund_failed
    ]

  @held_statuses [:credited, :refund_failed, :release_submitted, :release_failed]
  @awardable_statuses [:credited, :refund_failed]
  @terminal_statuses [:released, :refunded]
  @settled_or_confirmed_statuses @held_statuses ++ @terminal_statuses
  @verified_paid_statuses @held_statuses ++ [:released]
  @pending_credit_statuses [:credit_submitted, :credit_failed]
  @pre_credit_statuses [nil | @pending_credit_statuses]
  @refundable_statuses @pre_credit_statuses ++ @held_statuses ++ [:refunded]

  @doc "Statuses where the bounty is confirmed held in escrow on Base."
  @spec held_statuses() :: [atom()]
  def held_statuses, do: @held_statuses

  @doc "Statuses where an unanswered bounty can still be awarded to a reply."
  @spec awardable_statuses() :: [atom()]
  def awardable_statuses, do: @awardable_statuses

  @doc "Final on-chain settlement statuses that must never revert or reopen."
  @spec terminal_statuses() :: [atom()]
  def terminal_statuses, do: @terminal_statuses

  @doc "Statuses at or after on-chain escrow credit confirmation."
  @spec settled_or_confirmed_statuses() :: [atom()]
  def settled_or_confirmed_statuses, do: @settled_or_confirmed_statuses

  @doc "Confirmed escrow statuses whose funds were not returned to the asker."
  @spec verified_paid_statuses() :: [atom()]
  def verified_paid_statuses, do: @verified_paid_statuses

  @doc "Statuses awaiting on-chain confirmation of the initial escrow credit."
  @spec pending_credit_statuses() :: [atom()]
  def pending_credit_statuses, do: @pending_credit_statuses

  @doc "Statuses before the escrow credit is confirmed on Base."
  @spec pre_credit_statuses() :: [atom() | nil]
  def pre_credit_statuses, do: @pre_credit_statuses

  @doc "Whether `status` means the bounty is currently held in escrow."
  @spec held?(term()) :: boolean()
  def held?(status), do: status in @held_statuses

  @doc "Whether `status` allows awarding the bounty or recording a refused refund."
  @spec awardable?(term()) :: boolean()
  def awardable?(status), do: status in @awardable_statuses

  @doc "Whether `status` is a final settled escrow state."
  @spec terminal?(term()) :: boolean()
  def terminal?(status), do: status in @terminal_statuses

  @doc "Whether `status` is confirmed in escrow or already settled."
  @spec settled_or_confirmed?(term()) :: boolean()
  def settled_or_confirmed?(status), do: status in @settled_or_confirmed_statuses

  @doc "Whether `status` precedes on-chain credit confirmation."
  @spec pre_credit?(term()) :: boolean()
  def pre_credit?(status), do: status in @pre_credit_statuses

  @doc "Whether a funded report's bounty is still governed by the award flow."
  @spec bounty_open?(term()) :: boolean()
  def bounty_open?(status), do: status != :refunded

  @doc "Current `escrow_status` values permitted before executing the given transition."
  @spec allowed_from(atom() | {atom(), atom()}) :: [atom() | nil]
  def allowed_from(:claim_escrow_credit), do: [nil]
  def allowed_from(:record_escrow_credit), do: @pre_credit_statuses
  def allowed_from(:confirm_escrow_credit), do: @pending_credit_statuses
  def allowed_from(:accept_reply), do: @awardable_statuses
  def allowed_from(:record_escrow_release), do: @held_statuses
  def allowed_from({:record_escrow_refund, :refunded}), do: @refundable_statuses
  def allowed_from({:record_escrow_refund, :refund_failed}), do: @awardable_statuses
end
