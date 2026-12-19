-- LANDFIRE 2024 Existing Vegetation Type on burned ground, rolled up to its
-- physiognomy (conifer, hardwood, shrubland, exotic herbaceous, ...). The hex
-- holds the dominant type in each resolution-10 cell; each burned cell counts once.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h10::UBIGINT AS h10 FROM ({{FIRES}})),
legend AS (
  SELECT VALUE::INTEGER AS evt, EVT_PHYS AS phys, EVT_LF AS lifeform
  FROM read_csv('https://s3-west.nrp-nautilus.io/public-landfire/raw/landfire-2024/EVT/LF2024_EVT.csv', all_varchar = true)
  WHERE VALUE NOT LIKE '-%'
),
v AS (
  SELECT l.evt, l.h10::UBIGINT AS h10
  FROM read_parquet('s3://public-landfire/landfire-2024-evt/hex/h0=*/data_0.parquet', hive_partitioning = true) l
  SEMI JOIN b ON l.h0 = b.h0 AND l.h10::UBIGINT = b.h10
)
SELECT CASE WHEN g.phys LIKE 'Developed%' THEN 'Developed'
            WHEN g.phys LIKE 'Quarries%' THEN 'Barren'
            ELSE COALESCE(g.phys, 'Not mapped') END AS vegetation,
       SUM(h3_cell_area(v.h10, 'km^2')) * 247.105 AS acres,
       SUM(h3_cell_area(v.h10, 'km^2')) / SUM(SUM(h3_cell_area(v.h10, 'km^2'))) OVER () AS frac
FROM v LEFT JOIN legend g USING (evt)
GROUP BY 1
ORDER BY acres DESC
