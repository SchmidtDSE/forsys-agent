-- The treatments themselves: burned ground with a completed treatment of each kind in
-- the ten years before its fire. A cell counts once per kind, however many treatments
-- of that kind it had; ground treated more than one way counts under each.
WITH b AS MATERIALIZED (SELECT h0, h10, MAX(yr) AS yr FROM ({{FIRES}}) GROUP BY 1, 2),
t AS (
  SELECT DISTINCT b.h0, b.h10, t.twig_category AS category
  FROM read_parquet('s3://public-fire/twig-treatment-index-2026-08/hex/h0=*/data_0.parquet') t
  JOIN b ON t.h0 = b.h0 AND t.h10 = b.h10
  WHERE t.status = 'Completed' AND t.twig_category <> 'Unplanned Ignition'
    AND year(t.treatment_date) BETWEEN b.yr - 10 AND b.yr - 1
)
SELECT category, SUM(h3_cell_area(h10, 'km^2')) * 247.105 AS acres
FROM t GROUP BY 1 ORDER BY acres DESC
