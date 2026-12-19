-- Burned ground that had a completed fuel treatment in the ten years before its fire,
-- from the TWIG interagency index (FACTS, NFPORS, NASF and IFPRS), and the share of
-- each that burned at high severity. Each burned res-10 cell is dated by its latest
-- fire in the window. Unplanned ignitions (managed wildfire) are not counted as
-- treatments. A treatment polygon marks where work was recorded, not how complete it
-- was, and records before about 2000 are sparse.
WITH b AS MATERIALIZED (SELECT h0, h10, MAX(yr) AS yr FROM ({{FIRES}}) GROUP BY 1, 2),
t AS MATERIALIZED (
  SELECT t.h0, t.h10, t.twig_category, year(t.treatment_date) AS tyr
  FROM read_parquet('s3://public-fire/twig-treatment-index-2026-08/hex/h0=*/data_0.parquet') t
  SEMI JOIN b ON t.h0 = b.h0 AND t.h10 = b.h10
  WHERE t.status = 'Completed' AND t.twig_category <> 'Unplanned Ignition'
),
tb AS (
  SELECT b.h0, b.h10, b.yr,
         bool_or(t.tyr BETWEEN b.yr - 10 AND b.yr - 1) AS treated
  FROM b LEFT JOIN t ON t.h0 = b.h0 AND t.h10 = b.h10
  GROUP BY 1, 2, 3
),
sev AS (
  SELECT severity, frac, h0, h10, year FROM read_parquet('s3://public-fire/mtbs-severity-1984-2024-conus/hex-fractions/year=*/h0=*/data_0.parquet', hive_partitioning = true)
  UNION ALL
  SELECT severity, frac, h0, h10, year FROM read_parquet('s3://public-fire/mtbs-severity-1984-2024-ak/hex-fractions/year=*/h0=*/data_0.parquet', hive_partitioning = true)
),
s AS (
  SELECT tb.h0, tb.h10,
         SUM(m.frac) FILTER (WHERE m.severity = 4) AS high,
         SUM(m.frac) FILTER (WHERE m.severity BETWEEN 1 AND 4) AS mapped
  FROM tb JOIN sev m ON m.h0 = tb.h0 AND m.h10 = tb.h10 AND m.year = tb.yr
  WHERE m.year BETWEEN (SELECT MIN(yr) FROM b) AND (SELECT MAX(yr) FROM b)
  GROUP BY 1, 2
)
SELECT CASE WHEN tb.treated THEN 'Treated in the 10 years before' ELSE 'Not treated' END AS ground,
       SUM(h3_cell_area(tb.h10, 'km^2')) * 247.105 AS acres,
       SUM(h3_cell_area(tb.h10, 'km^2')) / SUM(SUM(h3_cell_area(tb.h10, 'km^2'))) OVER () AS frac,
       SUM(COALESCE(s.high, 0) * h3_cell_area(tb.h10, 'km^2')) / NULLIF(SUM(COALESCE(s.mapped, 0) * h3_cell_area(tb.h10, 'km^2')), 0) AS frac_high
FROM tb LEFT JOIN s ON s.h0 = tb.h0 AND s.h10 = tb.h10
GROUP BY 1 ORDER BY 1 DESC
