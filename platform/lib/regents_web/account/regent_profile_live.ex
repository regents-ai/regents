defmodule RegentsWeb.Account.RegentProfileLive do
  @moduledoc false
  use Phoenix.Component

  alias Regents.Account.PublicIdentity

  attr :regent, :map, default: nil
  attr :status, :atom, required: true

  def page(assigns) do
    ~H"""
    <section id="public-regent-profile" class="regent-profile-page">
      <div
        :if={@status == :error}
        class="regent-profile-status rg-panel rg-panel--surface rg-panel__body"
        role="alert"
      >
        This Regent profile is unavailable right now.
      </div>

      <article
        :if={@status == :ready}
        class="regent-profile-record rg-panel rg-panel--surface rg-panel__body"
      >
        <p class="regent-profile-kicker">Public Regent</p>
        <RegentsWeb.Components.Avatar.avatar
          src={@regent.avatar_url}
          name={@regent.display_name || @regent.slug}
          alt={"#{@regent.display_name || @regent.slug} avatar"}
          class="regent-profile-avatar"
          width={160}
          height={160}
          loading="eager"
        />
        <h1>{@regent.display_name || @regent.slug}</h1>
        <p class="regent-profile-slug">regents.sh/regents/{@regent.slug}</p>
        <p>{@regent.summary || "This Regent has not added a public summary yet."}</p>

        <dl>
          <div>
            <dt>Verified wallet</dt>
            <dd>
              <code title={@regent.verified_wallet_address}>
                {PublicIdentity.label(%{wallet_address: @regent.verified_wallet_address})}
              </code>
            </dd>
          </div>
          <div>
            <dt>Formation</dt>
            <dd>Regent formed</dd>
          </div>
        </dl>
      </article>
    </section>
    """
  end
end
