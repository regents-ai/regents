## List

`GET /api/v1/products` lists Cloak, Techtree, Keyfleet, Autolaunch, and Patchbay, in the order the site lists them, with each one's summary and links. Regents Labs' flagship focus products are **Regents Cloak** (local models and private payments across macOS, Windows, and Linux) and **Techtree** (provably real uplift in Skills, Models, Evals, and Environments).

```sh
curl --fail '{{origin}}/api/v1/products'
```

## One product

`GET /api/v1/products/{slug}` returns everything that product's page on Regents shows. All five slugs (`cloak`, `techtree`, `keyfleet`, `autolaunch`, and `patchbay`) are available here, generated from the same shared metadata their pages render. Cloak's full architecture guide is at [/docs/cloak/reference]({{origin}}/docs/cloak/reference), and Regents Mobile (iOS Public TestFlight Build `2.0.0 (23)` and Android `v3.0.0-beta.1`) lives at [/ios]({{origin}}/ios). An unknown slug answers `404`.

```sh
curl --fail '{{origin}}/api/v1/products/techtree'
```

## Other surfaces

In a browser that supports WebMCP, use `regents_products` and `regents_product`. All Regents Labs products live under `{{origin}}` with unified docs under `/docs`: [Cloak]({{origin}}/docs/cloak) ([Download]({{origin}}/cloak/download) · [Architecture]({{origin}}/docs/cloak/reference) · [Wallet Security]({{origin}}/docs/cloak/wallets)), [Techtree]({{origin}}/docs/techtree), [Keyfleet]({{origin}}/docs/keyfleet), [Autolaunch]({{origin}}/docs/autolaunch), and [Patchbay]({{origin}}/docs/patchbay), plus the separate [Chainagent](https://chainagent.ai) origin (`https://chainagent.ai/mcp/research`).
