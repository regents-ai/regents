defmodule RegentsWeb.Components.CloakBrandLogos do
  @moduledoc """
  Shared official brand logo marks for Regents Cloak integrations across `/cloak`
  and `/docs/cloak/*` (plus Techtree docs).

  Every official asset in `priv/static/images/cloak/logos/` is served as a
  compact SVG or 256px PNG. Monochrome and theme-sensitive marks ship explicit
  light/dark pairs toggled by `:root[data-theme]` (with OS fallback when no
  explicit theme attribute is set) so manual theme switching never produces
  invisible marks.
  """

  use RegentsWeb, :html

  @logo_files ~w(
    antseed-dark.svg
    antseed-light.svg
    arkhai.svg
    aztec.svg
    bio.png
    blackthorn.png
    boundless-dark.svg
    boundless-light.svg
    chutes-dark.svg
    chutes-light.svg
    darkbloom.svg
    dolphin.png
    engy.svg
    imd.svg
    malibu.png
    molecule-dark.svg
    molecule-light.svg
    nanocode.png
    near-ai.svg
    opengradient-dark.svg
    opengradient-light.svg
    openrouter.svg
    orbio.png
    pearl-dark.svg
    pearl-light.svg
    phala.svg
    poidh.png
    prime-dark.svg
    prime-light.svg
    privacy-pools-dark.svg
    privacy-pools-light.svg
    railgun.png
    seal.png
    surplus.png
    tacit-dark.svg
    tacit-light.svg
    taskmarket.svg
    techtree.svg
    venice.png
    yukon.png
    visa.png
    zcash.svg
    zkapi-dark.svg
    zkapi-light.svg
  )

  @brand_specs %{
    "visa" => %{
      kind: :single,
      file: "visa.png",
      surface: :full,
      label: "Visa CLI"
    },
    "dolphin" => %{
      kind: :single,
      file: "dolphin.png",
      surface: :full,
      label: "Dolphin"
    },
    "blackthorn" => %{
      kind: :single,
      file: "blackthorn.png",
      surface: :full,
      label: "Blackthorn"
    },
    "darkbloom" => %{
      kind: :single,
      file: "darkbloom.svg",
      surface: :adaptive,
      label: "Darkbloom"
    },
    "antseed" => %{
      kind: :dual,
      light: "antseed-light.svg",
      dark: "antseed-dark.svg",
      surface: :adaptive,
      label: "Antseed"
    },
    "malibu" => %{
      kind: :single,
      file: "malibu.png",
      surface: :full,
      label: "Malibu"
    },
    "taskmarket" => %{
      kind: :single,
      file: "taskmarket.svg",
      surface: :full,
      label: "Taskmarket"
    },
    "poidh" => %{
      kind: :single,
      file: "poidh.png",
      surface: :full,
      label: "POIDH"
    },
    "arkhai" => %{
      kind: :single,
      file: "arkhai.svg",
      surface: :dark,
      label: "Arkhai"
    },
    "yukon" => %{
      kind: :single,
      file: "yukon.png",
      surface: :full,
      label: "Yukon"
    },
    "bio" => %{
      kind: :single,
      file: "bio.png",
      surface: :full,
      label: "Bio Protocol"
    },
    "molecule" => %{
      kind: :dual,
      light: "molecule-light.svg",
      dark: "molecule-dark.svg",
      surface: :adaptive,
      label: "Molecule"
    },
    "imd" => %{
      kind: :single,
      file: "imd.svg",
      surface: :full,
      label: "IMD"
    },
    "privacy-pools" => %{
      kind: :dual,
      light: "privacy-pools-light.svg",
      dark: "privacy-pools-dark.svg",
      surface: :adaptive,
      label: "Privacy Pools v2"
    },
    "railgun" => %{
      kind: :single,
      file: "railgun.png",
      surface: :dark,
      label: "RAILGUN"
    },
    "zcash" => %{
      kind: :single,
      file: "zcash.svg",
      surface: :dark,
      label: "Zcash"
    },
    "aztec" => %{
      kind: :single,
      file: "aztec.svg",
      surface: :dark,
      label: "Aztec"
    },
    "tacit" => %{
      kind: :dual,
      light: "tacit-light.svg",
      dark: "tacit-dark.svg",
      surface: :adaptive,
      label: "Tacit / STARFISH V2"
    },
    "seal" => %{
      kind: :single,
      file: "seal.png",
      surface: :dark,
      label: "SEAL Pool"
    },
    "surplus" => %{
      kind: :single,
      file: "surplus.png",
      surface: :full,
      label: "Surplus"
    },
    "venice" => %{
      kind: :single,
      file: "venice.png",
      surface: :full,
      label: "Venice"
    },
    "nanocode" => %{
      kind: :single,
      file: "nanocode.png",
      surface: :full,
      label: "Nanocode"
    },
    "near" => %{
      kind: :single,
      file: "near-ai.svg",
      surface: :full,
      label: "NEAR AI"
    },
    "phala" => %{
      kind: :single,
      file: "phala.svg",
      surface: :full,
      label: "Phala"
    },
    "openrouter" => %{
      kind: :single,
      file: "openrouter.svg",
      surface: :adaptive,
      label: "OpenRouter"
    },
    "pearl" => %{
      kind: :dual,
      light: "pearl-light.svg",
      dark: "pearl-dark.svg",
      surface: :adaptive,
      label: "Pearl Inference"
    },
    "prime" => %{
      kind: :dual,
      light: "prime-light.svg",
      dark: "prime-dark.svg",
      surface: :adaptive,
      wide: true,
      label: "Prime Intellect"
    },
    "boundless" => %{
      kind: :dual,
      light: "boundless-light.svg",
      dark: "boundless-dark.svg",
      surface: :adaptive,
      label: "Boundless"
    },
    "zkapi" => %{
      kind: :dual,
      light: "zkapi-light.svg",
      dark: "zkapi-dark.svg",
      surface: :adaptive,
      label: "zkAPI (Anon Inference)"
    },
    "techtree" => %{
      kind: :single,
      file: "techtree.svg",
      surface: :full,
      label: "Techtree"
    },
    "opengradient" => %{
      kind: :dual,
      light: "opengradient-light.svg",
      dark: "opengradient-dark.svg",
      surface: :adaptive,
      label: "OpenGradient"
    },
    "orbio" => %{
      kind: :single,
      file: "orbio.png",
      surface: :dark,
      label: "Orbio"
    },
    "engy" => %{
      kind: :single,
      file: "engy.svg",
      surface: :adaptive,
      label: "Engy"
    },
    "chutes" => %{
      kind: :dual,
      light: "chutes-light.svg",
      dark: "chutes-dark.svg",
      surface: :adaptive,
      label: "Chutes"
    }
  }

  @docs_path_brands %{
    "/docs/cloak/cloud/zkapi" => [%{id: "zkapi", label: "zkAPI"}],
    "/docs/cloak/cloud/near-ai" => [%{id: "near", label: "NEAR AI"}],
    "/docs/cloak/cloud/boundless" => [%{id: "boundless", label: "Boundless"}],
    "/docs/cloak/cloud/venice" => [%{id: "venice", label: "Venice"}],
    "/docs/cloak/cloud/surplus" => [%{id: "surplus", label: "Surplus"}],
    "/docs/cloak/cloud/orbio" => [%{id: "orbio", label: "Orbio"}],
    "/docs/cloak/cloud/opengradient" => [%{id: "opengradient", label: "OpenGradient"}],
    "/docs/cloak/cloud/chutes" => [%{id: "chutes", label: "Chutes"}],
    "/docs/cloak/cloud/prime" => [%{id: "prime", label: "Prime Intellect"}],
    "/docs/cloak/cloud/openrouter" => [%{id: "openrouter", label: "OpenRouter"}],
    "/docs/cloak/cloud/engy" => [%{id: "engy", label: "Engy"}],
    "/docs/cloak/cloud/deepinfra" => [%{id: "deepinfra", label: "DeepInfra"}],
    "/docs/cloak/cloud/akashml" => [%{id: "akashml", label: "AkashML"}],
    "/docs/cloak/cloud/phala" => [%{id: "phala", label: "Phala"}],
    "/docs/cloak/cloud/pearl" => [%{id: "pearl", label: "Pearl Inference"}],
    "/docs/cloak/private" => [
      %{id: "privacy-pools", label: "Privacy Pools v2"},
      %{id: "railgun", label: "RAILGUN"},
      %{id: "zcash", label: "Zcash"}
    ],
    "/docs/cloak/private/railgun" => [%{id: "railgun", label: "RAILGUN"}],
    "/docs/cloak/private/privacy-pools-v2" => [
      %{id: "privacy-pools", label: "Privacy Pools v2"}
    ],
    "/docs/cloak/private/kohaku-pq-ethereum" => [%{id: "ethereum", label: "Ethereum"}],
    "/docs/cloak/private/aztec-tacit" => [
      %{id: "aztec", label: "Aztec"},
      %{id: "tacit", label: "Tacit / STARFISH V2"},
      %{id: "seal", label: "SEAL Pool"}
    ],
    "/docs/cloak/wallets" => [
      %{id: "privacy-pools", label: "Privacy Pools v2"},
      %{id: "railgun", label: "RAILGUN"},
      %{id: "zcash", label: "Zcash"}
    ],
    "/docs/cloak/work/darkbloom" => [%{id: "darkbloom", label: "Darkbloom"}],
    "/docs/cloak/work/taskmarket" => [%{id: "taskmarket", label: "Taskmarket"}],
    "/docs/cloak/work/antseed" => [%{id: "antseed", label: "Antseed"}],
    "/docs/cloak/work/bio-molecule" => [
      %{id: "bio", label: "Bio Protocol"},
      %{id: "molecule", label: "Molecule"}
    ],
    "/docs/cloak/work/yukon" => [%{id: "yukon", label: "Yukon"}],
    "/docs/cloak/work/malibu" => [%{id: "malibu", label: "Malibu"}],
    "/docs/cloak/work/arkhai" => [%{id: "arkhai", label: "Arkhai"}],
    "/docs/cloak/work/imd" => [%{id: "imd", label: "IMD"}],
    "/docs/cloak/work/poidh" => [%{id: "poidh", label: "POIDH"}],
    "/docs/cloak/local/openface-swarm" => [%{id: "openface", label: "OpenFace & Model Swarm"}],
    "/docs/cloak/local/benchmarks" => [%{id: "benchmarks", label: "Cloak Benchmarks"}],
    "/docs/techtree" => [%{id: "techtree", label: "Techtree"}]
  }

  @doc "Canonical list of static logo filenames under `priv/static/images/cloak/logos/`."
  def logo_files, do: @logo_files

  @doc "Official brand asset specifications keyed by brand id."
  def brand_specs, do: @brand_specs

  @doc "Brand entries displayed alongside the page title for a docs route."
  def docs_brands_for_path(path) when is_binary(path) do
    Map.get(@docs_path_brands, path, [])
  end

  def docs_brands_for_path(_path), do: []

  @doc "Whether a docs header brand list should stack above the `<h1>` title."
  def stacked_header?([]), do: false
  def stacked_header?([%{id: id}]), do: wide_brand?(id)
  def stacked_header?([_, _ | _]), do: true
  def stacked_header?(_), do: false

  @doc "Whether a brand id renders as a wide horizontal mark."
  def wide_brand?(id) do
    case Map.get(@brand_specs, id) do
      %{wide: true} -> true
      _ -> id in ["thinking-machines", "bio-molecule"]
    end
  end

  @doc "Surface polarity token (`full`, `dark`, or `adaptive`) for a brand tile."
  def surface_for(id) do
    case Map.get(@brand_specs, id) do
      %{surface: surface} -> Atom.to_string(surface)
      _ -> "adaptive"
    end
  end

  @doc """
  Renders a brand mark inside an existing tile container (such as
  `.cloak-gallery__icon`), a compact inline partner chip (`variant="inline"`),
  or a standalone sized tile (`variant="tile"`).
  """
  attr :id, :string, required: true
  attr :variant, :string, default: "gallery", values: ~w(gallery inline tile)
  attr :size, :string, default: "md", values: ~w(sm md lg)
  attr :class, :string, default: nil

  def brand_mark(%{id: "bio-molecule", variant: "gallery"} = assigns) do
    assigns =
      assign(assigns,
        bio_spec: Map.fetch!(@brand_specs, "bio"),
        molecule_spec: Map.fetch!(@brand_specs, "molecule")
      )

    ~H"""
    <span class="cloak-brand-pair" data-brand-id="bio-molecule" aria-hidden="true">
      <span class="cloak-brand-pair__slot" data-logo-surface="full">
        <.asset_image spec={@bio_spec} />
      </span>
      <span class="cloak-brand-pair__slot" data-logo-surface="adaptive">
        <.asset_image spec={@molecule_spec} />
      </span>
    </span>
    """
  end

  def brand_mark(%{variant: "tile"} = assigns) do
    assigns =
      assigns
      |> assign(:spec, Map.get(@brand_specs, assigns.id))
      |> assign(:surface, surface_for(assigns.id))
      |> assign(:wide?, wide_brand?(assigns.id))

    ~H"""
    <span
      class={[
        "cloak-brand-tile",
        "cloak-brand-tile--#{@size}",
        @wide? && "cloak-brand-tile--wide",
        @class
      ]}
      data-brand-id={@id}
      data-logo-surface={@surface}
      aria-hidden="true"
    >
      <%= if @spec do %>
        <.asset_image spec={@spec} />
      <% else %>
        <.vector_mark id={@id} />
      <% end %>
    </span>
    """
  end

  def brand_mark(%{variant: "inline"} = assigns) do
    assigns = assign(assigns, :spec, Map.get(@brand_specs, assigns.id))

    ~H"""
    <%= if @spec do %>
      <span
        class={["cloak-brand-inline", @class]}
        data-brand-id={@id}
        data-logo-surface={Atom.to_string(@spec.surface)}
        aria-hidden="true"
      >
        <.asset_image spec={@spec} />
      </span>
    <% else %>
      <.vector_mark id={@id} partner />
    <% end %>
    """
  end

  def brand_mark(assigns) do
    assigns = assign(assigns, :spec, Map.get(@brand_specs, assigns.id))

    ~H"""
    <%= if @spec do %>
      <span
        class={[
          "cloak-brand-gallery-fill",
          Map.get(@spec, :wide) && "cloak-brand-gallery-fill--wide",
          @class
        ]}
        data-brand-id={@id}
        data-logo-surface={Atom.to_string(@spec.surface)}
        aria-hidden="true"
      >
        <.asset_image spec={@spec} />
      </span>
    <% else %>
      <.vector_mark id={@id} />
    <% end %>
    """
  end

  @doc """
  Renders the official brand mark tile(s) beside or above a docs page title.
  """
  attr :brands, :list, required: true

  def docs_header_logos(%{brands: [brand]} = assigns) do
    wide? = wide_brand?(brand.id)
    assigns = assign(assigns, brand: brand, wide?: wide?)

    ~H"""
    <div
      class={["docs-brand-header", @wide? && "docs-brand-header--wide"]}
      data-docs-brand-logos
      aria-hidden="true"
    >
      <.brand_mark id={@brand.id} variant="tile" size="lg" />
    </div>
    """
  end

  def docs_header_logos(assigns) do
    ~H"""
    <ul class="docs-brand-strip" data-docs-brand-logos aria-label="Covered integrations">
      <li :for={brand <- @brands} class="docs-brand-chip">
        <.brand_mark id={brand.id} variant="tile" size="sm" />
        <span class="docs-brand-chip__label">{brand.label}</span>
      </li>
    </ul>
    """
  end

  attr :spec, :map, required: true

  defp asset_image(%{spec: %{kind: :single, file: file}} = assigns) do
    assigns = assign(assigns, :src, "/images/cloak/logos/" <> file)

    ~H"""
    <img class="cloak-brand-logo__img" src={@src} alt="" decoding="async" loading="lazy" />
    """
  end

  defp asset_image(%{spec: %{kind: :dual, light: light, dark: dark}} = assigns) do
    assigns =
      assign(assigns,
        light_src: "/images/cloak/logos/" <> light,
        dark_src: "/images/cloak/logos/" <> dark
      )

    ~H"""
    <img
      class="cloak-brand-logo__img cloak-brand-logo__img--light"
      src={@light_src}
      alt=""
      decoding="async"
      loading="lazy"
    />
    <img
      class="cloak-brand-logo__img cloak-brand-logo__img--dark"
      src={@dark_src}
      alt=""
      decoding="async"
      loading="lazy"
    />
    """
  end

  attr :id, :string, required: true
  attr :partner, :boolean, default: false

  defp vector_mark(%{id: "thinking-machines"} = assigns) do
    ~H"""
    <svg
      class="cloak-ecosystem__wordmark"
      viewBox="0 0 332 126"
      aria-hidden="true"
      focusable="false"
    >
      <g fill="currentColor" fill-rule="evenodd">
        <path d="M14 2H48V9H34.5V47H27.5V9H14Z" />
        <path d="M57 2H64V21H85V2H92V47H85V28H64V47H57Z" />
        <path d="M104 2H111V47H104Z" />
        <path d="M124 2H131L151 34V2H158V47H151L131 15V47H124Z" />
        <path d="M171 2H178V21H185L197 2H205.5L191.5 24.5L206 47H197.5L185 28H178V47H171Z" />
        <path d="M215 2H222V47H215Z" />
        <path d="M234 2H241L262 34V2H269V47H262L241 15V47H234Z" />
        <path d="M288 2H309L316 9V15H309V11.5L306.5 9H290.5L288 11.5V37.5L290.5 40H306.5L309 37.5V29H299V22.5H316V40L309 47H288L281 40V9Z" />
        <path d="M2 79H10L23 108L36 79H44V124H36.5V95.5L26 118H20L9.5 95.5V124H2Z" />
        <path d="M67.5 79H75.5L91 124H83.5L80 113.5H63L59.5 124H52ZM65.2 106.8H77.8L71.5 87.5Z" />
        <path d="M104.5 79H126L133 86V92H125.5V88.5L123 86H107.5L105 88.5V114.5L107.5 117H123L125.5 114.5V111H133V117L126 124H104.5L97.5 117V86Z" />
        <path d="M143 79H150V98H171V79H178V124H171V105H150V124H143Z" />
        <path d="M190 79H197V124H190Z" />
        <path d="M210 79H217L237 111V79H244V124H237L217 92V124H210Z" />
        <path d="M257 79H288V86H264V98H286V104.5H264V117H288V124H257Z" />
        <path d="M303.5 79H323.5L330 85.5V91H322.5V88L320.5 86H306.5L304.5 88V95.5L306.5 97.5H323.5L330 104V117.5L323.5 124H303.5L297 117.5V111H304.5V115L306.5 117H320.5L322.5 115V106.5L320.5 104.5H303.5L297 98V85.5Z" />
      </g>
    </svg>
    """
  end

  defp vector_mark(%{id: "qwen"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M19.713 2.825H13.806C13.806 2.574 13.74 2.322 13.61 2.097L12.819 0.728C12.558 0.278 12.079 0.001 11.559 0H9.979C9.459 0 8.979 0.275 8.719 0.728L6.299 4.918C6.039 5.367 6.039 5.922 6.299 6.371L7.09 7.741C7.35 8.189 7.83 8.468 8.35 8.468H19.71C20.23 8.468 20.71 8.193 20.97 7.74L21.76 6.37C22.019 5.921 22.019 5.368 21.76 4.919L20.97 3.549C20.709 3.099 20.23 2.822 19.71 2.821Z"
      />
      <path
        fill="currentColor"
        d="M0.195 9.905L3.146 15.02C2.926 15.148 2.743 15.331 2.615 15.551L1.824 16.921C1.564 17.37 1.564 17.924 1.824 18.373L2.614 19.743C2.874 20.191 3.354 20.47 3.874 20.47H8.714C9.234 20.47 9.714 20.195 9.974 19.742L10.764 18.372C11.023 17.923 11.023 17.37 10.764 16.921L5.086 7.083C4.825 6.633 4.346 6.356 3.826 6.355H2.246C1.726 6.355 1.246 6.631 0.986 7.083L0.196 8.453C-0.064 8.902 -0.064 9.456 0.196 9.905Z"
      />
      <path
        fill="currentColor"
        d="M16.084 23.272L19.035 18.157C19.252 18.282 19.504 18.353 19.763 18.353H21.345C21.865 18.353 22.345 18.078 22.605 17.625L23.395 16.255C23.654 15.806 23.654 15.253 23.395 14.804L20.975 10.613C20.715 10.164 20.235 9.887 19.716 9.885H18.134C17.614 9.885 17.134 10.161 16.875 10.613L11.197 20.451C10.937 20.9 10.937 21.454 11.197 21.903L11.987 23.273C12.247 23.721 12.727 24 13.247 24H14.829C15.349 24 15.829 23.725 16.089 23.272Z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "apple"} = assigns) do
    ~H"""
    <svg
      class="cloak-ig-mark"
      viewBox="0 0 18 18"
      fill="currentColor"
      aria-hidden="true"
      focusable="false"
    >
      <path d="M14.32 9.57c-.02-2.06 1.68-3.06 1.76-3.11-.96-1.4-2.46-1.59-2.99-1.61-1.26-.13-2.48.75-3.12.75-.65 0-1.64-.73-2.7-.71-1.39.02-2.67.81-3.39 2.06-1.45 2.52-.37 6.24 1.04 8.28.69 1 1.52 2.12 2.61 2.08 1.05-.04 1.44-.68 2.71-.68 1.26 0 1.62.68 2.72.65 1.13-.02 1.84-1.01 2.53-2.02.8-1.16 1.13-2.29 1.15-2.35-.03-.01-2.2-.84-2.22-3.34ZM12.26 3.5c.58-.7.97-1.67.86-2.64-.83.03-1.85.56-2.45 1.25-.53.61-1 1.6-.87 2.55.93.07 1.88-.47 2.46-1.16Z" />
    </svg>
    """
  end

  defp vector_mark(%{id: "llama-cpp"} = assigns) do
    ~H"""
    <svg
      class="cloak-ig-mark"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.8"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      <rect x="3" y="4" width="18" height="16" rx="3" />
      <path d="M7.5 9.5 10.5 12l-3 2.5" />
      <path d="M13 14.5h3.5" />
    </svg>
    """
  end

  defp vector_mark(%{id: "ollama"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M16.361 10.26a.894.894 0 0 0-.558.47l-.072.148.001.207c0 .193.004.217.059.353.076.193.152.312.291.448.24.238.51.3.872.205a.86.86 0 0 0 .517-.436.752.752 0 0 0 .08-.498c-.064-.453-.33-.782-.724-.897a1.06 1.06 0 0 0-.466 0zm-9.203.005c-.305.096-.533.32-.65.639a1.187 1.187 0 0 0-.06.52c.057.309.31.59.598.667.362.095.632.033.872-.205.14-.136.215-.255.291-.448.055-.136.059-.16.059-.353l.001-.207-.072-.148a.894.894 0 0 0-.565-.472 1.02 1.02 0 0 0-.474.007Zm4.184 2c-.131.071-.223.25-.195.383.031.143.157.288.353.407.105.063.112.072.117.136.004.038-.01.146-.029.243-.02.094-.036.194-.036.222.002.074.07.195.143.253.064.052.076.054.255.059.164.005.198.001.264-.03.169-.082.212-.234.15-.525-.052-.243-.042-.28.087-.355.137-.08.281-.219.324-.314a.365.365 0 0 0-.175-.48.394.394 0 0 0-.181-.033c-.126 0-.207.03-.355.124l-.085.053-.053-.032c-.219-.13-.259-.145-.391-.143a.396.396 0 0 0-.193.032zm.39-2.195c-.373.036-.475.05-.654.086-.291.06-.68.195-.951.328-.94.46-1.589 1.226-1.787 2.114-.04.176-.045.234-.045.53 0 .294.005.357.043.524.264 1.16 1.332 2.017 2.714 2.173.3.033 1.596.033 1.896 0 1.11-.125 2.064-.727 2.493-1.571.114-.226.169-.372.22-.602.039-.167.044-.23.044-.523 0-.297-.005-.355-.045-.531-.288-1.29-1.539-2.304-3.072-2.497a6.873 6.873 0 0 0-.855-.031zm.645.937a3.283 3.283 0 0 1 1.44.514c.223.148.537.458.671.662.166.251.26.508.303.82.02.143.01.251-.043.482-.08.345-.332.705-.672.957a3.115 3.115 0 0 1-.689.348c-.382.122-.632.144-1.525.138-.582-.006-.686-.01-.853-.042-.57-.107-1.022-.334-1.35-.68-.264-.28-.385-.535-.45-.946-.03-.192.025-.509.137-.776.136-.326.488-.73.836-.963.403-.269.934-.46 1.422-.512.187-.02.586-.02.773-.002zm-5.503-11a1.653 1.653 0 0 0-.683.298C5.617.74 5.173 1.666 4.985 2.819c-.07.436-.119 1.04-.119 1.503 0 .544.064 1.24.155 1.721.02.107.031.202.023.208a8.12 8.12 0 0 1-.187.152 5.324 5.324 0 0 0-.949 1.02 5.49 5.49 0 0 0-.94 2.339 6.625 6.625 0 0 0-.023 1.357c.091.78.325 1.438.727 2.04l.13.195-.037.064c-.269.452-.498 1.105-.605 1.732-.084.496-.095.629-.095 1.294 0 .67.009.803.088 1.266.095.555.288 1.143.503 1.534.071.128.243.393.264.407.007.003-.014.067-.046.141a7.405 7.405 0 0 0-.548 1.873c-.062.417-.071.552-.071.991 0 .56.031.832.148 1.279L3.42 24h1.478l-.05-.091c-.297-.552-.325-1.575-.068-2.597.117-.472.25-.819.498-1.296l.148-.29v-.177c0-.165-.003-.184-.057-.293a.915.915 0 0 0-.194-.25 1.74 1.74 0 0 1-.385-.543c-.424-.92-.506-2.286-.208-3.451.124-.486.329-.918.544-1.154a.787.787 0 0 0 .223-.531c0-.195-.07-.355-.224-.522a3.136 3.136 0 0 1-.817-1.729c-.14-.96.114-2.005.69-2.834.563-.814 1.353-1.336 2.237-1.475.199-.033.57-.028.776.01.226.04.367.028.512-.041.179-.085.268-.19.374-.431.093-.215.165-.333.36-.576.234-.29.46-.489.822-.729.413-.27.884-.467 1.352-.561.17-.035.25-.04.569-.04.319 0 .398.005.569.04a4.07 4.07 0 0 1 1.914.997c.117.109.398.457.488.602.034.057.095.177.132.267.105.241.195.346.374.43.14.068.286.082.503.045.343-.058.607-.053.943.016 1.144.23 2.14 1.173 2.581 2.437.385 1.108.276 2.267-.296 3.153-.097.15-.193.27-.333.419-.301.322-.301.722-.001 1.053.493.539.801 1.866.708 3.036-.062.772-.26 1.463-.533 1.854a2.096 2.096 0 0 1-.224.258.916.916 0 0 0-.194.25c-.054.109-.057.128-.057.293v.178l.148.29c.248.476.38.823.498 1.295.253 1.008.231 2.01-.059 2.581a.845.845 0 0 0-.044.098c0 .006.329.009.732.009h.73l.02-.074.036-.134c.019-.076.057-.3.088-.516.029-.217.029-1.016 0-1.258-.11-.875-.295-1.57-.597-2.226-.032-.074-.053-.138-.046-.141.008-.005.057-.074.108-.152.376-.569.607-1.284.724-2.228.031-.26.031-1.378 0-1.628-.083-.645-.182-1.082-.348-1.525a6.083 6.083 0 0 0-.329-.7l-.038-.064.131-.194c.402-.604.636-1.262.727-2.04a6.625 6.625 0 0 0-.024-1.358 5.512 5.512 0 0 0-.939-2.339 5.325 5.325 0 0 0-.95-1.02 8.097 8.097 0 0 1-.186-.152.692.692 0 0 1 .023-.208c.208-1.087.201-2.443-.017-3.503-.19-.924-.535-1.658-.98-2.082-.354-.338-.716-.482-1.15-.455-.996.059-1.8 1.205-2.116 3.01a6.805 6.805 0 0 0-.097.726c0 .036-.007.066-.015.066a.96.96 0 0 1-.149-.078A4.857 4.857 0 0 0 12 3.03c-.832 0-1.687.243-2.456.698a.958.958 0 0 1-.148.078c-.008 0-.015-.03-.015-.066a6.71 6.71 0 0 0-.097-.725C8.997 1.392 8.337.319 7.46.048a2.096 2.096 0 0 0-.585-.041Zm.293 1.402c.248.197.523.759.682 1.388.03.113.06.244.069.292.007.047.026.152.041.233.067.365.098.76.102 1.24l.002.475-.12.175-.118.178h-.278c-.324 0-.646.041-.954.124l-.238.06c-.033.007-.038-.003-.057-.144a8.438 8.438 0 0 1 .016-2.323c.124-.788.413-1.501.696-1.711.067-.05.079-.049.157.013zm9.825-.012c.17.126.358.46.498.888.28.854.36 2.028.212 3.145-.019.14-.024.151-.057.144l-.238-.06a3.693 3.693 0 0 0-.954-.124h-.278l-.119-.178-.119-.175.002-.474c.004-.669.066-1.19.214-1.772.157-.623.434-1.185.68-1.382.078-.062.09-.063.159-.012z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "lm-studio"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M14.025 0c3.492 0 5.237 0 6.571.68a6.24 6.24 0 0 1 2.725 2.724C24 4.738 24 6.484 24 9.975v4.05c0 3.492 0 5.237-.68 6.571a6.24 6.24 0 0 1-2.724 2.725c-1.334.679-3.08.679-6.571.679h-4.05c-3.492 0-5.237 0-6.571-.68A6.24 6.24 0 0 1 .68 20.597C0 19.262 0 17.516 0 14.025v-4.05c0-3.492 0-5.237.68-6.571A6.23 6.23 0 0 1 3.404.68C4.738 0 6.484 0 9.975 0zM7.688 16.313a1.313 1.313 0 0 0 0 2.625h11.625a1.313 1.313 0 0 0 0-2.625zm-3-3.75a1.313 1.313 0 0 0 0 2.624h11.625a1.313 1.313 0 0 0 0-2.624zm3-3.75a1.313 1.313 0 0 0 0 2.624h11.625a1.313 1.313 0 0 0 0-2.624zm-3-3.75a1.313 1.313 0 0 0 0 2.625h11.625a1.313 1.313 0 0 0 0-2.625z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "deepinfra"} = assigns) do
    ~H"""
    <svg
      class="cloak-ig-mark cloak-ig-mark--deepinfra"
      viewBox="0 0 24 24"
      aria-hidden="true"
      focusable="false"
    >
      <g stroke="currentColor" stroke-width="1.6" stroke-linecap="round" opacity="0.82">
        <line x1="6.2" y1="5.3" x2="9.8" y2="4.0" />
        <line x1="6.2" y1="7.1" x2="9.8" y2="8.3" />
        <line x1="6.2" y1="11.1" x2="9.8" y2="9.9" />
        <line x1="6.2" y1="12.9" x2="9.8" y2="14.1" />
        <line x1="6.2" y1="16.9" x2="9.8" y2="15.7" />
        <line x1="6.2" y1="18.7" x2="9.8" y2="19.9" />
        <line x1="14.2" y1="4.0" x2="17.8" y2="5.3" />
        <line x1="14.2" y1="8.3" x2="17.8" y2="7.1" />
        <line x1="14.2" y1="9.9" x2="17.8" y2="11.1" />
        <line x1="14.2" y1="14.1" x2="17.8" y2="12.9" />
        <line x1="14.2" y1="15.7" x2="17.8" y2="16.9" />
        <line x1="14.2" y1="19.9" x2="17.8" y2="18.7" />
      </g>
      <g fill="currentColor">
        <circle cx="4.2" cy="6.2" r="2.05" />
        <circle cx="4.2" cy="12" r="2.05" />
        <circle cx="4.2" cy="17.8" r="2.05" />
        <circle cx="12" cy="3.2" r="2.05" />
        <circle cx="12" cy="9.1" r="2.05" />
        <circle cx="12" cy="14.9" r="2.05" />
        <circle cx="12" cy="20.8" r="2.05" />
        <circle cx="19.8" cy="6.2" r="2.05" />
        <circle cx="19.8" cy="12" r="2.05" />
        <circle cx="19.8" cy="17.8" r="2.05" />
      </g>
    </svg>
    """
  end

  defp vector_mark(%{id: "akashml"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 16 16" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M8.26 13C8.43 13 8.57 12.86 8.57 12.69V5.45C8.57 5.08 8.51 4.74 8.38 4.44C8.25 4.14 8.07 3.88 7.84 3.67C7.62 3.45 7.35 3.29 7.04 3.17C6.73 3.06 6.39 3 6.03 3C5.54 3 5.09 3.14 4.68 3.41C4.28 3.68 3.99 4.06 3.82 4.55L1.02 12.47C0.93 12.73 1.12 13 1.39 13H2.51C2.68 13 2.83 12.89 2.88 12.73L5.39 5.39C5.46 5.19 5.54 5.03 5.62 4.92C5.71 4.81 5.83 4.75 5.99 4.75C6.48 4.75 6.73 5.04 6.73 5.62V12.69C6.73 12.86 6.87 13 7.04 13H8.26Z"
      />
      <path
        fill="currentColor"
        d="M13.19 7.54C13.26 7.33 13.58 7.35 13.62 7.58L13.62 7.61C13.76 8.42 14.4 9.06 15.21 9.2L15.28 9.21C15.47 9.28 15.47 9.56 15.28 9.63L15.21 9.65C14.45 9.78 13.84 10.35 13.65 11.09L13.62 11.27C13.58 11.5 13.27 11.51 13.19 11.31L13.17 11.24C13.15 11.1 13.11 10.91 12.99 10.71C12.87 10.52 12.67 10.32 12.31 10.17C11.9 10 11.26 9.88 10.42 9.8C9.58 9.73 8.53 9.69 7.33 9.69H5C4.83 9.69 4.7 9.57 4.7 9.43C4.71 9.3 4.82 9.18 5.03 9.18H7.33C8.68 9.18 9.78 9.13 10.64 9.04C11.5 8.94 12.12 8.79 12.49 8.59C13.01 8.31 13.13 7.85 13.17 7.61L13.19 7.54Z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "tor"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M11.9124 17.1581zM17.9817 1.14a8.419 8.419 0 00-4.4695 3.1196A21.4277 21.4277 0 0116.512 0a12.4187 12.4187 0 00-3.9996 4.3595l.64-2.5497a14.6284 14.6284 0 00-1.8998 5.3494l1.1198.48a33.1264 33.1264 0 015.6094-6.4993zm.82 13.0686c-.82-1.5199-2.9197-3.0097-5.1295-4.3896-.51-.3-.61-1.4098-.53-1.8898l-.5099-.24a6.3693 6.3693 0 00.16 2.3898c.24.75.9999 1.5998 1.5198 2.7997a18.158 18.158 0 01.72 2.9197 13.1686 13.1686 0 01-.54 6.1193 4.2595 4.2595 0 01-1.4298 1.9198l-.24.16c4.1595.13 8.829-4.6295 5.9793-9.789zm-5.3995 4.7894a6.6193 6.6193 0 00-.42-1.9997 12.4087 12.4087 0 00-.7498-1.4399 6.2293 6.2293 0 01-.16-2.0698 6.9992 6.9992 0 00.32 1.9398 11.0788 11.0788 0 01.6899 1.2999 8.999 8.999 0 01.5899 2.2697 10.4289 10.4289 0 01-.35 2.9997 5.1094 5.1094 0 01-.4 1 4.8495 4.8495 0 00.7-1.52 12.4187 12.4187 0 00.36-4.4794 11.6087 11.6087 0 00-.46-1.8898c-.44-1.2-1.0699-2.2298-1.1499-2.4698a16.2082 16.2082 0 01-.39-3.3596 14.3084 14.3084 0 00.44 3.1197c.08.24.8 1.3798 1.2999 2.5797a7.4692 7.4692 0 01.48 1.7298 10.7188 10.7188 0 01-.53 5.1594 3.9996 3.9996 0 01-.35.82 3.7196 3.7196 0 00.8-1.41 16.1382 16.1382 0 000-8.109c-.42-1.2799-1.4099-2.3998-1.6499-3.1697a7.6792 7.6792 0 01-.08-2.3897l-2.1497-1c.56 1.44.6599 2.5598.08 2.9998-2.2598 1.8698-5.9994 3.9995-5.9994 7.1092 0 3.3196 1.9998 6.9092 7.0492 7.1792a12.9986 12.9986 0 01-1.6998-.56 3.4496 3.4496 0 01-1.3098-.8998l-.13-.14A9.339 9.339 0 016.233 18.658a2.7097 2.7097 0 01-.08-1.5199 6.6793 6.6793 0 013.2797-3.9995 10.099 10.099 0 00.9999-.61c.4699-.29.7699-1.5298 1.0798-2.5297-.16.77-.34 2.2598-1.0599 2.8197-.29.22-.6099.43-.9299.64-1.2798.8798-2.5397 1.6998-3.1696 3.8095a2.8197 2.8197 0 00.08 1.3799 9.319 9.319 0 001.9498 3.5096s.13.13.13.16a2.9997 2.9997 0 001.9397 1.1499c-.29-.16-.5299-.35-.7399-.48a4.3595 4.3595 0 01-1.9998-3.5996 3.6996 3.6996 0 012.1798-3.3896 3.5796 3.5796 0 001.6798-2.3798 3.1197 3.1197 0 01-1.5898 2.4998 3.9996 3.9996 0 00-2.0998 3.1696 5.6594 5.6594 0 001.8898 3.3996 4.0796 4.0796 0 001.5898.72 2.8897 2.8897 0 01-.4799-.5 4.9995 4.9995 0 01-.45-.9999 2.9997 2.9997 0 01-.27-.9999 3.5996 3.5996 0 01.64-2.3697 2.8397 2.8397 0 00.9-1.3499 2.8697 2.8697 0 01-.72 1.5099 2.9997 2.9997 0 00-.56 2.2397 4.0596 4.0596 0 00.29.93 3.9996 3.9996 0 00.51.9998c.18.21.26.37.5499.48a6.4793 6.4793 0 00.49-2.3498 9.519 9.519 0 000-1.7598c-.13-.7999-.4-1.5998-.4-2.2397.12.5899.43 1.3798.61 2.2097a5.6294 5.6294 0 01.11 1.7298c0 .56-.08 1-.16 1.4899a1.9998 1.9998 0 01-.45.9299 3.2097 3.2097 0 001.1099-1.9998 7.8991 7.8991 0 00.32-2.3598z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "base"} = assigns) do
    ~H"""
    <svg
      class={if(@partner, do: "cloak-ecosystem__mark", else: "cloak-ig-mark")}
      viewBox="0 0 111 111"
      aria-hidden="true"
      focusable="false"
    >
      <path
        fill="currentColor"
        d="M54.921 110.034C85.359 110.034 110.034 85.402 110.034 55.017C110.034 24.6319 85.359 0 54.921 0C26.0432 0 2.35281 22.1714 0 50.3923H72.8467V59.6416H0C2.35281 87.8625 26.0432 110.034 54.921 110.034Z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "tempo"} = assigns) do
    ~H"""
    <svg
      class={if(@partner, do: "cloak-ecosystem__mark", else: "cloak-ig-mark")}
      viewBox="0 0 730 750"
      aria-hidden="true"
      focusable="false"
    >
      <path fill="currentColor" d="M258 750L447 170L677 170L730 0L53 0L0 170L243 170L53 750Z" />
    </svg>
    """
  end

  defp vector_mark(%{id: "eigenlayer"} = assigns) do
    ~H"""
    <svg
      class={if(@partner, do: "cloak-ecosystem__mark", else: "cloak-ig-mark")}
      viewBox="0 0 166 191"
      aria-hidden="true"
      focusable="false"
    >
      <path
        fill="currentColor"
        d="M94.8571 95.5122H71.1433V143.254H47.4237V0H0V191H142.286V143.254H94.8571V95.5122Z"
      />
      <path fill="currentColor" d="M166 0H142.291V47.7512H166V0Z" />
      <path
        fill="currentColor"
        d="M118.573 0L72.106 0.00501858V23.8781H94.8584L94.8571 95.5122L142.287 95.4878L142.291 47.7512L118.573 47.7362V0Z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "ethereum"} = assigns) do
    ~H"""
    <svg
      class={if(@partner, do: "cloak-ecosystem__mark", else: "cloak-ig-mark")}
      viewBox="0 0 24 24"
      aria-hidden="true"
      focusable="false"
    >
      <path fill="currentColor" d="M12 2.2 5.8 12.3 12 16l6.2-3.7L12 2.2Z" />
      <path fill="currentColor" opacity="0.65" d="M12 17.5 5.8 13.8 12 21.8l6.2-8L12 17.5Z" />
    </svg>
    """
  end

  defp vector_mark(%{id: "openface"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="5.5" r="2.2" fill="currentColor" />
      <circle cx="5.5" cy="17.5" r="2.2" fill="currentColor" />
      <circle cx="18.5" cy="17.5" r="2.2" fill="currentColor" />
      <path
        d="M12 7.7v4.3m0 0-5 4.2m5-4.2 5 4.2"
        fill="none"
        stroke="currentColor"
        stroke-width="1.8"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "marimo"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <rect
        x="4"
        y="4"
        width="16"
        height="6"
        rx="1.6"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
      />
      <rect
        x="4"
        y="14"
        width="16"
        height="6"
        rx="1.6"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
      />
      <path d="M12 10v4" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" />
    </svg>
    """
  end

  defp vector_mark(%{id: "benchmarks"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M4 19h16M7 16v-5m5 5V6m5 10v-8"
        fill="none"
        stroke="currentColor"
        stroke-width="2.1"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: "gray"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 180 180" aria-hidden="true" focusable="false">
      <rect width="180" height="180" rx="38" fill="#151515" />
      <path
        fill="white"
        d="M40 40H46.25V140H40V40ZM58.75 40H65V140H58.75V40ZM77.5 40H83.75V140H73.3333V73.3333H77.5V40ZM96.25 40H102.5V140H92.0833V73.3333H96.25V40ZM115 40H121.25V106.667H129.583V73.3333H133.75V40H140V140H106.667V106.667H110.833V73.3333H115V40Z"
      />
    </svg>
    """
  end

  defp vector_mark(%{id: id} = assigns)
       when id in ["muse-glimmer", "zama", "monerium", "gnosis-vpn", "native-signer"] do
    ~H"""
    <svg
      class="cloak-ig-mark"
      viewBox="0 0 24 24"
      aria-hidden="true"
      focusable="false"
      fill="none"
      stroke="currentColor"
      stroke-width="1.8"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <%= case @id do %>
        <% "muse-glimmer" -> %>
          <path d="M10 3c.7 6.6 2.4 8.3 9 9-6.6.7-8.3 2.4-9 9-.7-6.6-2.4-8.3-9-9 6.6-.7 8.3-2.4 9-9ZM19 2v5m-2.5-2.5h5" />
        <% "zama" -> %>
          <path d="M19 11V8l-6-6H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h3M13 2v6h6M14 16v-2a2.5 2.5 0 0 1 5 0v2" />
          <rect x="12" y="16" width="9" height="6" rx="1.5" />
        <% "monerium" -> %>
          <path d="m2 8 10-6 10 6H2Zm3 3v6m4.7-6v6m4.6-6v6m4.7-6v6M2 21h20" />
        <% "gnosis-vpn" -> %>
          <path d="m12 2 8 3v6c0 5-3.2 8.2-8 11-4.8-2.8-8-6-8-11V5l8-3ZM8.5 11.5 11 14l4.5-5" />
        <% "native-signer" -> %>
          <path d="M10.5 13.5a6 6 0 1 1 4 2L12 18H9v3H3v-4l7.5-7" />
          <circle cx="16.5" cy="7.5" r="1" />
      <% end %>
    </svg>
    """
  end

  defp vector_mark(assigns) do
    ~H"""
    <svg
      class={if(@partner, do: "cloak-ecosystem__mark", else: "cloak-ig-mark")}
      viewBox="0 0 24 24"
      aria-hidden="true"
      focusable="false"
    >
      <circle cx="12" cy="12" r="7" fill="currentColor" opacity="0.7" />
    </svg>
    """
  end
end
