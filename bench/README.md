# Greedy and exact project selection

The Plan tab picks project areas greedily: the best k-ring patch, then the best patch that does not
overlap it, and so on. This benchmark asks how much that loses against the best possible set of
patches, on the same candidates.

The exact version is a set-packing integer program: one binary per candidate patch, at most n
chosen, and each hex in at most one chosen patch. HiGHS solves it. `select.py` runs both on a
candidate list from `patches-sql.py`. Its greedy rule is the SQL rule, and reproduces the Plan tab's
objective exactly (104.08 for Tahoe at the defaults).

## Results

Default controls (weights 0.40/0.35/0.25, GAP 3 fee land, GAP 2 left out, burned since 2015 left
out, canopy ≥ 20%), live catalog, December 2026. The gain is how much higher the exact total patch
score is. Shared is how many projects both methods choose. HiGHS times are for one core in the lab's
Jupyter pod; greedy in Python takes under 5 ms in every case.

```
subject          k  hexes  candidates   n   greedy    exact   gain   shared  HiGHS
Tahoe NF         1      7       3,095   8    40.45    40.45   0.0%    8/8    0.2 s
Tahoe NF         1      7       3,095  20    98.15    98.58   0.4%   11/20   0.2 s
Tahoe NF         1      7       3,095  50   234.60   236.60   0.9%   26/50   0.3 s
Tahoe NF         2     19       1,711   8   104.08   104.25   0.2%    6/8    0.2 s
Tahoe NF         2     19       1,711  20   249.50   250.18   0.3%   10/20   0.3 s
Tahoe NF         2     19       1,711  50   569.36   584.21   2.6%   17/50   2.6 s
Tahoe NF         2     19       1,711 100   959.47 1,021.56   6.5%   38/100 10.9 s
Tahoe NF         3     37         943   8   190.73   192.55   1.0%    4/8    0.3 s
Tahoe NF         3     37         943  20   446.06   452.36   1.4%    9/20   2.0 s
Tahoe NF         3     37         943  50   848.81   916.50   8.0%   21/50   1.8 s
Shasta-Trinity   2     19       1,859   8   104.04   104.16   0.1%    6/8    0.2 s
Shasta-Trinity   2     19       1,859  20   242.99   244.83   0.8%   12/20   0.2 s
Shasta-Trinity   2     19       1,859  50   548.61   553.35   0.9%   35/50   0.2 s
Shasta-Trinity   2     19       1,859 100   934.17   965.36   3.3%   56/100  0.3 s
```

- At the Plan tab's scale (a few to 20 projects) greedy is within about 1% of the best total, though
  it often picks different projects: at k=3 and n=8 only 4 of the 8 are the same.
- The gap grows as the projects fill the landscape: 6.5% for 100 projects of 19 hexes, 8% for 50 of
  37. At k=3 and n=50 greedy runs out of room after 48 projects; the exact solution fits 50.
- In SQL, the whole Plan query for Tahoe took 6.0 s on the duckdb-geo server for 50 projects
  (`EXPLAIN ANALYZE`), and the recursive greedy step was 0.72 s of it. Assembling the planning
  units from six datasets is the cost; selection is not.
- Every exact solve finished at the root node, in at most 11 s. Exact selection is cheap enough to
  offer whenever the candidates are already built.

The Fordyce Creek HUC12 has only 10 candidates at k=2 and was not worth comparing.

## In the browser (DuckDB-wasm)

Could the Plan SQL run in the browser, on geo-query-wasm instead of the duckdb-geo server? We ran its
two halves through geo-query-wasm's engine (commit `b440692`, DuckDB 1.5.4, duckdb-wasm
1.33.1-dev57.0) in headless Chrome 159, reading NRP's S3 directly, with Tahoe at the defaults.

```
step                                     browser   requests   read     peak memory   server
planning units (sql/tokens/plan_units)   523 s     7,635      885 MB   4.2 GB        about 9 s
greedy selection, k=2, n=8               0.4 s     0          -        0.6 GB
greedy selection, k=3, n=50              0.7 s     0          -        0.6 GB        0.72 s
```

- Both halves give the server's answers: 6,770 units and 5,064 eligible, then 1,711 candidates and
  a total of 104.08 for 8 areas, 943 candidates and 848.81 for 50 areas (48 placed).
- Selection is not the problem. The recursive greedy CTE over 5,064 units passed inline runs in under
  a second, as fast as on the server.
- Building the planning units is. Its semi-joins against eight national hex datasets send 7,635
  serial range requests, and the tab peaked at 4.2 GB, next to WebAssembly's 4 GB cap. That is too
  slow for a person waiting and too close to the memory limit to rely on.
- So the browser path needs the units precomputed: one small file per planning area with the
  columns the score uses (geo-query-wasm's "small per-region files"), or the units query run on the
  server and only selection in the browser. The SQL greedy itself needs no change.

## Reproducing

```bash
python3 bench/patches-sql.py forest 99051700010343 > /tmp/tahoe.sql   # k=3 etc. as extra args
# run /tmp/tahoe.sql on the duckdb-geo MCP server, save the reply as tahoe.json
python3 bench/select.py tahoe.json 8 2
```
