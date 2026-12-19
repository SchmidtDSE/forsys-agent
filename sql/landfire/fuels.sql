-- Surface fuels (LANDFIRE 2024, 40 Scott and Burgan models, grouped by the fuel that
-- carries fire) on the subject's ground inside no MTBS perimeter since 1984, beside the
-- ground that burned in the window. Non-burnable classes are shown but kept out of
-- the share of burnable ground. A subject indexed at res 8 (state, county) is read
-- at res 10 through its res-8 cells.
WITH c AS MATERIALIZED (SELECT DISTINCT h0, h8::UBIGINT AS h8, h10::UBIGINT AS h10 FROM ({{CELLS}})),
c8 AS MATERIALIZED (SELECT DISTINCT h0, h8 FROM c),
burned_any AS MATERIALIZED (
  SELECT DISTINCT f.h0, f.h10
  FROM read_parquet('s3://public-fire/mtbs-perimeters-1984-2024/hex/h0=*/data_0.parquet') f
  SEMI JOIN c8 ON f.h0 = c8.h0 AND f.h8 = c8.h8
),
burned_win AS MATERIALIZED (SELECT DISTINCT h0, h10::UBIGINT AS h10 FROM ({{FIRES}})),
l AS (
  SELECT l.fbfm40 AS m, l.h0, l.h10::UBIGINT AS h10
  FROM read_parquet('s3://public-landfire/landfire-2024-fbfm40/hex/h0=*/data_0.parquet', hive_partitioning = true) l
  SEMI JOIN c ON l.h0 = c.h0 AND l.h8::UBIGINT = c.h8 AND (c.h10 IS NULL OR l.h10::UBIGINT = c.h10)
),
v AS (
  SELECT l.m, h3_cell_area(l.h10, 'km^2') AS km2, a.h10 IS NOT NULL AS burned_since_1984, w.h10 IS NOT NULL AS burned_in_window
  FROM l
  LEFT JOIN burned_any a ON a.h0 = l.h0 AND a.h10 = l.h10
  LEFT JOIN burned_win w ON w.h0 = l.h0 AND w.h10 = l.h10
),
g AS (
  SELECT CASE WHEN m BETWEEN 101 AND 109 THEN 'Grass'
              WHEN m BETWEEN 121 AND 124 THEN 'Grass-shrub'
              WHEN m BETWEEN 141 AND 149 THEN 'Shrub'
              WHEN m BETWEEN 161 AND 165 THEN 'Timber understory'
              WHEN m BETWEEN 181 AND 189 THEN 'Timber litter'
              WHEN m BETWEEN 201 AND 204 THEN 'Slash and blowdown'
              ELSE 'Non-burnable' END AS fuel,
         MIN(m) AS ord,
         SUM(km2) FILTER (WHERE NOT burned_since_1984) * 247.105 AS acres_unburned,
         SUM(km2) FILTER (WHERE burned_in_window) * 247.105 AS acres_burned
  FROM v GROUP BY 1
)
SELECT fuel, ord, acres_unburned, acres_burned,
       CASE WHEN fuel <> 'Non-burnable' THEN acres_unburned / SUM(acres_unburned) FILTER (WHERE fuel <> 'Non-burnable') OVER () END AS frac_unburned
FROM g
ORDER BY CASE fuel WHEN 'Non-burnable' THEN 999 ELSE ord END
