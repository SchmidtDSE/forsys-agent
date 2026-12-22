# AI Agent Guide — the wildfire app (repo: us-wildfire)

A [glen](https://github.com/SchmidtDSE/glen) v5 client app, served at
<https://us-wildfire.nrp-nautilus.io>. **Do not write JavaScript here.** The map, chat, reports and
controls load from the glen CDN. This repo is configuration, SQL and documentation.

The authoritative guide for how a client app is structured, the full `layers-input.json` schema, and
the deployment patterns is
[glen-template/AGENTS.md](https://github.com/SchmidtDSE/glen-template/blob/main/AGENTS.md), and the
report, subject-tab and controls schema is glen's `docs/guide/configuration.md` at the pinned tag.
Read those first. Only the app-specific notes below are additional.

## What this app is

The national wildfire app. It merged two earlier apps in December 2026:

- **forsys-agent** (this repo, renamed us-wildfire): the ForSys greedy spatial heuristic for fuel-treatment planning,
  executed as DuckDB SQL over an H3 hex grid. It is now the **Plan** tab.
- **disturbance-explorer** (boettiger-lab, now archived): a wildfire report for California. Its fire, severity,
  LANDFIRE, land cover, land status and records sections were rebuilt on national data (MTBS, PAD-US,
  SILVIS, TWIG) as the **Fires** tab. Its biodiversity content (CWHR habitats, SGCN ranges, MoBI, the
  ESA document reader and species distribution models) was dropped.

The two tabs are glen v5.8's subject tabs (`subject.tabs`, glen#627): one report, two groups of
subject kinds, each section shown only for its kinds (`when.kind`).

`about.html` is the About page and documents the Plan algorithm; `README.md` covers the same ground for
developers. Keep the two in sync: they intentionally overlap.

## Files

| File | Role |
|---|---|
| `index.html` | Shell. Loads glen core from the CDN, pinned to glen main at commit **135d13b** to test the agent reading the report (glen#675) before a release (one place; the plugins in `layers-input.json` carry the same pin). Move back to a release tag once one includes it. glen core adds MapLibre and the chat libraries with their integrity hashes. |
| `scripts/build-config.py` | **Writes `layers-input.json`.** Edit this, run it, and commit both. Never hand-edit `layers-input.json`: the next build overwrites it. |
| `layers-input.json` | Generated: layers, subject kinds and tabs, controls, report sections, welcome text. |
| `sql/` | Every report query, one file each, named from `layers-input.json`. `sql/tokens/` holds the shared `{{FIRES}}` and `{{PLAN_UNITS}}` tokens. |
| `scripts/fill-sql.py` | Prints one report query with its tokens filled as glen fills them, to run on the duckdb-geo MCP server. |
| `system-prompt.md` | The agent's rules for wildfire data and the ForSys algorithm skeleton. |
| `about.html` | The About page (header nav and chat footer). |

## App-specific gotchas

- **The init container copies `about.html` and `sql/`** besides the template's three files. Dropping
  `sql/` makes every report card fail; dropping `about.html` makes the About link 404.
- **Test every changed query on the MCP server** with `scripts/fill-sql.py` before shipping, for each
  subject kind its `when` names. National joins (the United States, a large state) are the slow cases.
- **The system prompt deliberately contains SQL.** The template guide says keep SQL out of the system
  prompt because `get_stac_details` supplies paths and schemas at runtime. The *algorithm structure*
  is the exception it allows: domain context no tool can provide. Keep `<<placeholder>>` paths there;
  add algorithm shape, never hardcoded paths or column listings. The report SQL under `sql/` is
  different: it is fixed and reviewable, so it names real paths.
- **Verified numbers appear in `about.html` and `README.md`** (the Tahoe worked example). If the plan
  SQL, the defaults or the data change, re-run against the live catalog and update both, or delete the
  figures. Do not let stale numbers stand.
- **PMTiles carry only a subset of parquet columns.** Every `tooltip_fields`, `default_filter` and
  subject `boundary` field was checked against the PMTiles vector-layer metadata. Check again before
  adding one: a wrong name fails silently.
- **MTBS tiles have no numeric year.** The perimeter layer and the One fire outlines filter on
  `["to-number", ["slice", ["get", "Ig_Date"], 0, 4]]` against the Fire years tokens (glen#604).
- **LANDFIRE EVT, FVT and EVC are not on the layer panel.** Their 300–900 classes make a tile URL past
  glen's 8,000-character limit (glen#630), so glen would list them as not drawn. The report still reads
  EVT through SQL.
- **No markdown in `welcome.message` or `welcome.examples`.** glen renders both with `escapeHtml`, not
  through `marked`. Keep the welcome text plain prose.
- **PAD-US: screen protection status on `combined`, never on `fee`.** Designations overlay fee
  ownership and are absent from `fee`. Granite Chief Wilderness (GAP 1, ~27k acres) sits inside Tahoe
  NF but appears only in `combined`. The first version of this app got this wrong: the exclusion
  matched zero cells and the algorithm would site mechanical treatment inside designated wilderness.
  GAP 3 = focal candidates; GAP 1/2 = excluded; absent from PAD-US = private land.
- **`h0` in every hex-to-hex join.** This is the dominant performance lever, not a micro-optimization.
  After `h3_grid_disk`, take a ring cell's `h0` from `h3_cell_to_parent(nb, 0)`.
- **A leading `~` on a model id is OpenRouter's floating alias** (`~vendor/model-latest`). glen passes
  it through. Keep "Latest" in the label so the floating behaviour is visible to users.

## Hosts

`us-wildfire.nrp-nautilus.io` is the app, and every Kubernetes object is named `us-wildfire`. Its
two earlier hosts, `forsys-agent.nrp-nautilus.io` and `disturbance.nrp-nautilus.io` (taken over from
disturbance-explorer), route to the same pod, where nginx answers them with a 301 to the app's host
(`k8s/configmap.yaml`), so old links keep their path and query. NRP's admission check refuses a
second Ingress for a host, so an Ingress that holds a host must be deleted before another takes it.

`GLEN_APP` is `us-wildfire`, the app's name in glen-ops APPS.md (sent as `X-Glen-App`). Two Secret keys
outside this repo still say `forsys-agent`, because their owners keep them: the key in
`open-llm-proxy-app-keys` and the key in `schmidtdse/glen-mcp-opt-tokens`. Change each only with its
owner. `wildfire.nrp-nautilus.io` is
another group's site (Wildfire Knowledge Graph); do not use it.

The app's second MCP server is [glen-mcp-opt](https://github.com/SchmidtDSE/glen-mcp-opt) at
`glen-opt.nrp-nautilus.io` (namespace `schmidtdse`, owned by that repo). The browser calls it at
`/api/mcp-opt`, where nginx adds this app's bearer token (Secret `glen-mcp-opt-auth`, key `token`; the
same value is key `forsys-agent` of `schmidtdse/glen-mcp-opt-tokens`) and passes the call to
glen-opt's in-cluster Service, `glen-mcp-opt.schmidtdse.svc.cluster.local:8000`, which glen-opt's
NetworkPolicy opens to this app's pods. Through the public host, every visitor would share the
ingress's 10-requests-a-second limit for the pod's one address (glen-mcp-opt#12). It is listed `optional`, so
the app starts without it, and its `plan_projects` tool runs the Plan selection greedily or exactly.
Being optional, its MCP prompt is not added: `system-prompt.md` carries what the agent needs.

Two Secrets in `biodiversity` came over from disturbance-explorer and are kept for a future text-query
feature: `disturbance-text-query` (`decision-token`, `kev-token`, the OpenRouter tokens its
text-query server used) and `disturbance-text-query-auth` (`token`, which the app's nginx sent to
that server). Nothing mounts them now. Rename them for this app when a text-query server returns.

## Deploying

```bash
git push && kubectl apply -f k8s/ && kubectl rollout restart -f k8s/deployment.yaml   # push FIRST — the pod git-clones
kubectl rollout status -f k8s/deployment.yaml
```

Name and namespace come from the manifest; never hardcode them from an example.
