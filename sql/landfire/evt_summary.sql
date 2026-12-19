-- Shares of burned ground in a few LANDFIRE 2024 vegetation groups that matter after fire.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h10::UBIGINT AS h10 FROM ({{FIRES}})),
legend AS (
  SELECT VALUE::INTEGER AS evt, EVT_PHYS AS phys, EVT_LF AS lifeform
  FROM read_csv('https://s3-west.nrp-nautilus.io/public-landfire/raw/landfire-2024/EVT/LF2024_EVT.csv', all_varchar = true)
  WHERE VALUE NOT LIKE '-%'
),
v AS (
  SELECT l.evt, h3_cell_area(l.h10::UBIGINT, 'km^2') AS km2
  FROM read_parquet('s3://public-landfire/landfire-2024-evt/hex/h0=*/data_0.parquet', hive_partitioning = true) l
  SEMI JOIN b ON l.h0 = b.h0 AND l.h10::UBIGINT = b.h10
)
SELECT SUM(km2) FILTER (WHERE g.lifeform = 'Tree') / SUM(km2) AS frac_tree,
       SUM(km2) FILTER (WHERE g.lifeform IN ('Shrub', 'Herb')) / SUM(km2) AS frac_shrub_herb,
       SUM(km2) FILTER (WHERE g.phys LIKE 'Exotic%') / SUM(km2) AS frac_exotic,
       SUM(km2) FILTER (WHERE g.phys LIKE 'Exotic%') * 247.105 AS acres_exotic
FROM v LEFT JOIN legend g USING (evt)
