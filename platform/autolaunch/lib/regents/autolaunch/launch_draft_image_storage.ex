defmodule Regents.Autolaunch.LaunchDraftImageStorage do
  @moduledoc false
  import Bitwise
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{LaunchDraft, LaunchDraftImage, Stocks}

  @maximum_bytes 2_097_152
  @content_types ["image/png", "image/jpeg", "image/webp"]
  @png_sig <<137, "PNG\r\n", 26, 10>>
  @jpeg_start <<255, 216>>
  @jpeg_frames [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF]
  @max_pixels 4096 * 4096
  @decode_opts [access: :VIPS_ACCESS_SEQUENTIAL, "fail-on": :VIPS_FAIL_ON_WARNING]

  def maximum_bytes, do: @maximum_bytes

  def validate_image(bytes, ct)
      when is_binary(bytes) and ct in @content_types and byte_size(bytes) in 1..@maximum_bytes do
    case pixels(bytes, ct) do
      {:ok, n} when n > @max_pixels ->
        {:error, :too_many_pixels}

      {:ok, n} when n > 0 ->
        if complete?(bytes, ct) and decodes?(bytes, ct),
          do: {:ok, ct},
          else: {:error, :invalid_image}

      _ ->
        {:error, :invalid_image}
    end
  end

  def validate_image(bytes, _) when is_binary(bytes) and byte_size(bytes) > @maximum_bytes,
    do: {:error, :image_too_large}

  def validate_image(_, _), do: {:error, :invalid_image}

  defp pixels(<<@png_sig, 13::32, "IHDR", w::32, h::32, _::binary>>, "image/png"),
    do: {:ok, w * h}

  defp pixels(<<@jpeg_start, rest::binary>>, "image/jpeg"), do: jpeg_px(rest)
  defp pixels(<<"RIFF", _::little-32, "WEBP", c::binary>>, "image/webp"), do: webp_px(c)
  defp pixels(_, _), do: :error

  defp jpeg_px(<<255, 255, rest::binary>>), do: jpeg_px(<<255, rest::binary>>)

  defp jpeg_px(<<255, m, _::16, _, h::16, w::16, _::binary>>) when m in @jpeg_frames,
    do: {:ok, w * h}

  defp jpeg_px(<<255, m, len::16, rest::binary>>)
       when m not in [0xD8, 0xD9, 0xDA] and len >= 2 and byte_size(rest) >= len - 2 do
    <<_::binary-size(^len - 2), tail::binary>> = rest
    jpeg_px(tail)
  end

  defp jpeg_px(_), do: :error

  defp webp_px(<<t::binary-size(4), len::little-32, rest::binary>>) when byte_size(rest) >= len do
    <<data::binary-size(^len), tail::binary>> = rest
    webp_pic(t, data, tail)
  end

  defp webp_px(_), do: :error

  defp webp_pic("VP8X", <<_::32, w::little-24, h::little-24>>, tail) do
    {fs, dec} = webp_frames(tail, {0, 0})
    {:ok, max((w + 1) * (h + 1) * max(fs, 1), dec)}
  end

  defp webp_pic(t, d, _) when t in ["VP8 ", "VP8L"], do: {:ok, bitstream_px(t, d)}
  defp webp_pic(_, _, _), do: :error

  defp webp_frames(<<t::binary-size(4), len::little-32, rest::binary>>, acc)
       when byte_size(rest) >= len + rem(len, 2) do
    <<d::binary-size(^len), _::binary-size(rem(^len, 2)), tail::binary>> = rest
    webp_frames(tail, webp_frame(t, d, acc))
  end

  defp webp_frames(_, acc), do: acc

  defp webp_frame("ANMF", <<_::binary-size(16), nested::binary>>, {fs, dec}) do
    {_, inside} = webp_frames(nested, {0, 0})
    {fs + 1, dec + inside}
  end

  defp webp_frame(t, d, {fs, dec}) when t in ["VP8 ", "VP8L"], do: {fs, dec + bitstream_px(t, d)}
  defp webp_frame(_, _, acc), do: acc

  defp bitstream_px("VP8 ", <<_::24, 0x9D, 0x01, 0x2A, w::little-16, h::little-16, _::binary>>),
    do: band(w, 0x3FFF) * band(h, 0x3FFF)

  defp bitstream_px("VP8L", <<0x2F, b::little-32, _::binary>>),
    do: (band(b, 0x3FFF) + 1) * (band(b >>> 14, 0x3FFF) + 1)

  defp bitstream_px(_, _), do: 0

  defp complete?(<<@png_sig, rest::binary>>, "image/png"), do: png_ok?(rest, false)

  defp complete?(<<@jpeg_start, _::binary>> = b, "image/jpeg"),
    do: byte_size(b) >= 4 and binary_part(b, byte_size(b) - 2, 2) == <<0xFF, 0xD9>>

  defp complete?(<<"RIFF", sz::little-32, "WEBP", _::binary>> = b, "image/webp"),
    do: sz + 8 == byte_size(b)

  defp complete?(_, _), do: false
  defp png_ok?(<<0::32, "IEND", 0xAE, 0x42, 0x60, 0x82>>, true), do: true

  defp png_ok?(<<len::32, t::binary-size(4), rest::binary>>, idat?)
       when t != "IEND" and byte_size(rest) >= len + 4 do
    <<d::binary-size(^len), crc::32, tail::binary>> = rest
    :erlang.crc32(t <> d) == crc and png_ok?(tail, idat? or (t == "IDAT" and len > 0))
  end

  defp png_ok?(_, _), do: false

  defp decodes?(b, ct) do
    with {:ok, {img, _}} <- vips_load(b, ct), {:ok, _} <- Vix.Vips.Operation.avg(img) do
      true
    else
      _ -> false
    end
  rescue
    _ -> false
  catch
    _, _ -> false
  end

  defp vips_load(b, "image/png"), do: Vix.Vips.Operation.pngload_buffer(b, @decode_opts)
  defp vips_load(b, "image/jpeg"), do: Vix.Vips.Operation.jpegload_buffer(b, @decode_opts)

  defp vips_load(b, "image/webp"),
    do: Vix.Vips.Operation.webpload_buffer(b, [{:n, -1} | @decode_opts])

  def store_and_attach(
        %struct{human_account_id: owner_id} = draft,
        bytes,
        declared_type,
        original_filename,
        %Human{human_account_id: owner_id} = actor
      )
      when is_binary(bytes) and struct in [LaunchDraft, Stocks.LaunchDraft] do
    lane = lane(struct)

    with {:ok, _type} <- validate_image(bytes, declared_type) do
      digest = :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

      Ash.DataLayer.transaction(lane.resource, fn ->
        store_transaction(lane, draft, bytes, declared_type, original_filename, digest, actor)
      end)
    end
  end

  def store_and_attach(_draft, _bytes, _declared_type, _filename, _actor),
    do: {:error, :image_unavailable}

  def public_url(%LaunchDraftImage{id: id, digest: digest}),
    do: Regents.Autolaunch.site_url() <> "/autolaunch/images/#{id}/#{digest}"

  def public_url(%Stocks.LaunchDraftImage{id: id, digest: digest}),
    do: Regents.Autolaunch.site_url() <> "/autolaunch/stock-images/#{id}/#{digest}"

  defp lane(LaunchDraft) do
    %{
      resource: LaunchDraft,
      image_field: :launch_draft_image_id,
      lock: &Regents.Autolaunch.get_my_launch_draft_for_update/2,
      reuse: &Regents.Autolaunch.get_my_launch_draft_image_for_reuse/3,
      create: &Regents.Autolaunch.create_launch_draft_image/5,
      attach: &Regents.Autolaunch.attach_launch_draft_image/3,
      reload: &Regents.Autolaunch.get_my_launch_draft/2
    }
  end

  defp lane(Stocks.LaunchDraft) do
    %{
      resource: Stocks.LaunchDraft,
      image_field: :stock_launch_draft_image_id,
      lock: &Regents.Autolaunch.get_my_stocks_launch_draft_for_update/2,
      reuse: &Regents.Autolaunch.get_my_stock_launch_draft_image_for_reuse/3,
      create: &Regents.Autolaunch.create_stock_launch_draft_image/5,
      attach: &Regents.Autolaunch.attach_stocks_launch_draft_image/3,
      reload: &Regents.Autolaunch.get_my_stocks_launch_draft_by_id/2
    }
  end

  defp store_transaction(lane, expected, bytes, content_type, original_filename, digest, actor) do
    with {:ok, draft} <- locked_draft(lane, expected.id, actor),
         :ok <- unchanged_selection(lane.image_field, draft, expected),
         {:ok, image, reused?} <-
           existing_or_store(lane, draft, bytes, content_type, original_filename, digest, actor),
         :ok <- bounded_url(public_url(image)),
         {:ok, _attached} <- lane.attach.(draft, image.id, actor: actor),
         {:ok, attached} <- lane.reload.(draft.id, actor: actor) do
      %{image: image, draft: attached, reused?: reused?}
    else
      {:error, error} -> Ash.DataLayer.rollback(lane.resource, normalize_error(error))
    end
  end

  defp locked_draft(lane, draft_id, actor) do
    case lane.lock.(draft_id, actor: actor) do
      {:ok, nil} -> {:error, :image_unavailable}
      result -> result
    end
  end

  defp existing_or_store(lane, draft, bytes, content_type, original_filename, digest, actor) do
    case lane.reuse.(draft.id, digest, actor: actor) do
      {:ok, nil} ->
        with {:ok, image} <-
               lane.create.(bytes, content_type, original_filename, draft.id, actor: actor),
             do: {:ok, image, false}

      {:ok,
       %{digest: ^digest, content_type: ^content_type, byte_size: size, bytes: ^bytes} = image}
      when size == byte_size(bytes) ->
        {:ok, image, true}

      {:ok, _different} ->
        {:error, :invalid_image}

      {:error, error} ->
        {:error, error}
    end
  end

  defp unchanged_selection(field, draft, expected) do
    if Map.get(draft, field) == Map.get(expected, field), do: :ok, else: {:error, :image_changed}
  end

  defp bounded_url(url) when is_binary(url) and byte_size(url) <= 256, do: :ok
  defp bounded_url(_url), do: {:error, :image_url_too_long}

  defp normalize_error(%{errors: errors} = error) when is_list(errors) do
    cond do
      validation_error?(errors, "invalid_image") -> :invalid_image
      validation_error?(errors, "image_too_large") -> :image_too_large
      true -> error
    end
  end

  defp normalize_error(error), do: error

  defp validation_error?(errors, expected) do
    Enum.any?(errors, fn
      %{message: ^expected} -> true
      error -> inspect(error) =~ expected
    end)
  end
end

defmodule Regents.Autolaunch.Stocks.LaunchDraftImageStorage do
  @moduledoc false
  alias Regents.Autolaunch.LaunchDraftImageStorage

  defdelegate store_and_attach(draft, bytes, declared_type, original_filename, actor),
    to: LaunchDraftImageStorage

  defdelegate public_url(image), to: LaunchDraftImageStorage
end
