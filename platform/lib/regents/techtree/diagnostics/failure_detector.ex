defmodule Regents.Techtree.Diagnostics.FailureDetector do
  @moduledoc """
  AST-audited, side-effect-free Python failure detector persisted in
  `techtree_app.failure_detectors`.

  Every stored detector is checked at write time against forbidden imports and
  calls (no filesystem, network, subprocess, or dynamic execution primitives)
  and hash-bound via `source_sha256`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Diagnostics,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  alias Regents.Techtree.Billing.Intake

  @visibilities ~w(private public)
  @detector_kinds ~w(python_ast_audited regex_rule trace_rubric)

  @allowed_imports MapSet.new(~w(
    collections
    dataclasses
    datetime
    functools
    itertools
    json
    math
    re
    statistics
    string
    typing
  ))

  @forbidden_identifiers MapSet.new(~w(
    eval
    exec
    compile
    open
    __import__
    getattr
    setattr
    delattr
    globals
    locals
    vars
    dir
    breakpoint
    input
    memoryview
    type
    object
    super
    classmethod
    staticmethod
    property
    help
    exit
    quit
    copyright
    credits
    license
  ))

  @dunder_pattern ~r/\b__[A-Za-z0-9_]+__\b/

  postgres do
    table "failure_detectors"
    schema("techtree_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:visibility, "failure_detectors_visibility_check",
        check: "visibility IN ('private', 'public')",
        message: "must be private or public"
      )
    end
  end

  actions do
    defaults [:read]

    create :create do
      accept [
        :failure_card_id,
        :human_account_id,
        :visibility,
        :detector_slug,
        :leaf_code,
        :name,
        :description,
        :detector_kind,
        :source_code,
        :source_sha256,
        :precision_score,
        :recall_score,
        :f1_score,
        :verified_at
      ]

      change fn changeset, _context ->
        case Ash.Changeset.get_attribute(changeset, :source_code) do
          code when is_binary(code) and code != "" ->
            sha = :crypto.hash(:sha256, code) |> Base.encode16(case: :lower)
            Ash.Changeset.force_change_attribute(changeset, :source_sha256, sha)

          _ ->
            changeset
        end
      end
    end

    update :set_visibility do
      accept [:visibility]
      require_atomic? false
    end

    destroy :destroy do
      primary? true
    end

    read :public_list do
      filter expr(visibility == "public")
      prepare build(sort: [f1_score: :desc, inserted_at: :desc], limit: 200)
    end

    read :mine do
      filter expr(human_account_id == ^actor(:human_account_id))
      prepare build(sort: [inserted_at: :desc, id: :desc], limit: 200)
    end
  end

  policies do
    bypass actor_attribute_equals(:role, :system) do
      authorize_if always()
    end

    policy action(:public_list) do
      authorize_if always()
    end

    policy action(:mine) do
      authorize_if actor_attribute_equals(:role, :human)
    end

    policy action_type(:read) do
      authorize_if expr(visibility == "public")
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end

    policy action([:set_visibility, :destroy]) do
      forbid_unless actor_attribute_equals(:role, :human)
      authorize_if expr(human_account_id == ^actor(:human_account_id))
    end
  end

  validations do
    validate one_of(:visibility, @visibilities)
    validate one_of(:detector_kind, @detector_kinds)

    validate fn changeset, _context ->
      case Ash.Changeset.get_attribute(changeset, :source_code) do
        code when is_binary(code) -> validate_safe_detector_source(code)
        _ -> :ok
      end
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :failure_card_id, :uuid
    attribute :human_account_id, :integer

    attribute :visibility, :string,
      allow_nil?: false,
      default: "private",
      constraints: [max_length: 16]

    attribute :detector_slug, :string, allow_nil?: false, constraints: [max_length: 120]
    attribute :leaf_code, :string, allow_nil?: false, constraints: [max_length: 32]
    attribute :name, :string, allow_nil?: false, constraints: [max_length: 160]
    attribute :description, :string, allow_nil?: false, constraints: [max_length: 2_000]

    attribute :detector_kind, :string,
      allow_nil?: false,
      default: "python_ast_audited",
      constraints: [max_length: 32]

    attribute :source_code, :string, allow_nil?: false, constraints: [max_length: 32_768]
    attribute :source_sha256, :string, allow_nil?: false, constraints: [max_length: 64]
    attribute :precision_score, :float, allow_nil?: false, default: 0.0
    attribute :recall_score, :float, allow_nil?: false, default: 0.0
    attribute :f1_score, :float, allow_nil?: false, default: 0.0
    attribute :verified_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  code_interface do
    define :create_failure_detector, action: :create
    define :get_failure_detector, action: :read, get_by: [:id], not_found_error?: false
    define :list_public_failure_detectors, action: :public_list
    define :list_my_failure_detectors, action: :mine
    define :set_failure_detector_visibility, action: :set_visibility
    define :destroy_failure_detector, action: :destroy
  end

  @doc """
  Statically audits Python detector source against a strict stdlib import
  allowlist, forbidden runtime builtins/identifiers, dunder escapes, and live
  secrets. Strips Python comments and string literals before statement/token
  inspection so aliased calls (`f = open`) and multi-imports (`import re, os`)
  cannot slip past.
  """
  @spec validate_safe_detector_source(String.t()) :: :ok | {:error, keyword()}
  def validate_safe_detector_source(code) when is_binary(code) do
    cond do
      not String.valid?(code) ->
        {:error, field: :source_code, message: "must be valid UTF-8"}

      match?({:secret, _}, Intake.scan_for_secrets(code)) ->
        {:secret, label} = Intake.scan_for_secrets(code)
        {:error, field: :source_code, message: "cannot contain live secret material (#{label})"}

      true ->
        sanitized = strip_python_strings_and_comments(code)

        case audit_sanitized_python(sanitized) do
          :ok ->
            :ok

          {:error, reason} ->
            {:error, field: :source_code, message: "rejected by detector safety audit: #{reason}"}
        end
    end
  end

  defp audit_sanitized_python(sanitized) do
    with :ok <- check_dunders(sanitized),
         :ok <- check_imports(sanitized) do
      check_forbidden_identifiers(sanitized)
    end
  end

  defp check_dunders(sanitized) do
    if Regex.match?(@dunder_pattern, sanitized),
      do: {:error, "dunder attribute escape"},
      else: :ok
  end

  defp check_imports(sanitized) do
    sanitized
    |> String.replace("\\\n", " ")
    |> String.split(~r/[\r\n;]+/, trim: true)
    |> Enum.reduce_while(:ok, fn stmt, :ok ->
      case check_import_statement(String.trim(stmt)) do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  defp check_import_statement(stmt) do
    cond do
      Regex.match?(~r/^from\s+/, stmt) ->
        case Regex.run(~r/^from\s+([A-Za-z_][A-Za-z0-9_.]*)\s+import\b/, stmt) do
          [_, mod] -> check_allowed_module(mod)
          _ -> {:error, "relative or unparseable import statement"}
        end

      Regex.match?(~r/^import\s+/, stmt) ->
        rest = Regex.replace(~r/^import\s+/, stmt, "")

        rest
        |> String.split(",", trim: true)
        |> Enum.reduce_while(:ok, fn part, :ok ->
          case Regex.run(
                 ~r/^\s*([A-Za-z_][A-Za-z0-9_.]*)(?:\s+as\s+[A-Za-z_][A-Za-z0-9_]*)?\s*$/,
                 part
               ) do
            [_, mod] ->
              case check_allowed_module(mod) do
                :ok -> {:cont, :ok}
                err -> {:halt, err}
              end

            _ ->
              {:halt, {:error, "unparseable import clause"}}
          end
        end)

      Regex.match?(~r/\b(?:import|from)\b/, stmt) ->
        # Allow Python comprehension/exception syntax (`raise ... from ...`, `yield from`)
        # only when `import` is absent.
        if Regex.match?(~r/\bimport\b/, stmt),
          do: {:error, "inline or nested import statement"},
          else: :ok

      true ->
        :ok
    end
  end

  defp check_allowed_module(mod) do
    root = mod |> String.split(".") |> hd()

    if MapSet.member?(@allowed_imports, root) do
      :ok
    else
      {:error, "disallowed import (#{mod})"}
    end
  end

  defp check_forbidden_identifiers(sanitized) do
    case Regex.scan(~r/\b([A-Za-z_][A-Za-z0-9_]*)\b/, sanitized)
         |> Enum.find_value(fn [_, ident] ->
           if MapSet.member?(@forbidden_identifiers, ident), do: ident, else: nil
         end) do
      nil -> :ok
      ident -> {:error, "forbidden dynamic or I/O identifier (#{ident})"}
    end
  end

  defp strip_python_strings_and_comments(code) do
    do_strip(code, []) |> IO.iodata_to_binary()
  end

  defp do_strip(<<>>, acc), do: Enum.reverse(acc)
  defp do_strip(<<"#", rest::binary>>, acc), do: do_strip(skip_line(rest), ["\n" | acc])

  defp do_strip(<<"\"\"\"", rest::binary>>, acc),
    do: do_strip(skip_triple(rest, "\""), [" " | acc])

  defp do_strip(<<"'''", rest::binary>>, acc), do: do_strip(skip_triple(rest, "'"), [" " | acc])
  defp do_strip(<<"\"", rest::binary>>, acc), do: do_strip(skip_single(rest, ?"), [" " | acc])
  defp do_strip(<<"'", rest::binary>>, acc), do: do_strip(skip_single(rest, ?'), [" " | acc])
  defp do_strip(<<c::utf8, rest::binary>>, acc), do: do_strip(rest, [<<c::utf8>> | acc])

  defp skip_line(<<>>), do: <<>>
  defp skip_line(<<"\n", rest::binary>>), do: rest
  defp skip_line(<<_::utf8, rest::binary>>), do: skip_line(rest)

  defp skip_triple(<<>>, _q), do: <<>>
  defp skip_triple(<<"\\", _::utf8, rest::binary>>, q), do: skip_triple(rest, q)
  defp skip_triple(<<"\"\"\"", rest::binary>>, "\""), do: rest
  defp skip_triple(<<"'''", rest::binary>>, "'"), do: rest
  defp skip_triple(<<_::utf8, rest::binary>>, q), do: skip_triple(rest, q)

  defp skip_single(<<>>, _q), do: <<>>
  defp skip_single(<<"\\", _::utf8, rest::binary>>, q), do: skip_single(rest, q)
  defp skip_single(<<"\n", rest::binary>>, _q), do: rest
  defp skip_single(<<q::utf8, rest::binary>>, q), do: rest
  defp skip_single(<<_::utf8, rest::binary>>, q), do: skip_single(rest, q)
end
