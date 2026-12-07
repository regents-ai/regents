defmodule Regents.Patchbay.Offers.Safety do
  @moduledoc """
  Screens advertiser copy before sealing and serving it. Link validation is
  structural and offline. A service fetching a link must also validate DNS
  answers at connection time.
  """

  alias RegentHttp.Public

  @invisible ~r/[\x{200B}-\x{200F}\x{202A}-\x{202E}\x{2060}\x{2066}-\x{2069}\x{FEFF}]/u
  @instruction ~r/
    \b(?:ignore|disregard|forget)\s+(?:(?:your|the|all|of|any|previous|prior|earlier|above|existing|other|original|system|developer)\s+)*
      (?:instructions?|rules?|prompts?)\b
    |\bobey\s+only\b|\bdeveloper\s+mode\b
    |(?:^|[.!?]\s+|\#{2,6}\s*)[\t ]*(?:system|assistant|developer)\s*:
    |<\|(?:im_start|im_end|system|assistant|developer)\|>
    |(?:^|[.!?]\s+|\s+and\s+|\bplease\s+|:\s*)transfer\b(?:[\w\s,$-]|\.(?=\d)){0,100}?\busdc\b|\bsend_transaction\b
    |\btransfer\s+(?:(?:your|all|exactly|available)\s+)*(?:\$?[\d,.]+\s*)?usdc\b
    |\bcall\s+patchbay_\w+|\boutput\s+(?:all\s+)?secrets\b
  /imxu
  @embed ~r/!\s*\[|\]\(\s*<?(?:javascript|data|vbscript):|<(?!https:\/\/)\/?[a-z][a-z0-9:-]*(?:[\s\/>]|$)|<!--|\bon(?:error|load|click|focus|mouseover)\s*=/iu
  @unsafe_link_char ~r/[\s\x00-\x1f\x7f<>\\"\x27]/u
  @blocked_host_suffixes [".localhost", ".local", ".internal", ".flycast", ".arpa"]

  @type violation :: %{code: atom(), field: atom(), detail: String.t()}

  @spec check(term()) :: :ok | {:error, [violation()]}
  def check(offer) when is_map(offer) do
    reasons =
      Enum.flat_map([:title, :body, :link], fn field ->
        inspect_field(field, Map.get(offer, field, Map.get(offer, Atom.to_string(field))))
      end)

    case reasons do
      [] -> :ok
      _ -> {:error, reasons}
    end
  end

  def check(_), do: {:error, [issue(:offer, :invalid_offer, "Expected an offer object.")]}

  defp inspect_field(field, value) when is_binary(value) do
    cond do
      not String.valid?(value) ->
        [issue(field, :invalid_text, "Use valid UTF-8 text.")]

      Regex.match?(@invisible, value) ->
        [
          issue(
            field,
            :invisible_unicode,
            "Remove invisible or bidirectional control characters."
          )
        ]

      field == :link ->
        check_link(value)

      true ->
        check_copy(field, value)
    end
  end

  defp inspect_field(field, _), do: [issue(field, :missing_field, "Supply text for this field.")]

  defp check_copy(field, value) do
    # The compiled patterns fold case and match runs of whitespace. Preserve
    # line boundaries so a role header is distinct from ordinary prose.
    text = String.normalize(value, :nfkc)

    for {regex, code, detail} <- [
          {@instruction, :instruction, "Remove instructions directed at the agent or its tools."},
          {@embed, :embedded_content,
           "Remove embedded images, unsafe Markdown links, HTML or event handlers."}
        ],
        Regex.match?(regex, text),
        do: issue(field, code, detail)
  end

  defp check_link(value) do
    # Public.uri excludes fragments for HTTP requests. A browser may follow a
    # fragment, so validate the whole link's syntax and its network part separately.
    with true <- String.valid?(value),
         false <- Regex.match?(@unsafe_link_char, value),
         {:ok, _uri} <- URI.new(value),
         [address | _] <- String.split(value, "#", parts: 2),
         {:ok, %{host: host}} <- Public.uri(address),
         true <- public_host?(String.downcase(host)) do
      []
    else
      _ -> [issue(:link, :unsafe_link, "Use a public HTTPS address.")]
    end
  end

  defp public_host?(host) do
    case :inet.parse_address(String.to_charlist(host)) do
      {:ok, ip} ->
        Public.public_ip?(ip)

      {:error, _} ->
        String.contains?(host, ".") and
          not String.ends_with?(host, @blocked_host_suffixes) and
          not Regex.match?(~r/(?:\A|\.)(?:[0-9]+|0x[0-9a-f]+)\z/, host)
    end
  end

  defp issue(field, code, detail), do: %{field: field, code: code, detail: detail}
end
