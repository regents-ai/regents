defmodule RegentsWeb.Keyfleet.AgentTools.Run do
  @moduledoc """
  Runs an agent tool's action as the calling agent, as the signed request of
  its browser tool would run: the action's input becomes that
  request's JSON, with any fixed fields the browser tool always sends; its
  body is checked as the request's is; and the resource's `Answer` module
  (`RegentsWeb.Keyfleet.AgentTools.Rooms.Answer` for `RegentsWeb.Keyfleet.AgentTools.Rooms`)
  answers the action's name as it answers the request. Waits for news are
  counted under the `waiter` its caller puts in the action's context.
  """

  alias RegentsWeb.Keyfleet.AgentTools.SignedRequest

  def call(answer, tool, input, context, fixed \\ %{}) do
    params = SignedRequest.params(input.arguments, fixed)

    with :ok <- SignedRequest.check(tool, params, context.actor) do
      waiter = Map.get(context.source_context, :waiter)
      SignedRequest.result(answer.answer(input.action.name, params, context.actor, waiter))
    end
  end
end
