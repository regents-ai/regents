defmodule Regents.Techtree.Projects.Manifest do
  @moduledoc """
  A package's `manifest.json`, written by the factory that ran it. Skills
  packages with binary outcomes use `uplift-package/1`. Continuous Skills,
  Evals, Environments, Models and Forecasting use `uplift-package/2` with a verdict, report and
  service-specific files (`rerun/test.json`, wheels, Harbor tasks, or PEFT LoRA
  adapters plus SFT/RL plans and optional `serve/` deployment scripts).

  It is checked strictly before anything is kept. Every object has exactly its
  keys, each named once; every value has its type; every count is a whole
  number from 0 to 1,000,000; every list holds at most 2,000 items; each
  solved count is at most its attempts, and each case's at most its repeats;
  every Skill candidate is original, rewrite, skillopt or colab. `files` names every
  other file in the package once, in path order, inside its service's layout.
  `Regents.Techtree.Projects.Package` checks the files themselves against it.
  """

  @most 1_000_000
  @most_items 2_000
  # Keep the JSON integer token bound used by the existing package format.
  @integer_limit Application.compile_env(:jason, :decoding_integer_digit_limit, 1024)
  # 128 MiB per file so 4B–8B LoRA adapter safetensors fit cleanly.
  @most_file_bytes 134_217_728
  @candidates ["original", "rewrite", "skillopt", "colab", "gepa_pareto", "bounded_patch_loo"]
  @folders ["original/", "selected/", "cases/final/", "env/initial/", "env/final/", "rerun/"]
  @required_files ["report.md", "rerun/README.md"]
  @service_files @required_files ++ ["rerun/test.json"]
  @service_folders %{
    "forecasting" => ["data/", "model/", "plan/", "rerun/", "serve/"],
    "skills" => @folders,
    "evals" => ["eval/", "rerun/"],
    "environments" => ["tasks/", "rerun/"],
    "models" => ["adapter/", "plan/", "cases/held-out/", "rerun/", "serve/"],
    "model_climb" => [
      "adapter/",
      "artifact/",
      "cases/",
      "data/",
      "eval/",
      "model/",
      "plan/",
      "proof/",
      "rerun/",
      "serve/"
    ]
  }
  @service_verdicts %{
    "forecasting" => ["improved", "inconclusive", "not_improved"],
    "skills" => ["improved", "inconclusive", "not_improved"],
    "evals" => ["pass_bar_met", "pass_bar_not_met"],
    "environments" => ["completed", "insufficient_tasks"],
    "models" => ["improved", "inconclusive", "not_improved"],
    "model_climb" => ["improved", "inconclusive", "not_improved"]
  }
  @model_adapter_files ~w(adapter/adapter_config.json adapter/adapter_model.safetensors)

  @count {:whole, 0, @most}
  @positive {:whole, 1, @most}
  @file_list {:list,
              {:object,
               [
                 {"path", :path},
                 {"sha256", :sha256},
                 {"size_bytes", {:whole, 0, @most_file_bytes}}
               ]}}
  @candidate {:object,
              [
                {"candidate", {:one_of, @candidates}},
                {"solved", @count},
                {"attempts", @count},
                {"refused", :boolean},
                {"selected", :boolean}
              ]}

  @shape {:object,
          [
            {"schema", {:one_of, ["uplift-package/1"]}},
            {"line", {:one_of, ["skills"]}},
            {"title", {:name, 200}},
            {"job_id", :uuid},
            {"created_at", :utc_time},
            {"success", {:text, 2_000}},
            {"verdict", {:one_of, ["improved", "inconclusive", "not_improved"]}},
            {"summary",
             {:object,
              [
                {"repeats", @positive},
                {"final_cases", @positive},
                {"original", {:object, [{"solved", @count}, {"attempts", @positive}]}},
                {"selected",
                 {:object,
                  [
                    {"candidate", {:one_of, @candidates}},
                    {"solved", @count},
                    {"attempts", @positive}
                  ]}},
                {"difference", {:whole, -@most, @most}},
                {"p_value", {:nullable, :share}},
                {"pass_bar", :share},
                {"pass_bar_met", :boolean},
                {"regressions", @count},
                {"attempts", @count},
                {"retries", @count}
              ]}},
            {"selection", {:list, @candidate}},
            {"cases",
             {:list,
              {:object,
               [
                 {"id", {:name, 200}},
                 {"original_solved", @count},
                 {"selected_solved", @count},
                 {"repeats", @positive}
               ]}}},
            {"setup",
             {:object,
              [
                {"model", {:name, 200}},
                {"tools",
                 {:list,
                  {:object,
                   [{"name", {:name, 100}}, {"maker", {:name, 100}}, {"version", {:name, 100}}]}}},
                {"limits", :limits},
                {"split",
                 {:object,
                  [
                    {"working", @count},
                    {"selection", @count},
                    {"final", @positive},
                    {"digest", :sha256}
                  ]}}
              ]}},
            {"files", @file_list}
          ]}

  @uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/

  @service_shape [
    {"schema", {:one_of, ["uplift-package/2"]}},
    {"line", {:one_of, Map.keys(@service_folders)}},
    {"title", {:name, 200}},
    {"job_id", :uuid},
    {"created_at", :utc_time},
    {"success", {:text, 2_000}},
    {"files", @file_list}
  ]

  @doc "The manifest as a map with string keys, or what is wrong with it."
  @spec parse(binary()) :: {:ok, map()} | {:error, String.t()}
  def parse(json) do
    with {:ok, manifest} <- decode_unique(json, "manifest.json"),
         :ok <- check(manifest, shape(manifest), []),
         :ok <- within_attempts(manifest),
         :ok <- files_in_layout(manifest) do
      {:ok, manifest}
    end
  end

  defp shape(%{"schema" => "uplift-package/2", "line" => line})
       when is_map_key(@service_verdicts, line) do
    {:object, @service_shape ++ [{"verdict", {:one_of, @service_verdicts[line]}}]}
  end

  defp shape(_), do: @shape

  @doc "A checked manifest's service line, as a project keeps it."
  @spec line(map()) ::
          :skills | :evals | :environments | :models | :forecasting | :model_climb
  def line(%{"line" => "skills"}), do: :skills
  def line(%{"line" => "evals"}), do: :evals
  def line(%{"line" => "environments"}), do: :environments
  def line(%{"line" => "forecasting"}), do: :forecasting
  def line(%{"line" => "models"}), do: :models
  def line(%{"line" => "model_climb"}), do: :model_climb

  @doc "A checked manifest's verdict, as a project keeps it."
  @spec verdict(map()) ::
          :improved
          | :inconclusive
          | :not_improved
          | :pass_bar_met
          | :pass_bar_not_met
          | :completed
          | :insufficient_tasks
  def verdict(%{"verdict" => "improved"}), do: :improved
  def verdict(%{"verdict" => "inconclusive"}), do: :inconclusive
  def verdict(%{"verdict" => "not_improved"}), do: :not_improved
  def verdict(%{"verdict" => "pass_bar_met"}), do: :pass_bar_met
  def verdict(%{"verdict" => "pass_bar_not_met"}), do: :pass_bar_not_met
  def verdict(%{"verdict" => "completed"}), do: :completed
  def verdict(%{"verdict" => "insufficient_tasks"}), do: :insufficient_tasks

  @doc false
  def decode_unique(json, filename) do
    decoders = [
      integer: &json_integer/1,
      array_push: &push_item/2,
      array_finish: &finish_array/2,
      object_start: fn _parent -> %{} end,
      object_push: &put_unique/3,
      object_finish: fn object, parent -> {object, parent} end
    ]

    case JSON.decode(IO.iodata_to_binary(json), nil, decoders) do
      {{:duplicate, key}, nil, ""} -> {:error, "#{filename} names #{key} twice in one object."}
      {decoded, nil, ""} -> {:ok, decoded}
      _invalid -> {:error, "#{filename} isn't valid JSON."}
    end
  catch
    :integer_too_large -> {:error, "#{filename} isn't valid JSON."}
  end

  # Carry the first duplicate through its enclosing containers so malformed JSON
  # still gets a syntax error, even when it also contains a repeated key.
  defp put_unique(_key, _value, {:duplicate, _} = error), do: error
  defp put_unique(key, _value, map) when is_map_key(map, key), do: {:duplicate, key}
  defp put_unique(_key, {:duplicate, _} = error, _map), do: error
  defp put_unique(key, value, map), do: Map.put(map, key, value)

  defp push_item(_value, {:duplicate, _} = error), do: error
  defp push_item({:duplicate, _} = error, _items), do: error
  defp push_item(value, items), do: [value | items]

  defp finish_array({:duplicate, _} = error, parent), do: {error, parent}
  defp finish_array(items, parent), do: {:lists.reverse(items), parent}

  defp json_integer(token) when byte_size(token) <= @integer_limit, do: String.to_integer(token)
  defp json_integer(_token), do: throw(:integer_too_large)

  defp check(files, @file_list, at) when is_list(files) and length(files) <= @most_items,
    do: check_files(files, at, 0)

  defp check(value, {:object, fields}, at) when is_map(value) do
    keys = Enum.map(fields, &elem(&1, 0))

    cond do
      extra = value |> Map.keys() |> Enum.sort() |> Enum.find(&(&1 not in keys)) ->
        {:error, "In manifest.json, #{place(at ++ [extra])} isn't part of the format."}

      missing = Enum.find(keys, &(not Map.has_key?(value, &1))) ->
        {:error, "In manifest.json, #{place(at ++ [missing])} is missing."}

      true ->
        each(fields, fn {key, shape} -> check(Map.fetch!(value, key), shape, at ++ [key]) end)
    end
  end

  defp check(value, {:list, shape}, at) when is_list(value) and length(value) <= @most_items do
    value
    |> Enum.with_index()
    |> each(fn {item, index} -> check(item, shape, at ++ [index]) end)
  end

  defp check(value, {:nullable, _shape}, _at) when is_nil(value), do: :ok
  defp check(value, {:nullable, shape}, at), do: check(value, shape, at)

  defp check(value, {:whole, least, most}, _at)
       when is_integer(value) and value >= least and value <= most,
       do: :ok

  defp check(value, :share, _at) when is_number(value) and value >= 0 and value <= 1, do: :ok
  defp check(value, :boolean, _at) when is_boolean(value), do: :ok

  defp check(value, {:one_of, values}, at) when is_binary(value),
    do: if(value in values, do: :ok, else: wrong(at, {:one_of, values}))

  defp check(value, {:name, most}, at) when is_binary(value),
    do: text(value, most, RegentFormat.Name.pattern(), at, {:name, most})

  defp check(value, {:text, most}, at) when is_binary(value),
    do: text(value, most, RegentFormat.Text.pattern(), at, {:text, most})

  defp check(value, :uuid, at) when is_binary(value), do: matches(value, @uuid, at, :uuid)

  defp check(value, :sha256, at) when is_binary(value),
    do: if(sha256?(value), do: :ok, else: wrong(at, :sha256))

  defp check(value, :utc_time, at) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, _time, 0} -> :ok
      _other -> wrong(at, :utc_time)
    end
  end

  defp check(value, :path, at) when is_binary(value) do
    if path?(value), do: :ok, else: wrong(at, :path)
  end

  defp check(value, :limits, at) when is_map(value) and map_size(value) <= 100 do
    value
    |> Enum.sort()
    |> each(fn {key, setting} ->
      with :ok <- check(key, {:name, 100}, at ++ [key]) do
        limit(setting, at ++ [key])
      end
    end)
  end

  defp check(_value, shape, at), do: wrong(at, shape)

  defp limit(setting, _at) when is_number(setting), do: :ok
  defp limit(setting, at) when is_binary(setting), do: check(setting, {:name, 200}, at)
  defp limit(_setting, at), do: wrong(at, :limit)

  defp text(value, most, pattern, at, shape) do
    if value != "" and String.length(value) <= most and Regex.match?(pattern, value),
      do: :ok,
      else: wrong(at, shape)
  end

  defp matches(value, pattern, at, shape),
    do: if(Regex.match?(pattern, value), do: :ok, else: wrong(at, shape))

  defp check_files([], _at, _index), do: :ok

  defp check_files(
         [%{"path" => path, "sha256" => sha, "size_bytes" => size} = file | rest],
         at,
         index
       )
       when map_size(file) == 3 and is_binary(path) and is_binary(sha) and
              is_integer(size) and size >= 0 and size <= @most_file_bytes do
    cond do
      not path?(path) -> wrong(at ++ [index, "path"], :path)
      not sha256?(sha) -> wrong(at ++ [index, "sha256"], :sha256)
      true -> check_files(rest, at, index + 1)
    end
  end

  defp check_files([file | rest], at, index) do
    # Use the field definitions for precise errors on malformed entries.
    {:list, file_shape} = @file_list

    with :ok <- check(file, file_shape, at ++ [index]) do
      check_files(rest, at, index + 1)
    end
  end

  defp sha256?(value), do: byte_size(value) == 64 and lower_hex?(value)
  defguardp is_lower_hex(c) when c in ?0..?9 or c in ?a..?f

  defp lower_hex?(<<a, b, c, d, rest::binary>>)
       when is_lower_hex(a) and is_lower_hex(b) and is_lower_hex(c) and is_lower_hex(d),
       do: lower_hex?(rest)

  defp lower_hex?(<<>>), do: true
  defp lower_hex?(_), do: false

  # Printable ASCII needs only the segment checks. For Unicode paths the shared
  # name rule also checks hidden characters and contextual joiners.
  defp path?(path) when byte_size(path) <= 255 do
    case scan_segment(path, :ascii) do
      :ascii -> true
      :unicode -> Regex.match?(RegentFormat.Name.pattern(), path)
      :invalid -> false
    end
  end

  defp path?(_path), do: false

  defp scan_segment(path, _) when path in ["", ".", ".."], do: :invalid
  defp scan_segment("/" <> _, _), do: :invalid
  defp scan_segment("./" <> _, _), do: :invalid
  defp scan_segment("../" <> _, _), do: :invalid
  defp scan_segment(path, encoding), do: scan_name(path, encoding)

  defp scan_name(<<>>, encoding), do: encoding
  defp scan_name("/" <> rest, encoding), do: scan_segment(rest, encoding)
  defp scan_name("\\" <> _, _), do: :invalid
  defp scan_name(<<c, rest::binary>>, encoding) when c in 32..126, do: scan_name(rest, encoding)
  defp scan_name(<<c, rest::binary>>, _) when c >= 128, do: scan_name(rest, :unicode)
  defp scan_name(_path, _encoding), do: :invalid

  defp within_attempts(%{"schema" => "uplift-package/2"}), do: :ok

  defp within_attempts(manifest) do
    summary = manifest["summary"]

    counts =
      [
        {["summary", "original"], summary["original"]},
        {["summary", "selected"], summary["selected"]}
      ] ++ Enum.with_index(manifest["selection"], &{["selection", &2], &1})

    with :ok <- each(counts, &solved_within_attempts/1) do
      manifest["cases"]
      |> Enum.with_index(&{["cases", &2], &1})
      |> each(&solved_within_repeats/1)
    end
  end

  defp solved_within_attempts({at, %{"solved" => solved, "attempts" => attempts}}) do
    if solved <= attempts,
      do: :ok,
      else: {:error, "In manifest.json, #{place(at)} solved more than its attempts."}
  end

  defp solved_within_repeats({at, item}) do
    if max(item["original_solved"], item["selected_solved"]) <= item["repeats"],
      do: :ok,
      else: {:error, "In manifest.json, #{place(at)} solved more than its repeats."}
  end

  defp files_in_layout(%{
         "schema" => schema,
         "line" => line,
         "files" => files,
         "verdict" => verdict
       }) do
    paths = Enum.map(files, fn %{"path" => path} -> path end)
    required = required_files(schema, line, verdict, paths)

    cond do
      not ordered?(paths) ->
        {:error, "In manifest.json, files must be in path order, each path once."}

      outside = Enum.find(paths, &(not in_layout?(line, &1))) ->
        {:error,
         "In manifest.json, files lists #{outside}, which is outside the package's layout."}

      missing = Enum.find(required, &(&1 not in paths)) ->
        {:error, "In manifest.json, files doesn't list #{missing}."}

      true ->
        service_files(line, verdict, paths)
    end
  end

  defp ordered?([left | [right | _] = rest]) when left < right, do: ordered?(rest)
  defp ordered?([_, _ | _]), do: false
  defp ordered?(_), do: true

  defp in_layout?(_line, "report.md"), do: true
  defp in_layout?(_line, "ADOPTION.md"), do: true
  defp in_layout?(line, "SKILL.md.patch") when line in ["skills", "evals"], do: true
  defp in_layout?("model_climb", "proof.model-climb.v1alpha1.json"), do: true

  # Never allow working/selection splits or raw ingested traces to leak inside coupled env snapshots.
  defp in_layout?("skills", "env/initial/working/" <> _rest), do: false
  defp in_layout?("skills", "env/initial/selection/" <> _rest), do: false
  defp in_layout?("skills", "env/initial/ingested_traces" <> _rest), do: false
  defp in_layout?("skills", "env/final/working/" <> _rest), do: false
  defp in_layout?("skills", "env/final/selection/" <> _rest), do: false
  defp in_layout?("skills", "env/final/ingested_traces" <> _rest), do: false

  for {line, folders} <- @service_folders, folder <- folders do
    defp in_layout?(unquote(line), unquote(folder) <> _rest), do: true
  end

  defp in_layout?(_line, _path), do: false

  defp required_files("uplift-package/1", "skills", _verdict, _paths), do: @required_files

  defp required_files(_, "models", verdict, paths) do
    if baseline_retention_candidate?(verdict, paths) do
      @service_files
    else
      @service_files ++ @model_adapter_files
    end
  end

  defp required_files(_, _, _verdict, _paths), do: @service_files

  defp baseline_retention_candidate?(verdict, paths) do
    verdict in ["not_improved", "inconclusive"] and
      ("rerun/specialization_verification.json" in paths or "rerun/test.json" in paths)
  end

  defp service_files("forecasting", _verdict, paths), do: need_files(paths, "data/")

  defp service_files("evals", _verdict, paths) do
    has_wheel? =
      Enum.count(paths, &(String.starts_with?(&1, "eval/") and String.ends_with?(&1, ".whl"))) ==
        1

    has_agent_bench? =
      "eval/judgment.json" in paths and "eval/remediation/HARDENED_RULES.md" in paths

    has_trace_autofa? =
      "eval/autofa/summary.json" in paths and
        "eval/autofa/taxonomy.json" in paths and
        "eval/autofa/cheating_preflight.json" in paths and
        "eval/autofa/uplift_routing.json" in paths

    if has_wheel? or has_agent_bench? or has_trace_autofa?,
      do: :ok,
      else:
        {:error,
         "In manifest.json, files must list one evaluation wheel, Personal Agent Setup Judgment (eval/judgment.json), or Trace Failure Analysis (eval/autofa/summary.json)."}
  end

  defp service_files("environments", "completed", paths),
    do: need_files(paths, "tasks/")

  defp service_files("models", verdict, paths) do
    has_sft = "plan/sft.toml" in paths and "plan/dataset/train.jsonl" in paths
    has_rl = "plan/rl.toml" in paths

    with :ok <- need_files(paths, "cases/held-out/") do
      if has_sft or has_rl or baseline_retention_candidate?(verdict, paths) do
        :ok
      else
        {:error,
         "In manifest.json, files must list plan/rl.toml or both plan/sft.toml and plan/dataset/train.jsonl."}
      end
    end
  end

  defp service_files("model_climb", _verdict, paths) do
    if Enum.any?(
         [
           "proof.model-climb.v1alpha1.json",
           "proof/proof.model-climb.v1alpha1.json",
           "rerun/proof.model-climb.v1alpha1.json"
         ],
         &(&1 in paths)
       ) do
      :ok
    else
      {:error, "In manifest.json, files must list proof.model-climb.v1alpha1.json."}
    end
  end

  defp service_files(_, _verdict, _paths), do: :ok

  defp need_files(paths, folder) do
    if Enum.any?(paths, &String.starts_with?(&1, folder)),
      do: :ok,
      else: {:error, "In manifest.json, files doesn't list any file under #{folder}."}
  end

  defp each(items, check) do
    Enum.reduce_while(items, :ok, fn item, :ok ->
      case check.(item) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp wrong(at, shape),
    do: {:error, "In manifest.json, #{place(at)} should be #{expected(shape)}."}

  defp expected({:object, fields}),
    do: "an object with " <> Enum.map_join(fields, ", ", &elem(&1, 0))

  defp expected({:list, _shape}), do: "a list of at most 2,000 items"
  defp expected({:nullable, shape}), do: expected(shape) <> ", or null"

  defp expected({:whole, least, most}),
    do: "a whole number from #{delimited(least)} to #{delimited(most)}"

  defp expected(:share), do: "a number from 0 to 1"
  defp expected(:boolean), do: "true or false"
  defp expected({:one_of, [value]}), do: ~s("#{value}")
  defp expected({:one_of, values}), do: "one of " <> Enum.map_join(values, ", ", &~s("#{&1}"))

  defp expected({kind, most}) when kind in [:name, :text],
    do: "text of 1 to #{delimited(most)} characters, with no hidden characters"

  defp expected(:uuid), do: "a lowercase UUID"
  defp expected(:sha256), do: "a sha256 in 64 lowercase hex digits"
  defp expected(:utc_time), do: "an ISO 8601 time in UTC"
  defp expected(:path), do: "a path inside the package, such as original/SKILL.md"
  defp expected(:limits), do: "an object of at most 100 settings"
  defp expected(:limit), do: "text or a number"

  defp delimited(number), do: RegentFormat.add_delimiters(Integer.to_string(number))

  defp place([]), do: "the file"

  defp place(at) do
    Enum.reduce(at, "", fn
      index, place when is_integer(index) -> place <> "[#{index}]"
      key, "" -> key
      key, place -> place <> "." <> key
    end)
  end
end
