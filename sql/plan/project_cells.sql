-- The Plan tab's map layer: the cells of the project areas sql/plan/projects.sql chooses,
-- with each area's rank. Stages 4-5 as in that file; keep the two in step.
WITH RECURSIVE u AS MATERIALIZED ({{PLAN_UNITS}}),
e AS MATERIALIZED (SELECT h0, h8, score FROM u WHERE eligible),
patch AS MATERIALIZED (
  SELECT s.h8 AS seed, SUM(x.score) AS patch_score
  FROM e s CROSS JOIN UNNEST(h3_grid_disk(s.h8, {{K}})) AS r(nb)
  JOIN e x ON x.h8 = r.nb
  GROUP BY s.h8 HAVING COUNT(*) = 1 + 3 * {{K}} * ({{K}} + 1)),
step AS (
  SELECT 1 AS proj, seed, [seed] AS claimed
  FROM (SELECT seed FROM patch ORDER BY patch_score DESC, seed LIMIT 1)
  UNION ALL
  SELECT s.proj + 1, nxt.seed, list_append(s.claimed, nxt.seed)
  FROM step s, LATERAL (
    SELECT p.seed FROM patch p
    WHERE NOT EXISTS (SELECT 1 FROM UNNEST(s.claimed) AS c(cs) WHERE h3_grid_distance(p.seed, cs) <= 2 * {{K}})
    ORDER BY p.patch_score DESC, p.seed LIMIT 1) nxt
  WHERE s.proj < {{N_PROJECTS}}),
cells AS (
  SELECT st.proj, r.nb AS h8
  FROM step st CROSS JOIN UNNEST(h3_grid_disk(st.seed, {{K}})) AS r(nb))
SELECT h8, proj FROM cells
