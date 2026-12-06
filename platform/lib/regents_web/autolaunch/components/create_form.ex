defmodule RegentsWeb.Autolaunch.Components.CreateForm do
  @moduledoc false
  use RegentsWeb, :html
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [link_icon: 1]
  alias Regents.Autolaunch.StoredImage
  alias RegentsWeb.Autolaunch.Components.MarketCard

  @agent_labels %{
    name: "Name",
    symbol: "Ticker",
    description: "Description",
    website: "Website",
    telegram: "Telegram",
    discord: "Discord",
    other_link_1: "Link",
    other_link_2: "Link",
    other_link_3: "Link",
    image: "Picture",
    treasury: "Treasury address",
    treasury_path: "Treasury owner",
    chain: "Chain",
    stock_address: "Paired stock"
  }
  @treasury_paths %{
    safe: "A Safe",
    contract: "A smart contract account",
    eoa: "A private key (EOA)"
  }

  attr :id, :string, required: true
  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :open, :boolean, default: false
  slot :inner_block, required: true

  def fold(assigns) do
    ~H"""
    <details id={@id} class="create-fold" open={@open} phx-mounted={JS.ignore_attributes(["open"])}>
      <summary class="create-fold__head">
        <span class="create-fold__icon"><Regent.Icons.icon name={@icon} /></span>
        <span class="create-fold__title">{@title}</span>
        <Regent.Icons.icon name="chevron-down" class="create-fold__chevron" />
      </summary>
      <div class="create-fold__body">{render_slot(@inner_block)}</div>
    </details>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  slot :current, required: true
  slot :inner_block, required: true

  def menu(assigns) do
    ~H"""
    <div
      id={@id}
      class="create-menu"
      phx-hook="MotionPanels"
      phx-click-away={close_menu(@id)}
      phx-window-keydown={close_menu(@id)}
      phx-key="Escape"
    >
      <span id={"#{@id}-label"} class="create-page__label">{@label}</span>
      <button
        type="button"
        id={"#{@id}-button"}
        class="create-menu__button"
        aria-haspopup="true"
        aria-expanded="false"
        aria-controls={"#{@id}-list"}
        aria-labelledby={"#{@id}-label #{@id}-button"}
        phx-mounted={JS.ignore_attributes(["aria-expanded"])}
        phx-click={toggle_menu(@id)}
      >
        {render_slot(@current)}
        <Regent.Icons.icon name="chevron-down" class="create-menu__chevron" />
      </button>
      <div
        id={"#{@id}-list"}
        class="create-menu__list"
        hidden
        phx-hook=".CreateMenu"
        data-close={close_menu(@id)}
        data-button={"#{@id}-button"}
        {RegentsWeb.Motion.panel("menu", ["hidden"])}
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".CreateMenu">
      export default {
        mounted() {
          const container = this.el.closest(".create-menu")
          const button = document.getElementById(this.el.dataset.button)
          this.close = () => { if (!this.el.hidden) this.js().exec(this.el.dataset.close) }
          this.onPointerDown = e => { if (!this.el.hidden && container && !container.contains(e.target)) this.close() }
          this.onFocusOut = e => { if (!this.el.hidden && container && (!(e.relatedTarget instanceof Node) || !container.contains(e.relatedTarget))) this.close() }
          document.addEventListener("pointerdown", this.onPointerDown, true)
          container?.addEventListener("focusout", this.onFocusOut)
          this.el.addEventListener("click", e => { if (e.detail > 0 && e.target.closest("label")) this.close() })
          this.el.addEventListener("keydown", e => { if (e.key === "Enter" && e.target.type === "radio") { e.preventDefault(); this.close(); button?.focus() } })
        },
        destroyed() {
          document.removeEventListener("pointerdown", this.onPointerDown, true)
          this.el.closest(".create-menu")?.removeEventListener("focusout", this.onFocusOut)
        }
      }
    </script>
    """
  end

  def close_menu(js \\ %JS{}, id) do
    js
    |> JS.set_attribute({"hidden", "hidden"}, to: "##{id}-list")
    |> JS.set_attribute({"aria-expanded", "false"}, to: "##{id}-button")
  end

  defp toggle_menu(id) do
    JS.toggle_attribute({"hidden", "hidden"}, to: "##{id}-list")
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "##{id}-button")
    |> JS.focus_first(to: "##{id}-list")
  end

  def signed_out_socials(assigns) do
    ~H"""
    <ul class="connections__list">
      <.connection
        :for={{label, icon} <- [{"X", :x}, {"GitHub", :github}, {"ENS", :ens}]}
        label={label}
        icon={icon}
      >
        <:actions>
          <Regent.Primitives.button type="button" variant="secondary" data-account-target="sign-in">Sign in</Regent.Primitives.button>
        </:actions>
      </.connection>
    </ul>
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :symbol, :string, required: true
  attr :image, :string, default: nil
  attr :color, :string, default: nil
  attr :pair, :string, required: true
  attr :chain, :atom, required: true, values: [:base, :robinhood]
  attr :sold, :string, required: true
  attr :connections, :map, default: %{}
  attr :terms, :list, required: true

  slot :row, required: true do
    attr :label, :string, required: true
  end

  def summary_card(assigns) do
    assigns =
      assign(assigns,
        name: present(assigns.name, "Your token"),
        symbol: present(String.upcase(assigns.symbol), "TICKER"),
        creator: List.first(MarketCard.connection_list(assigns.connections))
      )

    ~H"""
    <article id={@id} class="create-card rg-panel rg-panel--surface">
      <div class="create-card__top">
        <span class="create-card__tile" style={@color && "--image-color: #{@color}"}>
          <img
            :if={@image not in [nil, ""]}
            src={StoredImage.sized(@image, 160)}
            alt=""
            width="56"
            height="56"
            decoding="async"
          />
          <span :if={@image in [nil, ""]} aria-hidden="true">{String.first(@name)}</span>
        </span>
        <div class="create-card__names">
          <strong>{@name}</strong>
          <span>{@symbol} / {@pair}</span>
          <span :if={@creator}>by {@creator.handle}</span>
        </div>
      </div>
      <span class="create-card__chain">
        <span class={"create-chain create-chain--#{@chain}"} aria-hidden="true"></span>
        {Regents.Autolaunch.LaunchChain.label(@chain)}
      </span>
      <div class="create-card__sold">
        <span class="create-card__meter" aria-hidden="true"><i style={"width: #{@sold}"}></i></span>
        <p><span>Auction</span><span>{@sold}</span></p>
      </div>
      <dl class="create-card__rows">
        <div :for={row <- @row}>
          <dt>{row.label}</dt><dd>{render_slot(row)}</dd>
        </div>
      </dl>
      <Regent.Primitives.disclosure
        id={"#{@id}-terms"}
        summary="Every term"
        class="create-card__terms"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <dl class="create-card__rows create-card__rows--terms">
          <div :for={{label, value} <- @terms}>
            <dt>{label}</dt><dd>{value}</dd>
          </div>
        </dl>
      </Regent.Primitives.disclosure>
    </article>
    """
  end

  defp present(value, placeholder) do
    case String.trim(value || "") do
      "" -> placeholder
      v -> v
    end
  end

  attr :current, :atom, required: true, values: [:memestock, :revstake]

  def launch_kind_choice(assigns) do
    ~H"""
    <nav class="launch-kind" aria-label="Launch type">
      <.link navigate={~p"/autolaunch/create"} aria-current={@current == :memestock && "page"}>Memestock</.link>
      <.link navigate={~p"/autolaunch/agent-business"} aria-current={@current == :revstake && "page"}>Revstake</.link>
    </nav>
    """
  end

  def keep_draft(socket, values),
    do: Phoenix.LiveView.push_event(socket, "keep_draft", %{values: values})

  attr :id, :string, required: true
  attr :key, :string, required: true
  attr :signed_in, :boolean, required: true

  def draft_carry_over(assigns) do
    ~H"""
    <div
      id={@id}
      hidden
      phx-hook=".DraftCarryOver"
      data-key={@key}
      data-signed-in={to_string(@signed_in)}
    >
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".DraftCarryOver">
      export default {
        mounted() {
          const key = this.el.dataset.key, signedIn = this.el.dataset.signedIn === "true"
          let values = null
          try { values = JSON.parse(sessionStorage.getItem(key) ?? "null") } catch { values = null }
          if (!signedIn) {
            this.handleEvent("keep_draft", ({values}) => {
              try {
                if (Object.keys(values).length === 0) sessionStorage.removeItem(key)
                else sessionStorage.setItem(key, JSON.stringify(values))
              } catch {}
            })
          }
          if (values && typeof values === "object" && Object.keys(values).length > 0) {
            this.pushEvent("restore_draft", {values}, ({taken}) => {
              if (!signedIn || !taken) return
              try { sessionStorage.removeItem(key) } catch {}
            })
          }
        }
      }
    </script>
    """
  end

  attr :upload, :map, default: nil
  attr :image, :string, default: ""
  attr :notice, :string, default: nil

  def image_upload(%{upload: nil} = assigns) do
    ~H"""
    <div class="image-upload">
      <span class="image-upload__label">Token image</span>
      <button type="button" class="image-upload__box" data-account-target="sign-in">
        <Regent.Icons.icon name="image-plus" class="image-upload__mark" />
        <span class="image-upload__text">
          <strong>Sign in to add an image</strong>
          <span class="image-upload__hint">PNG, JPEG or WebP, up to 2 MB</span>
          <span class="image-upload__hint">400x400 optimal</span>
        </span>
      </button>
    </div>
    """
  end

  def image_upload(assigns) do
    upload = assigns.upload

    assigns =
      assign(assigns,
        image: assigns.image || "",
        errors: upload_errors(upload) ++ Enum.flat_map(upload.entries, &upload_errors(upload, &1))
      )

    ~H"""
    <div class="image-upload">
      <span class="image-upload__label">Token image</span>
      <label class="image-upload__box" for={@upload.ref} phx-drop-target={@upload.ref}>
        <.live_img_preview
          :for={entry <- @upload.entries}
          entry={entry}
          class="image-upload__preview"
        />
        <img
          :if={@upload.entries == [] && @image != ""}
          src={StoredImage.sized(@image, 320)}
          alt="Saved token image"
          width="160"
          height="160"
          decoding="async"
          class="image-upload__preview"
        />
        <Regent.Icons.icon name="image-plus" class="image-upload__mark" />
        <span class="image-upload__text">
          <strong>{if @image == "", do: "Choose image", else: "Replace image"}</strong>
          <span :for={entry <- @upload.entries}>Uploading · {entry.progress}%</span>
          <span :if={@upload.entries == []} class="image-upload__hint">PNG, JPEG or WebP, up to 2 MB</span>
          <span :if={@upload.entries == []} class="image-upload__hint">400x400 optimal</span>
        </span>
        <.live_file_input upload={@upload} class="visually-hidden" />
      </label>
      <p :for={error <- @errors} class="autolaunch-draft-error" role="alert">{upload_error(error)}</p>
      <p :if={@notice} class="autolaunch-draft-error" role="alert">{@notice}</p>
    </div>
    """
  end

  defp upload_error(:too_large), do: "Choose an image no larger than 2 MB."
  defp upload_error(:not_accepted), do: "Choose a PNG, JPEG, or WebP image."
  defp upload_error(:too_many_files), do: "Choose one image."
  defp upload_error(_), do: "That image could not be uploaded."

  attr :draft, :map, required: true

  def agent_set_fields(assigns) do
    fields =
      case assigns.draft do
        %{agent_set_fields: fs} when is_list(fs) -> fs
        _ -> []
      end

    assigns = assign(assigns, fields: fields, labels: @agent_labels)

    ~H"""
    <section
      :if={@fields != []}
      id="agent-set-fields"
      class="agent-set"
      aria-labelledby="agent-set-title"
    >
      <h3 id="agent-set-title">Your agent filled these in</h3>
      <p>Check each one before you launch. Change any of them above and it is yours.</p>
      <dl>
        <div :for={field <- @fields}>
          <dt>{Map.fetch!(@labels, field)}</dt>
          <dd><.agent_field_value field={field} value={Map.get(@draft, field)} draft={@draft} /></dd>
        </div>
      </dl>
    </section>
    """
  end

  def agent_set_labels(fields) when is_list(fields),
    do: fields |> Enum.map(&Map.fetch!(@agent_labels, String.to_existing_atom(&1))) |> Enum.uniq()

  defp agent_field_value(%{field: :treasury, value: v} = assigns) when is_binary(v),
    do:
      if(v =~ ~r/\A0x[0-9a-fA-F]{40}\z/, do: agent_address(assigns), else: agent_written(assigns))

  defp agent_field_value(%{field: :stock_address, value: v, draft: %{chain: :base}} = assigns)
       when is_binary(v),
       do:
         if(v =~ ~r/\A0x[0-9a-fA-F]{40}\z/,
           do: agent_address(assigns),
           else: agent_written(assigns)
         )

  defp agent_field_value(assigns), do: agent_written(assigns)
  defp agent_written(assigns), do: ~H"{agent_shown(@field, @value)}"

  defp agent_address(assigns) do
    ~H"""
    <Regent.Primitives.address id={"agent-set-#{@field}"} address={@value} />
    """
  end

  defp agent_shown(:treasury_path, path), do: Map.fetch!(@treasury_paths, path)

  defp agent_shown(:chain, chain),
    do: if(chain == :robinhood, do: "Robinhood Chain", else: "Base")

  defp agent_shown(:image, _url), do: "Shown above"
  defp agent_shown(_, value) when value in [nil, ""], do: "Left empty"
  defp agent_shown(_, value), do: value

  attr :id, :string, required: true
  attr :x_identity, :map, default: nil
  attr :connections, :list, default: []
  slot :inner_block

  def x_connections(assigns) do
    by_role = Map.new(assigns.connections, &{&1.role, &1})

    assigns =
      assign(assigns,
        x_account: connected_account(assigns.x_identity) || connected_account(by_role[:profile]),
        company_x: connected_account(by_role[:company])
      )

    ~H"""
    <div id={@id} class="connections">
      <ul class="connections__list">
        <.connection
          id={"#{@id}-x"}
          label="X"
          icon={:x}
          avatar={@x_account && Map.get(@x_account, :avatar_url)}
          name={@x_account && (@x_account.display_name || "@#{@x_account.username}")}
          href={@x_account && "https://x.com/#{URI.encode_www_form(@x_account.username)}"}
          detail={@x_account && "@#{@x_account.username}"}
        >
          <:actions>
            <a
              href={~p"/account/connections"}
              target="_blank"
              rel="noopener noreferrer"
              class="rg-button rg-button--secondary"
            >
              <span class="rg-button__label">{if @x_account, do: "Manage", else: "Connect"}</span>
            </a>
          </:actions>
        </.connection>
        <.connection
          :if={@company_x}
          id={"#{@id}-company"}
          label="Company X"
          icon={:x}
          avatar={Map.get(@company_x, :avatar_url)}
          name={@company_x.display_name || "@#{@company_x.username}"}
          href={"https://x.com/#{URI.encode_www_form(@company_x.username)}"}
          detail={"@#{@company_x.username}"}
        />
        {render_slot(@inner_block)}
      </ul>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :icon, :atom, required: true, values: [:x, :github, :ens]
  attr :avatar, :string, default: nil
  attr :name, :string, default: nil
  attr :href, :string, default: nil
  attr :detail, :string, default: nil
  attr :rest, :global
  slot :actions
  slot :below

  def connection(assigns) do
    ~H"""
    <li class="connection" {@rest}>
      <span class="connection__mark">
        <img :if={@avatar} src={@avatar} alt="" width="40" height="40" referrerpolicy="no-referrer" />
        <.link_icon :if={!@avatar} kind={@icon} />
      </span>
      <span class="connection__text">
        <strong>{@label}</strong>
        <a :if={@name && @href} href={@href} target="_blank" rel="noreferrer">{@name}</a>
        <span :if={@name && !@href}>{@name}</span>
        <small :if={@name && @detail}>{@detail}</small>
        <small :if={!@name}>Optional · not connected</small>
      </span>
      <span class="connection__actions">{render_slot(@actions)}</span>
      {render_slot(@below)}
    </li>
    """
  end

  defp connected_account(%{verified_at: %DateTime{}, username: u} = c)
       when is_binary(u) and u != "",
       do: c

  defp connected_account(_), do: nil
end
