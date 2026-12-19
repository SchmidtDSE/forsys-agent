-- Burned acres by state, for the United States. States are indexed at res 8, so a
-- burned res-10 cell takes the state of its res-8 parent.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h8, h10 FROM ({{FIRES}})),
s AS (
  SELECT DISTINCT s.h0, s.h8, s.NAME
  FROM read_parquet('s3://public-census/census-2024/state/hex/h0=*/data_0.parquet') s
  SEMI JOIN b ON s.h0 = b.h0 AND s.h8 = b.h8
)
SELECT s.NAME AS state, SUM(h3_cell_area(b.h10, 'km^2')) * 247.105 AS acres
FROM b JOIN s ON s.h0 = b.h0 AND s.h8 = b.h8
GROUP BY 1 ORDER BY acres DESC
