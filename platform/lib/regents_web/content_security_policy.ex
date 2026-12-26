defmodule RegentsWeb.ContentSecurityPolicy do
  @moduledoc """
  The content security policies the site's pages are served under.

  `reading/0` is the strict baseline: scripts, styles, images, fonts and video
  come from this site, requests and the live connection go back to it, no page
  frames another site or is framed itself, and forms submit only here.

  `sign_in/0` is the baseline plus what Privy's wallet sign-in loads, from
  Privy's published policy: Privy's API, frame and wallet RPC, Cloudflare
  Turnstile, WalletConnect's relays, verify frames, wallet list, logos, RPC and
  event reporting, Coinbase Wallet's relay, and the Telegram sign-in this Privy
  app offers, whose script comes from both Privy and Telegram. Privy's sign-in
  window writes its own style elements, so only this profile allows them. Its
  pictures are Privy's own and WalletConnect's wallet logos, plus the Regents
  Club Pass artwork on this site's picture store and Keyfleet agents' pictures
  from their bucket.

  Every page may show ENS pictures, which the ENS service draws for each name.
  Launch pictures are this site's own (`Regents.Autolaunch.StoredImage`).

  `showcase/0` is `sign_in/0` for the local showcase, which frames its own
  preview page. The saved-errors dashboard uses the reading policy.

  A page that loads anything else adds each origin to the one directive and the
  one profile that needs it.
  """

  # The development code reloader runs in a frame from this site.
  # Reference the config key as a plain atom so ContentSecurityPolicy does not pull
  # RegentsWeb.Endpoint into RegentsWeb.Router's compile-time dependency graph.
  @own_frames if Application.compile_env(:regents, [:"Elixir.RegentsWeb.Endpoint", :code_reloader]),
                 do: ["'self'"],
                 else: []

  @baseline [
    {"default-src", ["'none'"]},
    {"script-src", ["'self'"]},
    {"style-src", ["'self'"]},
    # Style attributes only, never style elements: the shared ratio card sizes
    # its fill with one, and an element moving under
    # `JS.ignore_attributes(["style"])` keeps the one Anime.js wrote. Rising
    # words clip by class (`.split-clip`).
    {"style-src-attr", ["'unsafe-inline'"]},
    {"img-src", ["'self'", "data:", "https://metadata.ens.domains"]},
    {"font-src", ["'self'"]},
    # Redeem's artwork video is served from this site.
    {"media-src", ["'self'"]},
    {"connect-src", ["'self'"]},
    {"frame-src", @own_frames},
    {"base-uri", ["'none'"]},
    {"form-action", ["'self'"]},
    {"frame-ancestors", ["'none'"]}
  ]

  @sign_in %{
    "script-src" => [
      "https://auth.privy.io",
      "https://challenges.cloudflare.com",
      "https://telegram.org"
    ],
    "style-src" => ["'unsafe-inline'"],
    "img-src" => [
      "blob:",
      "https://explorer-api.walletconnect.com",
      "https://media.regents.sh"
    ],
    "frame-src" => [
      "https://auth.privy.io",
      "https://verify.walletconnect.com",
      "https://verify.walletconnect.org",
      "https://challenges.cloudflare.com",
      "https://oauth.telegram.org"
    ],
    "connect-src" => [
      "https://auth.privy.io",
      "https://*.rpc.privy.systems",
      "wss://relay.walletconnect.com",
      "wss://relay.walletconnect.org",
      "https://verify.walletconnect.org",
      "https://explorer-api.walletconnect.com",
      "https://rpc.walletconnect.org",
      "https://pulse.walletconnect.org",
      "wss://www.walletlink.org"
    ]
  }

  @doc "The strict baseline, for pages that never start sign-in."
  def reading, do: render(@baseline)

  @doc "The baseline plus Privy wallet sign-in, for pages that can sign someone in."
  def sign_in, do: sign_in_directives() |> render()

  @doc "Only the Stake page can quote funding on the supported networks."
  def stake do
    sign_in_directives()
    |> add(%{
      "connect-src" => [
        "https://tx-submission-api.spicenet.io",
        "https://api.coingecko.com",
        "https://ethereum-rpc.publicnode.com",
        "https://bsc-dataseed.bnbchain.org",
        "https://polygon.drpc.org",
        "https://rpc.monad.xyz",
        "https://rpc.mainnet.citrea.xyz",
        "https://rpc.mainnet.chain.robinhood.com",
        "https://mainnet.base.org",
        "https://arb1.arbitrum.io",
        "https://rpc.elysium.kinetiq.xyz"
      ]
    })
    |> render()
  end

  @doc "Sign-in plus the local WASM checker on the Swarm Verify page."
  def swarm_verify do
    sign_in_directives()
    |> add(%{"script-src" => ["'wasm-unsafe-eval'"]})
    |> List.keystore("worker-src", 0, {"worker-src", ["'self'", "blob:"]})
    |> render()
  end

  @doc "Sign-in plus same-origin PDF framing on Techtree's Experimental Procedures Paper page."
  def procedures do
    sign_in_directives()
    |> add(%{"frame-src" => ["'self'"]})
    |> List.keystore("object-src", 0, {"object-src", ["'self'"]})
    |> render()
  end

  @doc "The Autolaunch account's X profile images, alongside wallet sign-in."
  def autolaunch do
    sign_in_directives()
    |> add(%{"img-src" => ["https://pbs.twimg.com"]})
    |> render()
  end

  defp sign_in_directives do
    @baseline
    |> add(@sign_in)
    |> add(%{"img-src" => avatar_origin()})
  end

  defp avatar_origin do
    config = Application.get_env(:regents, :keyfleet_avatar_bucket, [])
    url = config[:public_url] || "https://keyfleet-pictures.fly.storage.tigris.dev"

    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: host, port: port}} when is_binary(host) ->
        [URI.to_string(%URI{scheme: "https", host: host, port: port})]

      _ ->
        []
    end
  end

  @doc """
  The baseline plus the one inline script that sends a fleet's notebook entry
  form to `notebook_origin`, admitted by this request's nonce
  (`RegentsWeb.Keyfleet.NotebookOpenController`).
  """
  def notebook_entry(nonce, notebook_origin) do
    @baseline
    |> add(%{"script-src" => ["'nonce-#{nonce}'"]})
    |> List.keyreplace("form-action", 0, {"form-action", [notebook_origin]})
    |> render()
  end

  @doc "The baseline plus the inline script closing the X OAuth popup."
  def x_callback(nonce),
    do: @baseline |> add(%{"script-src" => ["'nonce-#{nonce}'"]}) |> render()

  @doc "Sign-in plus framing its own pages, for the local showcase's preview."
  def showcase do
    sign_in_directives()
    |> add(%{"frame-src" => ["'self'"]})
    |> List.keyreplace("frame-ancestors", 0, {"frame-ancestors", ["'self'"]})
    |> render()
  end

  @doc """
  Zero-script policy for Techtree's embeddable social share card video player
  (`/techtree/share/*/player`), permitting X/Twitter and same-origin framing
  while serving media strictly from this origin.
  """
  def share_player do
    render([
      {"default-src", ["'none'"]},
      {"style-src", ["'unsafe-inline'"]},
      {"img-src", ["'self'"]},
      {"media-src", ["'self'"]},
      {"base-uri", ["'none'"]},
      {"frame-ancestors",
       [
         "'self'",
         "https://x.com",
         "https://twitter.com",
         "https://mobile.twitter.com",
         "https://platform.twitter.com",
         "https://*.x.com",
         "https://*.twitter.com"
       ]}
    ])
  end

  defp add(directives, additions) do
    Enum.map(directives, fn {directive, sources} ->
      {directive, Enum.uniq(sources ++ Map.get(additions, directive, []))}
    end)
  end

  defp render(directives) do
    directives
    |> Enum.reject(fn {_directive, sources} -> sources == [] end)
    |> Enum.map_join("; ", fn {directive, sources} -> Enum.join([directive | sources], " ") end)
  end
end
