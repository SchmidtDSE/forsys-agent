-- Housing units (2020 Census) in the WUI census blocks the fires burned into. A block
-- counts whole once any part of it burned, so this is homes near the fires, not homes
-- inside perimeters, and not homes lost.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h10 FROM ({{FIRES}}))
SELECT COUNT(*) AS n_blocks, SUM(HU2020) AS housing_units, SUM(POP2020) AS population
FROM (
  SELECT DISTINCT w._cng_fid, w.HU2020, w.POP2020
  FROM read_parquet('s3://public-wui/wui-2020/hex/h0=*/data_0.parquet') w
  SEMI JOIN b ON w.h0 = b.h0 AND w.h10 = b.h10
  WHERE w.WUIFLAG2020 IN (1, 2)
)
