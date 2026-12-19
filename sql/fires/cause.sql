-- Cause, from FPA-FOD (1992-2024); MTBS records none. For one fire, the FPA-FOD record
-- linked to it by its MTBS event id. For any other subject, the ignition points that
-- fall on the burned ground in the same years, each counted once.
WITH f AS MATERIALIZED ({{FIRES}}),
b AS MATERIALIZED (SELECT DISTINCT h0, h10 FROM f),
yrs AS (SELECT MIN(yr) AS lo, MAX(yr) AS hi FROM f),
own AS (
  SELECT DISTINCT o.FOD_ID, o.NWCG_CAUSE_CLASSIFICATION AS c
  FROM read_parquet('https://s3-west.nrp-nautilus.io/public-fire/fpa-fod-1992-2024.parquet') o
  WHERE '{{KIND}}' = 'fire'
    AND o.MTBS_ID = (SELECT Event_ID FROM read_parquet('https://s3-west.nrp-nautilus.io/public-fire/mtbs-perimeters-1984-2024.parquet')
                     WHERE _cng_fid = TRY_CAST('{{ID}}' AS BIGINT))
),
pts AS (
  SELECT DISTINCT o.FOD_ID, o.NWCG_CAUSE_CLASSIFICATION AS c
  FROM read_parquet('s3://public-fire/fpa-fod-1992-2024/hex/h0=*/data_0.parquet') o
  SEMI JOIN b ON o.h0 = b.h0 AND o.h10 = b.h10
  WHERE '{{KIND}}' <> 'fire'
    AND o.FIRE_YEAR BETWEEN (SELECT lo FROM yrs) AND (SELECT hi FROM yrs)
)
SELECT COALESCE(c, 'Missing data/not specified/undetermined') AS cause, COUNT(*) AS n_ignitions
FROM (SELECT * FROM own UNION ALL SELECT * FROM pts)
GROUP BY 1 ORDER BY n_ignitions DESC
