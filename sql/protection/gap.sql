-- Burned ground by PAD-US 4.1 protection status. Protection for biodiversity (GAP 1-2)
-- comes from the Combined layer, where designations such as wilderness overlay fee
-- ownership. Everything else comes from the Fee layer: Combined also holds national
-- forest proclamation boundaries, which cover private inholdings as GAP 4, so ground
-- outside every fee area is counted as private rather than as GAP 4.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h10 FROM ({{FIRES}})),
c AS (
  SELECT DISTINCT p.h0, p.h10
  FROM read_parquet('s3://public-padus/padus-4-1/combined/hex/h0=*/data_0.parquet') p
  SEMI JOIN b ON p.h0 = b.h0 AND p.h10 = b.h10
  WHERE p.GAP_Sts IN ('1', '2')
),
f AS (
  SELECT p.h0, p.h10, MIN(p.GAP_Sts) AS gap
  FROM read_parquet('s3://public-padus/padus-4-1/fee/hex/h0=*/data_0.parquet') p
  SEMI JOIN b ON p.h0 = b.h0 AND p.h10 = b.h10
  GROUP BY 1, 2
),
w AS (
  SELECT h3_cell_area(b.h10, 'km^2') AS km2,
         CASE WHEN c.h10 IS NOT NULL OR f.gap IN ('1', '2') THEN '12' ELSE f.gap END AS gap
  FROM b LEFT JOIN c ON c.h0 = b.h0 AND c.h10 = b.h10
         LEFT JOIN f ON f.h0 = b.h0 AND f.h10 = b.h10
)
SELECT COALESCE(SUM(km2) FILTER (WHERE gap = '12'), 0) / NULLIF(SUM(km2), 0) AS frac_gap12,
       COALESCE(SUM(km2) FILTER (WHERE gap = '3'), 0) / NULLIF(SUM(km2), 0) AS frac_gap3,
       COALESCE(SUM(km2) FILTER (WHERE gap = '4'), 0) / NULLIF(SUM(km2), 0) AS frac_gap4,
       COALESCE(SUM(km2) FILTER (WHERE gap IS NULL), 0) / NULLIF(SUM(km2), 0) AS frac_none,
       COALESCE(SUM(km2) FILTER (WHERE gap = '12'), 0) * 247.105 AS gap12_acres,
       COALESCE(SUM(km2) FILTER (WHERE gap = '3'), 0) * 247.105 AS gap3_acres,
       COALESCE(SUM(km2) FILTER (WHERE gap = '4'), 0) * 247.105 AS gap4_acres,
       COALESCE(SUM(km2) FILTER (WHERE gap IS NULL), 0) * 247.105 AS none_acres
FROM w
