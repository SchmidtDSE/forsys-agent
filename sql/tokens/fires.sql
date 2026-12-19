-- One row per (fire, res-10 cell) for the fires the report counts, from the
-- MTBS perimeters (1984-2024, every state). A fire subject is that fire alone,
-- whatever its year or type. The United States is every fire of the chosen
-- types in the year window. Any other subject is those fires where they fall
-- in its cells; a subject indexed at res 8 (h10 null: states, counties,
-- HUC12s) matches on h8. The branches not taken fold away, so the United
-- States reads no subject cells.
SELECT f._cng_fid, year(f.Ig_Date) AS yr, f.Incid_Type, f.h0, f.h8, f.h10
FROM read_parquet('s3://public-fire/mtbs-perimeters-1984-2024/hex/h0=*/data_0.parquet') f
WHERE '{{KIND}}' = 'fire' AND f._cng_fid = TRY_CAST('{{ID}}' AS BIGINT)
UNION ALL
SELECT f._cng_fid, year(f.Ig_Date) AS yr, f.Incid_Type, f.h0, f.h8, f.h10
FROM read_parquet('s3://public-fire/mtbs-perimeters-1984-2024/hex/h0=*/data_0.parquet') f
WHERE '{{KIND}}' = 'region'
  AND f.Incid_Type IN ({{FIRE_TYPES}})
  AND year(f.Ig_Date) BETWEEN {{YEARS_MIN}} AND {{YEARS_MAX}}
UNION ALL
SELECT f._cng_fid, year(f.Ig_Date) AS yr, f.Incid_Type, f.h0, f.h8, f.h10
FROM read_parquet('s3://public-fire/mtbs-perimeters-1984-2024/hex/h0=*/data_0.parquet') f
SEMI JOIN ({{CELLS}}) c
  ON f.h0 = c.h0 AND f.h8 = c.h8 AND (c.h10 IS NULL OR f.h10 = c.h10)
WHERE '{{KIND}}' NOT IN ('fire', 'region')
  AND f.Incid_Type IN ({{FIRE_TYPES}})
  AND year(f.Ig_Date) BETWEEN {{YEARS_MIN}} AND {{YEARS_MAX}}
