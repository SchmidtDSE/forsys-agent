-- Burned ground by the manager in PAD-US 4.1 Fee (land ownership, which does not
-- overlap itself). Ground in no fee area is mostly private land.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h10 FROM ({{FIRES}})),
p AS (
  SELECT p.h0, p.h10, ANY_VALUE(p.Mang_Name) AS manager
  FROM read_parquet('s3://public-padus/padus-4-1/fee/hex/h0=*/data_0.parquet') p
  SEMI JOIN b ON p.h0 = b.h0 AND p.h10 = b.h10
  GROUP BY 1, 2
)
SELECT COALESCE(p.manager, 'Not in PAD-US (mostly private)') AS manager,
       SUM(h3_cell_area(b.h10, 'km^2')) * 247.105 AS acres
FROM b LEFT JOIN p ON p.h0 = b.h0 AND p.h10 = b.h10
GROUP BY 1 ORDER BY acres DESC
