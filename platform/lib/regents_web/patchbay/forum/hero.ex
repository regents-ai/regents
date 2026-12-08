defmodule RegentsWeb.Patchbay.Forum.Hero do
  @moduledoc """
  The one form at the top of the home page. It sends what the person is
  trying to do, the site, up to five of the site's tools they picked and,
  under its details, what happened, the kind of post, tags and pictures.
  The words become a forum post: what they are trying to do is the post's
  title, the details its body, and the address they typed the exact page it
  was on.
  """

  alias Regents.Patchbay.Forum.Origin

  @max_title 160

  @type draft :: %{String.t() => String.t() | [String.t()]}

  @typedoc """
  Why a post was turned down, in words that say what to do. `field` names the
  form field the words belong under; a refusal that is about no one field has
  none.
  """
  @type problem :: %{required(:said) => String.t(), optional(:field) => atom()}

  @doc "The longest title a post takes, counted in characters."
  @spec max_title() :: pos_integer()
  def max_title, do: @max_title

  @doc "What to do about a title that is too long."
  @spec title_fix() :: String.t()
  def title_fix, do: "Use #{@max_title} characters or fewer. Put the rest in Steps."

  @doc """
  The form's fields as sent. Opened from a link instead, the site, a tool,
  what to ask about and tags can be filled in already.
  """
  @spec draft(term()) :: draft()
  def draft(%{} = params) do
    %{
      "goal" => text(params["goal"]),
      "site_url" => text(params["site_url"]),
      "tools" => names(params["tools"]),
      "details" => text(params["details"]),
      "thread_kind" => text(params["thread_kind"]),
      "topic_tags" => text(params["topic_tags"])
    }
  end

  def draft(_absent), do: draft(%{})

  @doc "Whether the link asks to open the question form, including prefilled questions."
  @spec requested?(map()) :: boolean()
  def requested?(params) do
    params["ask"] == "1" or is_binary(params["tool"]) or
      Enum.any?(
        ~w(goal title site_url page_url origin details body topic_tags tags),
        &(text(params[&1]) != "")
      )
  end

  @doc """
  The form opened from a link: `site_url`, `tool`, `goal`, `details` and
  `topic_tags` fill the form's fields (with `title`, `page_url`/`origin`,
  `body`, and `tags` accepted as aliases from validator/probe deep links).
  They narrow nothing, so a link can name a site with no questions yet; a
  link that also wants the questions under the form narrowed to that site
  sends `site` as well (`BoardHTML.ask_path/1`).
  """
  @spec prefilled(map()) :: draft()
  def prefilled(params) do
    draft(%{
      "goal" => first_present(params, ~w(goal title)),
      "site_url" => first_present(params, ~w(site_url page_url origin)),
      "details" => first_present(params, ~w(details body)),
      "tools" => List.wrap(params["tool"]),
      "topic_tags" => first_present(params, ~w(topic_tags tags tag))
    })
  end

  defp first_present(params, keys) do
    Enum.find_value(keys, "", fn key ->
      case text(params[key]) do
        "" -> nil
        value -> value
      end
    end)
  end

  @doc """
  The forum post the form's words make, in the fields a question is posted
  with, or why they cannot be one.
  """
  @spec thread(draft()) :: {:ok, map()} | {:error, problem()}
  def thread(draft) do
    if String.length(draft["goal"]) > @max_title do
      {:error, %{said: title_fix(), field: :goal}}
    else
      {:ok,
       %{
         "site" => draft["site_url"],
         "title" => draft["goal"],
         "body_markdown" => presence(draft["details"]),
         "tools" => draft["tools"],
         "page_url" => Origin.inner_page(draft["site_url"]),
         "topic_tags" => tags(draft["topic_tags"]),
         "thread_kind" => presence(draft["thread_kind"])
       }}
    end
  end

  @doc "Whether the optional details open with the form: any of them already holds something."
  @spec details?(draft()) :: boolean()
  def details?(draft), do: Enum.any?(~w(details thread_kind topic_tags), &(draft[&1] != ""))

  # Tags arrive as one comma-separated line and are split here, where the
  # form ends.
  defp tags(line),
    do: line |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

  defp presence(""), do: nil
  defp presence(value), do: value

  defp text(value) when is_binary(value), do: String.trim(value)
  defp text(_other), do: ""

  defp names(names) when is_list(names), do: for(name <- names, is_binary(name), do: name)
  defp names(_none), do: []
end
