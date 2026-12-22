# Wildfire in the United States

**Where wildfire has burned across the country, and where to treat fuels next.**

**Live:** <https://us-wildfire.nrp-nautilus.io>

A [glen](https://github.com/SchmidtDSE/glen) v5.14 app with a map, a chat agent and two fixed reports.
Every dataset is indexed to the H3 hex grid and queried in place on the lab's duckdb-geo server.

- **Fires.** For the United States, one MTBS fire, a state, a county, a national forest or a drawn
  area: fires and burned acres (MTBS, 1984–2024), burn severity, LANDFIRE vegetation and fuels,
  Wildfire Hazard Potential and Wildfire Risk to Communities, land cover since the fire (Annual NLCD),
  PAD-US land status, the wildland-urban interface and ICS-209-PLUS losses, fuel treatments in the ten
  years before each fire (TWIG) with the high-severity share on treated and untreated ground, and the
  same fires in other national products.
- **Plan.** A fuel-treatment plan for a national forest, a HUC12 subwatershed or a drawn area, made by
  the ForSys greedy spatial heuristic run as SQL, with sliders for the weights, project size, number
  of projects, canopy threshold, recent-burn window and the land planned.
- **View.** National fire, hazard, LANDFIRE, treatment, land-status and boundary layers.
- **Chat.** An agent with the same data, which can choose a report's subject and set its controls.

This app merges two earlier ones (December 2026): this repo's **forsys-agent**, now the Plan tab, and
**[disturbance-explorer](https://github.com/boettiger-lab/disturbance-explorer)** (now archived), whose California
wildfire report was rebuilt on national data as the Fires tab, without its biodiversity sections.
The repo was renamed from forsys-agent to us-wildfire. Both earlier hosts,
`forsys-agent.nrp-nautilus.io` and `disturbance.nrp-nautilus.io`, redirect here.

The rest of this README is about the Plan tab, which is the novel part. The full algorithm write-up
(every stage with its SQL, the ForSys-to-SQL mapping, verified numbers and the limits) is in
[`about.html`](about.html), the app's **About** page.

[ForSys](https://www.forsysplanning.org/) is the US Forest Service's spatial planning platform for
landscape restoration and fuel management. This app reimplements its greedy project-building
heuristic as SQL against cloud parquet, with no solver, no R runtime and no precomputed adjacency
table.

---

## Why this is feasible (and MILP is not)

ForSys optimizes with, in its own words, *"a relatively simple greedy spatial heuristic instead of
more complicated mathematical programming approaches used in many other planning systems."*

That distinction is the whole argument. Mixed-integer programming needs a solver process holding the
entire problem in memory, and a branch-and-bound tree cannot be pushed down into a parquet scan. A
greedy heuristic needs neither — every stage is an aggregation or a graph expansion, which is what a
database does natively.

Two H3 properties make the port easier here than in ForSys itself:

- **Adjacency is free and analytic.** Patchmax derives a stand adjacency graph from polygon
  topology. On H3, `h3_grid_disk` *is* the graph and `h3_grid_distance` *is* the metric — computed
  from the cell index, with no topology step and no stored edge list.
- **Hexagons are already a supported ForSys decision unit** — "a standardized decision unit like
  hexagons" — and they are this catalog's standard join key.

### Division of labor

The part that is hard at scale is *assembling* the treatment-unit table: pulling vegetation,
ownership, burn history, carbon and housing exposure from separate global datasets onto a common
hex index. That is what this architecture is for. The optimization itself runs on a table of a few
thousand rows and is milliseconds of work. This app adds the cheap half on top of the expensive
half we already had.

---

## Specifying the planning area

Every stage operates on a `units` table of `(h8, h0)` rows, so the only thing that differs between
the three ways of setting a planning area is how that table gets built. Nothing downstream knows the
difference.

**A. Name an existing polygon** — cheapest and most precise, and the one to reach for first. There
are *no geometry operations at all*: the reference dataset is already hex-indexed, so naming a
polygon is a plain attribute filter. This is how the default Tahoe National Forest area is defined.

```sql
units AS (   -- a national forest
  SELECT DISTINCT h8, h0 FROM read_parquet('s3://public-padus/padus-4-1/fee/hex/h0=*/data_0.parquet')
  WHERE h0 IN (SELECT h0 FROM scope) AND Des_Tp = 'NF' AND Unit_Nm = 'Tahoe National Forest'
)
units AS (   -- a named subwatershed
  SELECT DISTINCT h8, h0 FROM read_parquet('s3://public-usgs-wbd/wbd/hu12/hex/h0=*/data_0.parquet')
  WHERE h0 IN (SELECT h0 FROM scope) AND name = 'Fordyce Creek'
)
```

Nameable polygons in the catalog include PAD-US units (`Unit_Nm`), HUC12/HUC10 subwatersheds
(`name`, `huc12`), counties, census places, congressional districts and ecoregions. The HUC12 layer
is in the layer menu as an outline overlay so subwatersheds can be read off the map and named
directly — within Tahoe NF they run ~28,000–33,000 acres each, a realistic project extent:

```
Deer Creek-North Yuba River             180201250202   32,760 ac
Dolly Creek-Middle Fork American River  180201280302   32,032 ac
Fordyce Creek                           180201250601   31,668 ac
Jim Crow Creek-North Yuba River         180201250203   30,940 ac
Rattlesnake Creek-South Yuba River      180201250602   30,394 ac
```

Because both sides are hex-indexed, named polygons **intersect** by joining on `h8 AND h0` — which
is how most real planning questions are phrased ("the part of Tahoe NF inside this watershed").

**B. A drawn polygon** — `draw_enabled: true`. The agent reads the geometry via `get_drawn_region`.
`h0` is derived from the cells themselves, which *replaces* the usual `scope` CTE; omit it and every
downstream join loses partition pruning.

```sql
units AS (
  SELECT h8, h3_cell_to_parent(h8, 0) AS h0
  FROM (SELECT UNNEST(h3_polygon_wkt_to_cells('POLYGON((...))', 8)) AS h8)
)
```

**C. An uploaded GeoJSON** — `upload_enabled: true`, accepting `Polygon`/`MultiPolygon` only. The
file goes browser → S3 directly (`public-output/uploads`); only the URL reaches the agent, via
`get_uploaded_dataset`. DuckDB reads it over HTTPS; `ST_Union_Agg` collapses a multi-feature file
into one area of interest.

```sql
units AS (
  WITH aoi AS (SELECT ST_Union_Agg(geom) AS g FROM ST_Read('https://…/uploads/aoi.geojson'))
  SELECT h8, h3_cell_to_parent(h8, 0) AS h0
  FROM (SELECT UNNEST(h3_polygon_wkt_to_cells(ST_AsText((SELECT g FROM aoi)), 8)) AS h8)
)
```

> **A drawn or uploaded polygon is not automatically treatable land.** A box dragged over Tahoe NF
> also covers private parcels, reservoir surface and land outside the boundary. The next section is
> the PAD-US screen that turns an arbitrary polygon into treatable land. Path A largely avoids the
> problem — part of why it is preferred.

---

## Ownership and protection status — the PAD-US screen

PAD-US answers both "who owns this" and "what treatment is permissible", which is how any area of
interest becomes *treatable* land. **GAP status is the operative field** — it encodes the disturbance
regime, not just ownership:

| GAP | Meaning | Treatment implication |
|---|---|---|
| **3** | Permanent protection, multiple use, extractive use permitted | **The focal candidates.** National forests are here — Tahoe NF is uniformly GAP 3. |
| **2** | Biodiversity primary, natural disturbance **suppressed** | Fuels accumulate precisely because fire is suppressed, but these are usually another owner's conservation lands, so mechanical treatment is not a USFS action. Excluded by default. |
| **1** | Biodiversity primary, natural disturbance proceeds or is mimicked | Fire does the work. Designated wilderness lives here. Not a mechanical-treatment candidate. |
| **4** | No known biodiversity mandate | Mixed; screen case by case. |
| *absent* | Not in PAD-US at all | Almost always **private land**, plus some DoD installations. Not a federal treatment candidate — found with an anti-join against PAD-US. |

For a drawn or uploaded polygon this is the concrete screen: join the AOI to PAD-US on `h8 AND h0`
and keep GAP 3, optionally narrowing `Mang_Name` to the agency in question. Cells with no PAD-US
match are private. Report the split — federal multi-use vs protected vs private — before quoting any
acreage.

> ### Screen on `combined`, never on `fee`
>
> Designations **overlay** fee ownership and are absent from the fee layer. Granite Chief Wilderness
> — GAP 1, `Des_Tp = 'WA'`, IUCN Ib, ~27,000 acres — lies inside the Tahoe NF boundary but appears
> only in `combined`.
>
> The first version of this app screened on `fee`, so the exclusion matched **zero cells** and the
> algorithm was free to site mechanical treatment inside designated wilderness. Switching to
> `combined` removed 569 cells and dropped one project from the top eight — the one containing the
> Royal Gorge and Chickering American River Reserve preserves.

```sql
no_mech AS (
  SELECT DISTINCT h8 FROM read_parquet('s3://public-padus/padus-4-1/combined/hex/h0=*/data_0.parquet')
  WHERE h0 IN (SELECT h0 FROM scope)
    AND (GAP_Sts IN ('1','2') OR IUCN_Cat IN ('Ia','Ib') OR Des_Tp IN ('WA','SW','RNA'))
)
```

Whether GAP 2 is excluded is a scenario choice, not a fact — a prescribed-fire scenario might
deliberately include it, since suppression is exactly why fuel accumulated there.

---

## The algorithm in six stages

| Stage | ForSys concept | SQL / H3 implementation |
|---|---|---|
| 1 | — | `h0` partition scope, carried into every join |
| 2 | Treatment units | `SELECT DISTINCT h8, h0` over the planning area |
| 3 | Priorities | One CTE per objective, aggregated to `h8`, normalized with `MAX(x) OVER ()` |
| 4 | Thresholds + exclusions | `WHERE` clauses; anti-joins on `h8` |
| 5 | Seed search | `CROSS JOIN UNNEST(h3_grid_disk(seed, k))` + `HAVING COUNT(*) = <ring size>` |
| 6 | Sequential project selection | Recursive CTE, reject seeds within `2k` grid steps |

The two least obvious pieces:

**Seed scoring is a moving window.** Patchmax scores each stand as a potential seed — "the potential
objective score of a patch if it were built from that location" — and likens it to a moving-window
analysis. That is a neighborhood aggregation, so all candidate seeds are scored in one set-at-a-time
pass rather than one search per seed.

**The greedy outer loop needs no client driver.** With fixed-radius k-ring patches, "exclude
previously claimed stands" has an exact closed form: two patches overlap iff their seeds are within
`2k` grid steps. A recursive CTE carrying claimed seeds as a list, with a `LATERAL` subquery
supplying the `ORDER BY … LIMIT 1` a recursive term cannot hold, runs the whole greedy sequence in
one statement.

---

## Verified result

The Plan tab at its defaults for Tahoe National Forest (administrative boundary), run against the
live catalog in December 2026: weights 0.40 communities nearby / 0.35 wildfire hazard / 0.25
irrecoverable carbon, GAP 3 fee land, GAP 2 left out, burned since 2015 left out, canopy ≥ 20%, k=2
(19-cell, ~3,570-acre project areas), 8 projects:

```
6,770 units (1.28M ac)  →  6,153 with GAP 3 fee land  →  5,499 after the GAP 1/2 screen
        →  5,211 not burned since 2015  →  5,064 eligible  →  1,711 valid seeds  →  8 projects

rank  patch_score      lat        lon    acres
   1        13.62   39.5404  -120.8346    3567
   2        13.50   39.5914  -120.8045    3565
   3        13.17   39.5576  -120.7885    3568
   4        13.09   39.2775  -120.8802    3578
   5        13.00   39.5741  -120.8506    3565
   6        12.67   39.3495  -120.8224    3577
   7        12.54   39.5606  -120.6696    3571
   8        12.49   39.3981  -121.1160    3565
```

Scores decrease monotonically, as a greedy sequence must. Four of the eight lie within 2–4 km of
Downieville and a fifth near Sierra City, on the North Yuba. 7% of the forest's
units hold no PAD-US fee land (mostly private inholdings). Weighting carbon alone changes seven of the
eight seeds. The first project is the same seed the earlier California-data version chose.

---

## Datasets

| Role | Collection | Source |
|---|---|---|
| Fire perimeters, recent-burn exclusion | `mtbs-perimeters-1984-2024` | MTBS (USGS and USDA Forest Service) |
| Burn severity | `mtbs-severity-1984-2024-conus`, `-ak` | MTBS thematic burn severity |
| Ignitions and cause | `fpa-fod-1992-2024` | FPA-FOD, 7th edition (Short 2025) |
| Incident losses | `ics-209-plus-1999-2020` | ICS-209-PLUS |
| Other perimeters | `usgs-fires-2021-combined`, `fired-events-2001-2021` | USGS combined wildland fire dataset (to 2020); FIRED (to May 2021) |
| Hazard priority and section | `whp-2023-continuous-conus`, `whp-2023-classified-conus` | USDA Forest Service Wildfire Hazard Potential 2023 |
| Risk | `wrc-2-*-conus` | Wildfire Risk to Communities v2 |
| Vegetation, fuels, canopy threshold | `landfire-2024-*` | LANDFIRE 2024 (2.5.0) |
| Land cover since the fire | `nlcd-annual` | Annual NLCD Collection 1.2 |
| Land planned, protection screen, land status | `pad-us-4.1-combined`, `pad-us-4.1-fee` | USGS GAP, PAD-US 4.1 |
| Community exposure priority, WUI section | `silvis-wui-2020` | SILVIS Lab WUI 1990–2020 v4 |
| Carbon priority | `irrecoverable-carbon` | Conservation International v2 (2025), **CC BY-NC 4.0** |
| Treatments | `twig-treatment-index-2026-08`, `facts-common-attributes-2026-06` | TWIG interagency index (SWERI); USFS FACTS |
| Planning areas and subjects | `usfs-administrative-forest`, `usgs-wbd-hu12`, `census-2024-state`, `census-2024-county` | USFS; USGS WBD; Census TIGER/Line 2024 |

TWIG is what lifts the plan above a demo: it is the interagency record of completed fuels work. The
Project areas table gives each project's share treated since 2015, an external check on whether the
algorithm picks where agencies have actually been working.

---

## Aggregation discipline

Three traps, each of which silently produces a wrong number rather than an error:

- **`h0` in every hex-to-hex join** — `ON a.h8 = b.h8 AND a.h0 = b.h0`. With `h0` in the join,
  DuckDB's dynamic partition pruning skips non-matching files before reading them. Without it, only
  row-group stats apply, which means opening every file for a ~100 ms footer read over HTTP.
- **Vector hex assets repeat per-feature attributes** on every cell a feature covers. Never `SUM` a
  per-feature total (`GIS_ACRES`, `HU2020`, `NBR_UNITS_*`) off a hex asset without deduplicating on
  `_cng_fid`. Prefer a *density* (`HUDEN2020`) or *fraction* (`frac`) column — safe to average with
  no dedup. Raster-derived hex (carbon) is one row per cell and safe to `SUM` directly.
- **Normalize inside the planning area** — `MAX(x) OVER ()` over the units CTE, not a global
  constant, or every score collapses toward zero.

---

## Repository structure

```
index.html                ← HTML shell; glen core from the CDN, pinned to glen commit 135d13b
scripts/build-config.py   ← writes layers-input.json; edit this, not the JSON
layers-input.json         ← generated: layers, subject tabs and kinds, controls, report sections
sql/                      ← every report query; sql/tokens/ holds {{FIRES}} and {{PLAN_UNITS}}
scripts/fill-sql.py       ← prints a report query with its tokens filled, for testing
system-prompt.md          ← the agent's rules and the ForSys algorithm skeleton
about.html                ← the app's About page: full algorithm documentation
k8s/                      ← Kubernetes manifests (nginx + server-injected keys)
```

No JavaScript here. The map, chat, reports and controls load from the
[glen](https://github.com/SchmidtDSE/glen) CDN.

---

## Testing the SQL

`scripts/fill-sql.py` prints a report query with its tokens filled as glen fills them, with the
controls at their defaults unless given:

```bash
python3 scripts/fill-sql.py region US fires/summary years=2020,2024
python3 scripts/fill-sql.py forest 99051700010343 projects/projects w_carbon=0.6   # Tahoe NF
python3 scripts/fill-sql.py huc12 180201250601 plan_area/funnel                   # Fordyce Creek
```

Run the output on the duckdb-geo MCP server, the one the app uses, not in a local DuckDB: national H3
joins take gigabytes.

## Local development

```bash
python3 scripts/build-config.py     # after any change to the config
python3 -m http.server 8000
```

The MCP and LLM routes are served by the deployment's nginx, so a local page has no chat or reports.

## Deployment

The Deployment `us-wildfire` runs in the NRP `biodiversity` namespace. Its init container clones this
repo's `main` and copies `index.html`, `layers-input.json`, `system-prompt.md`, `about.html` and
`sql/`, then fetches glen-template's shared nginx snippets (`nginx-v5`, by commit). nginx relays
`/api/mcp` to the shared duckdb-geo server and `/api/llm/` to open-llm-proxy with this app's keys, so
the browser holds none.

```bash
git push && kubectl apply -f k8s/ && kubectl rollout restart -f k8s/deployment.yaml   # push first: the pod git-clones
kubectl rollout status -f k8s/deployment.yaml
```

GitHub Pages still publishes this repo; `index.html` sends a github.io visitor to the NRP host.

---

## Limits

Stated plainly, because they matter more than the capability:

- **No optimality guarantee.** Greedy heuristics carry no bound, and neither does ForSys. These are
  reproducible priority orderings, not optima. A provable optimum needs MILP, which is out of scope
  for this architecture.
- **Compact patches only.** Project areas are k-rings. Patchmax grows irregular patches by
  Dijkstra-ordered expansion, letting a project follow a ridgeline or fuel break. That is expressible
  as recursive cost-distance relaxation over the hex graph — DuckDB's recursive term has no priority
  queue, so it is Bellman-Ford relaxation rather than true Dijkstra, and naive `UNION ALL` recursion
  has no dedup, so frontier work grows with ring depth. Fine for compact patches; large-radius
  irregular patches want the relaxation iterated with min-cost materialized per step.
- **No treatment-response modelling.** ForSys reports flame-length reduction, biomass produced,
  habitat restored. Those need treatment-effect models this catalog does not hold. This app
  prioritizes *where*, not *what treatment achieves*.
- **Coarse operability screening.** Real plans screen slope, yarding distance and road access; only
  canopy cover, ownership and burn history are screened here. The canopy and hazard inputs cover the
  conterminous United States only.
- **Project areas are listed, not drawn.** A glen layer can follow the controls but not yet the
  report's subject, so the Plan tab cannot draw its own project areas. The chat can.
- **Not a treatment prescription.** Output is a prioritization score under user-chosen weights. Real
  planning requires field verification, NEPA review and local knowledge.

---

## References

- [The ForSys Research Consortium](https://www.forsysplanning.org/) · [How it works](https://www.forsysplanning.org/how-it-works)
- [forsys-sp/patchmax](https://github.com/forsys-sp/patchmax) — spatial patch-selection algorithm
- [forsys-sp/forsysr](https://github.com/forsys-sp/forsysr) — R implementation of ForSys
- [USFS RMRS ForSys project](https://research.fs.usda.gov/rmrs/projects/forsys)
- [boettiger-lab/mcp-data-server](https://github.com/boettiger-lab/mcp-data-server) — the DuckDB/H3 MCP server
- [SchmidtDSE/glen](https://github.com/SchmidtDSE/glen) — map + agent framework

Not affiliated with or endorsed by the ForSys Research Consortium or the US Forest Service.
