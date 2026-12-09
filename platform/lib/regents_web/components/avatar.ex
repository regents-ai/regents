defmodule RegentsWeb.Components.Avatar do
  @moduledoc """
  Shared avatar frame with `object-fit: cover` and a CSP-safe monogram fallback
  when the image URL is absent or fails to load (handled by `avatar_fallback.ts`
  via a capture-phase `error` listener rather than inline `onerror` handlers).
  """
  use Phoenix.Component

  attr :id, :string, default: nil
  attr :src, :string, default: nil
  attr :name, :string, default: nil
  attr :alt, :string, default: ""
  attr :class, :string, default: nil
  attr :img_id, :string, default: nil
  attr :img_class, :string, default: nil
  attr :width, :integer, default: 64
  attr :height, :integer, default: 64
  attr :loading, :string, default: "lazy"

  def avatar(assigns) do
    assigns =
      assign(assigns,
        has_src?: is_binary(assigns.src) and String.trim(assigns.src) != "",
        monogram: initials(assigns.name)
      )

    ~H"""
    <span id={@id} class={["rg-avatar", @class]} data-avatar-box>
      <img
        :if={@has_src?}
        id={@img_id}
        class={@img_class}
        src={@src}
        alt={@alt}
        width={@width}
        height={@height}
        loading={@loading}
        decoding="async"
        referrerpolicy="no-referrer"
        data-avatar-img
      />
      <span class="rg-avatar__fallback" aria-hidden="true" hidden={@has_src?}>
        {@monogram}
      </span>
    </span>
    """
  end

  @doc "Derives 1–2 uppercase grapheme initials from a display name, handle, or wallet."
  def initials(nil), do: "R"

  def initials(raw) when is_binary(raw) do
    cleaned =
      raw
      |> String.trim()
      |> String.trim_leading("@")
      |> String.replace(~r/\A0x/i, "")

    parts =
      cleaned
      |> String.split(~r/[\s._\-·\/]+/u, trim: true)
      |> Enum.map(&first_alnum_grapheme/1)
      |> Enum.reject(&(&1 == ""))

    case parts do
      [first, second | _] -> String.upcase(first <> second)
      [single] -> String.upcase(single)
      [] -> fallback_grapheme(cleaned)
    end
  end

  def initials(_), do: "R"

  defp first_alnum_grapheme(word) do
    word
    |> String.graphemes()
    |> Enum.find("", &Regex.match?(~r/\A[\p{L}\p{N}]\z/u, &1))
  end

  defp fallback_grapheme(""), do: "R"

  defp fallback_grapheme(cleaned) do
    cleaned |> String.graphemes() |> List.first("R") |> String.upcase()
  end
end
