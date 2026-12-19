-- ForSys stages 4-5: every eligible unit scored as the seed of a k-ring project area
-- (kept only when its whole ring is eligible), then greedy selection: take the best
-- seed, reject every seed within 2k grid steps (whose ring would overlap), repeat.
-- A recursive CTE carrying the chosen seeds does the whole sequence in one statement.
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
  FROM step st CROSS JOIN UNNEST(h3_grid_disk(st.seed, {{K}})) AS r(nb)),
twig AS MATERIALIZED (
  SELECT DISTINCT t.h0, t.h8
  FROM read_parquet('s3://public-fire/twig-treatment-index-2026-08/hex/h0=*/data_0.parquet') t
  SEMI JOIN (SELECT DISTINCT h3_cell_to_parent(h8, 0)::BIGINT AS h0, h8 FROM cells) c ON t.h0 = c.h0 AND t.h8 = c.h8
  WHERE t.status = 'Completed' AND t.twig_category <> 'Unplanned Ignition'
    AND year(t.treatment_date) >= 2015)
SELECT st.proj,
       round(p.patch_score, 2) AS patch_score,
       round(h3_cell_to_lat(st.seed), 4) AS lat,
       round(h3_cell_to_lng(st.seed), 4) AS lng,
       SUM(h3_cell_area(c.h8, 'km^2')) * 247.105 AS acres,
       AVG(x.nbr_hu_den) AS hu_den_nearby,
       AVG(x.whp) AS whp,
       SUM(x.carbon_mg) AS carbon_mg,
       AVG(x.cc) AS canopy,
       COUNT(t.h8) / COUNT(*)::DOUBLE AS frac_treated_since_2015,
       h3_h3_to_string(st.seed) AS seed
FROM step st
JOIN patch p ON p.seed = st.seed
JOIN cells c ON c.proj = st.proj
JOIN u x ON x.h8 = c.h8
LEFT JOIN twig t ON t.h8 = c.h8 AND t.h0 = h3_cell_to_parent(c.h8, 0)::BIGINT
GROUP BY st.proj, p.patch_score, st.seed
ORDER BY st.proj
