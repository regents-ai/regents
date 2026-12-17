defmodule RegentsWeb.CloakBrandLogosTest do
  use ExUnit.Case, async: false
  import Plug.Test

  alias RegentsWeb.Components.CloakBrandLogos
  alias RegentsWeb.Endpoint

  @logos_dir Path.expand("../../priv/static/images/cloak/logos", __DIR__)

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
        if(Process.whereis(Regents.RateLimiter), do: [], else: [Regents.RateLimiter]) ++
        if(Process.whereis(Endpoint), do: [], else: [{Endpoint, server: false}])

    case children do
      [] ->
        :ok

      list ->
        {:ok, sup} = Supervisor.start_link(list, strategy: :one_for_one)

        on_exit(fn ->
          try do
            if Process.alive?(sup), do: Supervisor.stop(sup)
          catch
            :exit, _ -> :ok
          end
        end)

        :ok
    end
  end

  defp get_html(path) do
    conn =
      :get
      |> conn(path)
      |> Endpoint.call(Endpoint.init([]))

    assert conn.status == 200, "expected 200 for #{path}, got #{conn.status}"
    conn.resp_body
  end

  describe "staged official logo assets" do
    test "match the canonical catalog on disk with compact file sizes" do
      canonical = CloakBrandLogos.logo_files() |> Enum.sort()
      on_disk = @logos_dir |> File.ls!() |> Enum.sort()

      assert on_disk == canonical
      assert length(canonical) == 42

      for filename <- canonical do
        path = Path.join(@logos_dir, filename)
        %{size: size} = File.stat!(path)
        assert size > 100, "expected #{filename} to be non-empty"
        assert size < 100_000, "expected #{filename} (#{size} bytes) to stay under 100 KB"
      end
    end

    test "every brand spec references files declared in logo_files/0" do
      declared = MapSet.new(CloakBrandLogos.logo_files())

      for {id, spec} <- CloakBrandLogos.brand_specs() do
        case spec do
          %{kind: :single, file: file} ->
            assert MapSet.member?(declared, file), "#{id} references undeclared #{file}"

          %{kind: :dual, light: light, dark: dark} ->
            assert MapSet.member?(declared, light), "#{id} references undeclared #{light}"
            assert MapSet.member?(declared, dark), "#{id} references undeclared #{dark}"
        end
      end
    end

    test "zkapi light and dark marks render the Ethereum diamond inside a circle" do
      for filename <- ["zkapi-light.svg", "zkapi-dark.svg"] do
        svg = @logos_dir |> Path.join(filename) |> File.read!()
        assert svg =~ "<circle"
        assert svg =~ "<path"
      end
    end
  end

  describe "/cloak official logos" do
    test "renders all official logo assets in the integrations gallery and partner bar" do
      body = get_html("/cloak")

      expected_files =
        CloakBrandLogos.logo_files()
        |> Enum.reject(&(&1 in ["seal.png", "techtree.svg"]))

      for filename <- expected_files do
        assert body =~ "/images/cloak/logos/#{filename}",
               "expected /cloak HTML to include /images/cloak/logos/#{filename}"
      end
    end
  end

  describe "/docs/cloak/* and /docs/techtree integration headers" do
    @doc_logo_expectations [
      {"/docs/cloak/cloud/zkapi", ["zkapi-light.svg", "zkapi-dark.svg"]},
      {"/docs/cloak/cloud/near-ai", ["near-ai.svg"]},
      {"/docs/cloak/cloud/boundless", ["boundless-light.svg", "boundless-dark.svg"]},
      {"/docs/cloak/cloud/venice", ["venice.png"]},
      {"/docs/cloak/cloud/surplus", ["surplus.png"]},
      {"/docs/cloak/cloud/orbio", ["orbio.png"]},
      {"/docs/cloak/cloud/opengradient", ["opengradient-light.svg", "opengradient-dark.svg"]},
      {"/docs/cloak/cloud/chutes", ["chutes-light.svg", "chutes-dark.svg"]},
      {"/docs/cloak/cloud/prime", ["prime-light.svg", "prime-dark.svg"]},
      {"/docs/cloak/cloud/openrouter", ["openrouter.svg"]},
      {"/docs/cloak/cloud/engy", ["engy.svg"]},
      {"/docs/cloak/cloud/phala", ["phala.svg"]},
      {"/docs/cloak/cloud/pearl", ["pearl-light.svg", "pearl-dark.svg"]},
      {"/docs/cloak/cloud/blackthorn", ["blackthorn.svg"]},
      {"/docs/cloak/work/darkbloom", ["darkbloom.svg"]},
      {"/docs/cloak/work/taskmarket", ["taskmarket.svg"]},
      {"/docs/cloak/work/antseed", ["antseed-light.svg", "antseed-dark.svg"]},
      {"/docs/cloak/work/bio-molecule", ["bio.png", "molecule-light.svg", "molecule-dark.svg"]},
      {"/docs/cloak/work/yukon", ["yukon.png"]},
      {"/docs/cloak/work/malibu", ["malibu.png"]},
      {"/docs/cloak/work/arkhai", ["arkhai.svg"]},
      {"/docs/cloak/work/imd", ["imd.svg"]},
      {"/docs/cloak/work/poidh", ["poidh.png"]},
      {"/docs/cloak/private", ["privacy-pools-light.svg", "railgun.png", "zcash.svg"]},
      {"/docs/cloak/private/railgun", ["railgun.png"]},
      {"/docs/cloak/private/privacy-pools-v2",
       ["privacy-pools-light.svg", "privacy-pools-dark.svg"]},
      {"/docs/cloak/private/zcash", ["zcash.svg"]},
      {"/docs/cloak/private/monerium", ["monerium.svg"]},
      {"/docs/cloak/private/aztec-tacit",
       ["aztec.svg", "tacit-light.svg", "tacit-dark.svg", "seal.png"]},
      {"/docs/cloak/wallets", ["privacy-pools-light.svg", "railgun.png", "zcash.svg"]},
      {"/docs/techtree", ["techtree.svg"]}
    ]

    test "renders matching official brand logo(s) beside or above every integration doc title" do
      for {path, expected_files} <- @doc_logo_expectations do
        body = get_html(path)
        assert body =~ "data-docs-brand-logos", "expected brand logos header on #{path}"

        for filename <- expected_files do
          assert body =~ "/images/cloak/logos/#{filename}",
                 "expected #{path} to include /images/cloak/logos/#{filename}"
        end
      end
    end

    test "Cloak settings docs reflect Windows and Linux 0.11.5 Beta consistently and omit removed AppIconStyle" do
      body = get_html("/docs/cloak/settings")
      assert body =~ "0.11.5"
      assert body =~ "windows-0.11.5"
      refute body =~ "0.11.0-beta.1"
      refute body =~ "AppIconStyle"
    end
  end
end
