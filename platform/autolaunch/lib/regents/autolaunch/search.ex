defmodule Regents.Autolaunch.Search do
  @moduledoc false
  require Ash.Query

  @match 0.45
  @limit 80
  @bytes 320

  def normalize(value) when is_binary(value) do
    value
    |> String.replace_invalid(" ")
    |> String.replace(~r/(?![\x{200C}\x{200D}])[\p{Cc}\p{Cf}\p{Z}]/u, " ")
    |> String.split()
    |> Enum.join(" ")
    |> String.graphemes()
    |> Enum.take(@limit)
    |> Enum.reduce_while("", fn character, text ->
      if byte_size(text) + byte_size(character) <= @bytes,
        do: {:cont, text <> character},
        else: {:halt, text}
    end)
    |> String.trim_trailing()
  end

  def normalize(_value), do: ""
  def rank(query, "", order), do: Ash.Query.sort(query, order)

  def rank(query, search, order) do
    term = String.downcase(search)
    address = if Regex.match?(~r/\A(0x)?[0-9a-f]{6,40}\z/, term), do: term
    arguments = %{term: term, address: address}

    query
    |> Ash.Query.filter(
      search_rank(term: ^arguments.term, address: ^arguments.address) >= ^@match
    )
    |> Ash.Query.sort([{:search_rank, {arguments, :desc}} | order])
  end
end
