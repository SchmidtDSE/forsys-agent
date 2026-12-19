"""Greedy (the Plan tab's SQL rule, in Python) vs exact (HiGHS set packing) on the same
candidate k-ring patches. Usage: python bench/select.py patches.json [n_projects] [k]

patches.json is {"result": "<seed>:<patch_score>,..."}, the duckdb-geo MCP result of
bench/patches-sql.py. Needs highspy and h3."""
import json, re, sys, time
import h3, highspy, numpy as np

raw = json.load(open(sys.argv[1]))['result']
n = int(sys.argv[2]) if len(sys.argv) > 2 else 8
k = int(sys.argv[3]) if len(sys.argv) > 3 else 2
cells = re.findall(r'([0-9a-f]{15}):([0-9.]+)', raw)
seeds = [c for c, _ in cells]; score = np.array([float(s) for _, s in cells])
idx = {c: i for i, c in enumerate(seeds)}
P = len(seeds)

# greedy: best patch, drop every seed within 2k steps, repeat (ties broken by seed id, as in SQL)
t = time.perf_counter()
order = sorted(range(P), key=lambda i: (-score[i], int(seeds[i], 16)))
chosen, blocked = [], set()
for i in order:
    if len(chosen) == n: break
    if i in blocked: continue
    chosen.append(i)
    blocked.update(idx[c] for c in h3.grid_disk(seeds[i], 2 * k) if c in idx)
t_greedy = time.perf_counter() - t
g_obj = score[chosen].sum()

# exact: max sum score*x, sum x <= n, each hex covered at most once
t = time.perf_counter()
cover = {}
for i, s in enumerate(seeds):
    for c in h3.grid_disk(s, k):
        cover.setdefault(c, []).append(i)
h = highspy.Highs(); h.setOptionValue('output_flag', False); h.setOptionValue('mip_rel_gap', 0.0)
inf = highspy.kHighsInf
h.addVars(P, np.zeros(P), np.ones(P))
h.changeColsIntegrality(P, np.arange(P, dtype=np.int32), np.array([highspy.HighsVarType.kInteger] * P))
h.changeColsCost(P, np.arange(P, dtype=np.int32), -score)
h.addRow(-inf, n, P, np.arange(P, dtype=np.int32), np.ones(P))
rows = 1
for c, ii in cover.items():
    if len(ii) > 1:
        h.addRow(-inf, 1, len(ii), np.array(ii, dtype=np.int32), np.ones(len(ii))); rows += 1
t_build = time.perf_counter() - t
t = time.perf_counter(); h.run(); t_solve = time.perf_counter() - t
x = np.array(h.getSolution().col_value); e_chosen = [i for i in range(P) if x[i] > 0.5]
e_obj = score[e_chosen].sum()
info = h.getInfo()
print(json.dumps(dict(candidates=P, rows=rows, n=n, k=k,
    greedy_obj=round(g_obj, 3), exact_obj=round(e_obj, 3), gain_pct=round(100 * (e_obj - g_obj) / g_obj, 3),
    greedy_count=len(chosen), exact_count=len(e_chosen), shared_projects=len(set(chosen) & set(e_chosen)), greedy_ms=round(1000 * t_greedy, 1),
    exact_build_ms=round(1000 * t_build, 1), exact_solve_ms=round(1000 * t_solve, 1),
    status=h.modelStatusToString(h.getModelStatus()), nodes=info.mip_node_count,
    greedy_first=[seeds[i] for i in chosen[:3]])))
