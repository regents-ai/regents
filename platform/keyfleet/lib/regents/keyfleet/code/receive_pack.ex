defmodule Regents.Keyfleet.Code.ReceivePack do
  @moduledoc """
  Which branches and tags one push moved, read from git's own exchange: the
  commands at the start of the request (`old new ref`, after any `shallow`
  lines, the first carrying the client's capabilities) and the store's report
  of each (`ok ref` or `ng ref reason`), inside side band 1 when the client
  asked for side bands.

  Only a ref the store reported `ok` and that still points at a commit counts:
  a deleted branch moved nothing anyone can read.
  """

  @doc "Stream the successful updates from an upload followed by its store report."
  def updates(file, size) do
    commands =
      file
      |> read_from(0)
      |> packets()
      |> Stream.take_while(&(&1 != :flush))
      |> Stream.drop_while(&String.starts_with?(&1, "shallow "))

    with first when is_binary(first) <- Enum.at(commands, 0),
         [command, capabilities] <- String.split(first, <<0>>, parts: 2),
         caps = String.split(capabilities),
         true <- "report-status" in caps or "report-status-v2" in caps,
         {:ok, done} <- report(read_from(file, size), caps) do
      [command]
      |> Stream.concat(Stream.drop(commands, 1))
      |> Stream.flat_map(&update(&1, done))
    else
      _unreadable -> []
    end
  end

  defp update(line, done) do
    with [_old, new, ref] <- String.split(String.trim_trailing(line), " "),
         true <- ref in done and not deletion?(new) do
      [%{ref: ref, head: new}]
    else
      _other -> []
    end
  end

  defp report(chunks, caps) do
    lines =
      if "side-band-64k" in caps or "side-band" in caps do
        chunks
        |> packets()
        |> Stream.flat_map(fn
          <<1, data::binary>> -> [data]
          _progress -> []
        end)
        |> packets()
      else
        packets(chunks)
      end

    case Enum.reduce_while(lines, MapSet.new(), &status/2) do
      {:ok, _refs} = result -> result
      _incomplete -> :error
    end
  end

  defp status(:flush, refs), do: {:halt, {:ok, refs}}
  defp status("ok " <> ref, refs), do: {:cont, MapSet.put(refs, String.trim_trailing(ref))}
  defp status(_other, refs), do: {:cont, refs}

  defp deletion?(head), do: head =~ ~r/\A0+\z/

  # Commands and reports can each span many reads. Read by offset so parsing
  # the report does not change where we resume reading the commands.
  defp read_from(file, offset) do
    Stream.unfold(offset, fn pos ->
      case :file.pread(file, pos, 65_536) do
        {:ok, bytes} -> {bytes, pos + byte_size(bytes)}
        :eof -> nil
      end
    end)
  end

  # Keep at most one unfinished packet between reads, even when the store
  # splits a status packet across side bands. Stop before the pack contents.
  defp packets(chunks) do
    Stream.transform(chunks, "", fn
      _chunk, :done -> {:halt, :done}
      chunk, rest -> split(rest <> chunk, [])
    end)
  end

  defp split("0000" <> _rest, acc), do: {Enum.reverse([:flush | acc]), :done}

  defp split(<<size::binary-size(4), rest::binary>> = data, acc) do
    with {length, ""} when length > 4 <- Integer.parse(size, 16),
         <<line::binary-size(^length - 4), rest::binary>> <- rest do
      split(rest, [line | acc])
    else
      partial when is_binary(partial) -> {Enum.reverse(acc), data}
      _broken -> {Enum.reverse(acc), :done}
    end
  end

  defp split(data, acc), do: {Enum.reverse(acc), data}
end
