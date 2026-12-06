defmodule RegentsWeb.Autolaunch.CreateDraft do
  @moduledoc false
  use Phoenix.Component
  require Logger

  import Phoenix.LiveView,
    only: [
      allow_upload: 3,
      connected?: 1,
      consume_uploaded_entry: 3,
      send_update: 2,
      start_async: 3
    ]

  import RegentsWeb.Autolaunch.Components.CreateForm, only: [fold: 1, signed_out_socials: 1]
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{ChainHead, ImageColor, LaunchLinks, Ticker}
  alias Regents.SharedReading
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, CreateForm}
  alias RegentsWeb.Live.Session

  @link_params ~w(telegram discord other_link_1 other_link_2 other_link_3)

  def link_params, do: @link_params
  def saved_value(src, f), do: Map.get(src, String.to_existing_atom(f)) || ""

  def merge_typed(s, params, root, keys),
    do:
      assign(s,
        draft_values: Map.merge(s.assigns.draft_values, Map.take(params[root] || %{}, keys))
      )

  def restore_event(%{assigns: %{status: :error}} = s, _, _), do: {:reply, %{taken: false}, s}
  def restore_event(s, values, f), do: {:reply, %{taken: true}, f.(s, values)}

  def handle_launch_review(socket, news, reload_fn) do
    socket = assign(socket, reviewing?: false, launched?: news == :launched)

    case human_actor(socket) do
      nil -> {:noreply, socket}
      actor -> {:noreply, socket |> reload_fn.(actor) |> assign_ticker_taken()}
    end
  end

  def apply_agent_draft(socket, reload_fn, assign_fn, after_fn \\ & &1) do
    actor = human_actor(socket)
    unsaved = Map.take(socket.assigns.draft_values, Map.keys(socket.assigns.draft_errors))

    case reload_fn.(actor) do
      {:ok, draft} ->
        s = assign_fn.(socket, draft, actor)

        {:noreply,
         s
         |> assign(draft_values: Map.merge(s.assigns.draft_values, unsaved))
         |> assign_ticker_taken()
         |> after_fn.()}

      {:error, _} ->
        {:noreply, socket}
    end
  end

  def keep_unsaved(socket, blank, params, extra_fn \\ & &1)

  def keep_unsaved(%{assigns: %{current_human_id: nil}} = s, blank, params, extra_fn) do
    fresh = draft_values(blank, params)
    vals = Map.reject(s.assigns.draft_values, fn {k, v} -> fresh[k] == v end)
    CreateForm.keep_draft(s, extra_fn.(vals))
  end

  def keep_unsaved(s, _, _, _), do: s

  def attach_image(save_fn, storage, s, actor, bytes, entry),
    do:
      save_fn.(
        s,
        actor,
        &storage.store_and_attach(&1, bytes, entry.client_type, entry.client_name, actor)
      )

  def update_image_color(s, same, same), do: s
  def update_image_color(s, _, img), do: assign(s, image_color: ImageColor.for_url(img))

  def reload_or_error(get_fn, actor, missing) do
    case get_fn.(actor) do
      {:ok, nil} -> {:error, missing}
      other -> other
    end
  end

  def human_actor(%{assigns: %{access_context: %{principal: {:human, %{id: id}}}}})
      when is_integer(id),
      do: %Human{human_account_id: id}

  def human_actor(_), do: nil

  def creator_connections(id) do
    creator = %{creator_human_account_id: id}

    AutolaunchHelpers.connections_for(
      creator,
      AutolaunchHelpers.creator_connections_for([creator])
    )
  end

  def refresh_linked_identities(socket, assign_fn) do
    if is_integer(socket.assigns.current_human_id) do
      send_update(RegentsWeb.Autolaunch.CreatorConnectionsComponent,
        id: "creator-connections",
        current_human_id: socket.assigns.current_human_id,
        session_lease: socket.assigns.session_lease
      )

      assign_fn.(socket)
    else
      socket
    end
  end

  def assign_ticker_taken(socket),
    do: assign(socket, ticker_taken?: Ticker.taken?(socket.assigns.draft_values["symbol"]))

  def allow_image_upload(socket, name, progress_fn) do
    allow_upload(socket, name,
      accept: ~w(.png .jpg .jpeg .webp),
      max_entries: 1,
      max_file_size: 2_097_152,
      auto_upload: true,
      progress: progress_fn
    )
  end

  def watch_launches_paused(socket, head_name, read_fn) do
    if connected?(socket) do
      SharedReading.subscribe(ChainHead.key(head_name))
      start_async(socket, :launches_paused, read_fn)
    else
      socket
    end
  end

  def current_or_new_draft(socket, actor, get_fn, create_fn) do
    case get_fn.(actor) do
      {:ok, nil} ->
        Session.transact(socket, fn -> found_or_new_draft(actor, get_fn, create_fn) end)

      read ->
        read
    end
  end

  def found_or_new_draft(actor, get_fn, create_fn) do
    case get_fn.(actor) do
      {:ok, nil} -> create_fn.(actor)
      read -> read
    end
  end

  def save_draft(socket, actor, get_fn, create_fn, write_fn),
    do:
      Session.transact(socket, fn ->
        with {:ok, d} <- found_or_new_draft(actor, get_fn, create_fn), do: write_fn.(d)
      end)

  def draft_values(draft, params) do
    Map.new(params, fn param ->
      value = Map.get(draft, String.to_existing_atom(param))

      {param,
       cond do
         is_nil(value) -> ""
         is_atom(value) -> Atom.to_string(value)
         true -> value
       end}
    end)
  end

  def saved_notice(%{assigns: %{current_human_id: nil}}, _), do: nil
  def saved_notice(_, msg), do: %{tone: :success, message: msg}
  def unsaved_notice(%{assigns: %{current_human_id: nil}}, _), do: nil

  def unsaved_notice(_, errors) when errors == %{},
    do: %{
      tone: :error,
      message: "That change could not be saved just now. Try again in a moment."
    }

  def unsaved_notice(_, _),
    do: %{tone: :error, message: "That change could not be saved. Check the marked field."}

  def restore_sections(socket, events, sections, values, save_fn) do
    Enum.reduce(events, {socket, %{}, %{}}, fn event, acc ->
      restore_section(acc, event, Map.take(values, Map.fetch!(sections, event)), save_fn)
    end)
  end

  defp restore_section(acc, _, section, _) when map_size(section) == 0, do: acc

  defp restore_section({sock, unsaved, errors}, event, section, save_fn) do
    case save_fn.(sock, event, section) do
      {:ok, sock} -> {sock, unsaved, errors}
      {:error, marked} -> {sock, Map.merge(unsaved, section), Map.merge(errors, marked)}
    end
  end

  def field_errors({:error, %Ash.Changeset{errors: errors}}, params),
    do: field_errors({:error, Ash.Error.to_error_class(errors)}, params)

  def field_errors({:error, %Ash.Error.Invalid{errors: errors}} = failure, params) do
    marked =
      for %{field: field} = error <- errors,
          to_string(field) in params,
          into: %{},
          do: {to_string(field), error_message(error)}

    if marked == %{}, do: unmarked(failure), else: marked
  end

  def field_errors({:error, :sign_in_unread}, _), do: %{}
  def field_errors(failure, _), do: unmarked(failure)

  defp unmarked(failure) do
    Logger.warning("launch draft could not be saved: #{inspect(failure)}")
    %{}
  end

  defp error_message(%Ash.Error.Changes.Required{}), do: "Fill this in."
  defp error_message(%{message: msg}), do: msg

  # Phoenix supplies the completed-upload temp path; never user-controlled.
  # sobelow_skip ["Traversal.FileModule"]
  def finish_image(entry, socket, attach_fn, on_saved) do
    with bytes when is_binary(bytes) <-
           consume_uploaded_entry(socket, entry, fn %{path: path} -> File.read(path) end),
         %Human{} = actor <- human_actor(socket),
         {:ok, stored} <- attach_fn.(socket, actor, bytes, entry) do
      {:noreply, on_saved.(socket, stored, actor)}
    else
      {:error, :image_changed} ->
        {:noreply,
         assign(socket,
           image_notice:
             "The saved image changed while this one was uploading. Your newer image was kept; choose again to replace it."
         )}

      {:error, :too_many_pixels} ->
        {:noreply,
         assign(socket,
           image_notice: "That picture is too big. Choose one no larger than 4096 by 4096 pixels."
         )}

      {:error, :sign_in_unread} ->
        {:noreply,
         assign(socket, image_notice: "That did not go through. Try again in a moment.")}

      {:error, ended} when ended in [:stale_authority, :session_lease_required] ->
        {:noreply, Session.lapse(socket)}

      _ ->
        {:noreply,
         assign(socket,
           image_notice: "That file is not a complete PNG, JPEG, or WebP image under 2 MB."
         )}
    end
  end

  def present(value, placeholder) do
    case String.trim(value) do
      "" -> placeholder
      trimmed -> trimmed
    end
  end

  attr :href, :string, required: true

  def draft_error_state(assigns) do
    ~H"""
    <div class="autolaunch-empty" role="alert">
      <h2>Your draft didn’t open</h2>
      <p>It could not be read just now. Nothing you saved is lost.</p>
      <a href={@href} class="rg-button rg-button--primary"><span class="rg-button__label">Try again</span></a>
    </div>
    """
  end

  attr :notice, :map, default: nil

  def draft_notice(assigns) do
    ~H"""
    <p
      :if={@notice}
      class={"create-page__notice create-page__notice--#{@notice.tone}"}
      role={if @notice.tone == :error, do: "alert", else: "status"}
    >
      {@notice.message}
    </p>
    """
  end

  attr :form_id, :string, required: true
  attr :prefix, :string, required: true
  attr :blur_event, :string, required: true
  attr :param, :string, required: true
  attr :label, :string, required: true
  attr :kind, :atom, default: :text
  attr :optional, :boolean, default: false
  attr :placeholder, :string, default: nil
  attr :hint, :string, default: nil
  attr :warning, :string, default: nil
  attr :value, :string, default: nil
  attr :error, :string, default: nil
  attr :attach_form, :boolean, default: false
  attr :motion_refusal, :boolean, default: false
  slot :inner_block

  def draft_field(assigns) do
    id = "#{assigns.form_id}-#{assigns.param}"

    described_by =
      [
        assigns.hint && "#{id}-hint",
        assigns.warning && "#{id}-warning",
        assigns.error && "#{id}-error"
      ]
      |> Enum.filter(&is_binary/1)
      |> Enum.join(" ")

    assigns =
      assign(assigns, id: id, described_by: if(described_by == "", do: nil, else: described_by))

    ~H"""
    <div class="rg-field create-field">
      <label for={@id}>
        {@label}<span :if={@optional} class="create-field__optional">optional</span>
      </label>
      <textarea
        :if={@kind == :long_text}
        id={@id}
        name={"#{@prefix}[#{@param}]"}
        form={@attach_form && @form_id}
        rows="3"
        placeholder={@placeholder}
        aria-invalid={@error && "true"}
        aria-describedby={@described_by}
        phx-debounce="150"
        phx-blur={@blur_event}
        phx-value-field={@param}
      >{@value}</textarea>
      <input
        :if={@kind == :text}
        type="text"
        id={@id}
        name={"#{@prefix}[#{@param}]"}
        form={@attach_form && @form_id}
        value={@value}
        placeholder={@placeholder}
        autocomplete="off"
        aria-invalid={@error && "true"}
        aria-describedby={@described_by}
        phx-debounce="150"
        phx-blur={@blur_event}
        phx-value-field={@param}
      />
      {render_slot(@inner_block)}
      <p :if={@hint} id={"#{@id}-hint"} class="create-page__hint">{@hint}</p>
      <p :if={@warning} id={"#{@id}-warning"} class="create-page__hint" role="status">{@warning}</p>
      <p
        :if={@error}
        id={"#{@id}-error"}
        class="autolaunch-draft-error"
        role="alert"
        phx-hook={@motion_refusal && "MotionRefusal"}
        data-refused={@motion_refusal}
      >
        {@error}
      </p>
    </div>
    """
  end

  attr :fold_prefix, :string, required: true
  attr :form_id, :string, required: true
  attr :prefix, :string, required: true
  attr :blur_event, :string, required: true
  attr :values, :map, required: true
  attr :errors, :map, required: true
  attr :links_given?, :boolean, required: true
  attr :description_placeholder, :string, default: nil
  attr :attach_form, :boolean, default: false
  attr :motion_refusal, :boolean, default: false

  def token_folds(assigns) do
    ~H"""
    <div class="create-page__folds">
      <.fold id={"#{@fold_prefix}-token-about"} icon="file-text" title="Description & website" open>
        <.draft_field
          form_id={@form_id}
          prefix={@prefix}
          blur_event={@blur_event}
          param="description"
          label="Description"
          kind={:long_text}
          placeholder={@description_placeholder}
          value={@values["description"]}
          error={@errors["description"]}
          attach_form={@attach_form}
          motion_refusal={@motion_refusal}
        />
        <.draft_field
          form_id={@form_id}
          prefix={@prefix}
          blur_event={@blur_event}
          param="website"
          label="Website"
          optional
          placeholder="https://"
          value={@values["website"]}
          error={@errors["website"]}
          attach_form={@attach_form}
          motion_refusal={@motion_refusal}
        />
      </.fold>
      <.fold id={"#{@fold_prefix}-token-links"} icon="link" title="Links" open={@links_given?}>
        <div class="create-page__pair">
          <.draft_field
            :for={
              {param, label, ph} <- [
                {"telegram", "Telegram", "https://t.me/yourgroup"},
                {"discord", "Discord", "https://discord.gg/invite"}
              ]
            }
            form_id={@form_id}
            prefix={@prefix}
            blur_event={@blur_event}
            param={param}
            label={label}
            optional
            placeholder={ph}
            value={@values[param]}
            error={@errors[param]}
            attach_form={@attach_form}
            motion_refusal={@motion_refusal}
          />
        </div>
        <.draft_field
          :for={param <- ~w(other_link_1 other_link_2 other_link_3)}
          form_id={@form_id}
          prefix={@prefix}
          blur_event={@blur_event}
          param={param}
          label="Other link"
          optional
          placeholder="https://"
          value={@values[param]}
          error={@errors[param]}
          attach_form={@attach_form}
          motion_refusal={@motion_refusal}
        />
      </.fold>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :current_human_id, :any, required: true
  attr :session_lease, :any, default: nil

  def socials_fold(assigns) do
    ~H"""
    <.fold id={@id} icon="user" title="Socials">
      <.live_component
        :if={@current_human_id}
        module={RegentsWeb.Autolaunch.CreatorConnectionsComponent}
        id="creator-connections"
        current_human_id={@current_human_id}
        session_lease={@session_lease}
        bare
        notify
      />
      <.signed_out_socials :if={!@current_human_id} />
    </.fold>
    """
  end

  @missing_labels %{
    name: "name",
    symbol: "ticker",
    description: "description",
    website: "a full https:// website",
    telegram: "a t.me Telegram link",
    discord: "a Discord invite link",
    other_link_1: "a full https:// link",
    other_link_2: "a full https:// link",
    other_link_3: "a full https:// link",
    image: "image",
    stock_address: "paired stock",
    treasury: "treasury"
  }

  def marked(errors, values) do
    links = Map.new(LaunchLinks.fields(), &{&1, values[Atom.to_string(&1)]})
    {symbol, website} = {values["symbol"], values["website"]}

    LaunchLinks.problems(links)
    |> Map.new(fn {field, hint} -> {Atom.to_string(field), hint} end)
    |> then(
      &if(symbol in [nil, ""] or Ticker.complete?(symbol),
        do: &1,
        else: Map.put(&1, "symbol", Ticker.hint())
      )
    )
    |> then(
      &if(website in [nil, ""] or LaunchLinks.web_link?(website),
        do: &1,
        else: Map.put(&1, "website", LaunchLinks.web_link_hint())
      )
    )
    |> Map.merge(errors)
  end

  def typed(draft, values, params) do
    typed = Map.new(params, &{String.to_existing_atom(&1), values[&1]})
    Map.merge(draft, %{typed | symbol: String.upcase(typed.symbol)})
  end

  def still_needed(fields) do
    case Enum.split(Enum.map(fields, &Map.fetch!(@missing_labels, &1)), -1) do
      {[], [only]} -> only
      {rest, [last]} -> Enum.join(rest, ", ") <> " and " <> last
    end
  end

  def finish_restore(socket, events, sections, values, save_fn, saved_msg) do
    {socket, unsaved, errors} = restore_sections(socket, events, sections, values, save_fn)

    socket
    |> assign(
      draft_values: Map.merge(socket.assigns.draft_values, unsaved),
      draft_errors: errors,
      draft_notice:
        if(unsaved == %{},
          do: saved_notice(socket, saved_msg),
          else: unsaved_notice(socket, errors)
        )
    )
    |> assign_ticker_taken()
  end
end
