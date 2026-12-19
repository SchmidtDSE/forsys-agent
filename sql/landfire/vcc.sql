-- LANDFIRE 2024 Vegetation Condition Class on burned ground: departure of today's
-- vegetation from its historical (pre-settlement fire regime) condition. Water,
-- snow, developed, barren and agricultural land is not rated and is left out of the shares.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h10::UBIGINT AS h10 FROM ({{FIRES}})),
v AS (
  SELECT l.vcc, h3_cell_area(l.h10::UBIGINT, 'km^2') AS km2
  FROM read_parquet('s3://public-landfire/landfire-2024-vcc/hex/h0=*/data_0.parquet', hive_partitioning = true) l
  SEMI JOIN b ON l.h0 = b.h0 AND l.h10::UBIGINT = b.h10
  WHERE l.vcc BETWEEN 1 AND 6
)
SELECT CASE vcc WHEN 1 THEN 'I.A  very low (0–16%)' WHEN 2 THEN 'I.B  low (17–33%)'
                WHEN 3 THEN 'II.A  moderate to low (34–50%)' WHEN 4 THEN 'II.B  moderate to high (51–66%)'
                WHEN 5 THEN 'III.A  high (67–83%)' ELSE 'III.B  very high (84–100%)' END AS departure,
       vcc,
       SUM(km2) * 247.105 AS acres,
       SUM(km2) / SUM(SUM(km2)) OVER () AS frac,
       SUM(SUM(km2) FILTER (WHERE vcc >= 5)) OVER () / SUM(SUM(km2)) OVER () AS frac_high
FROM v
GROUP BY vcc
ORDER BY vcc
