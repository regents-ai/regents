defmodule Regents.Autolaunch.ShareVideoRequest.Render do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(changeset, opts, context) do
    renderer = Application.fetch_env!(:regents, :autolaunch_share_video_renderer)
    renderer.change(changeset, opts, context)
  end
end
