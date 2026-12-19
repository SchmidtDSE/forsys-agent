-- Wildfire Risk to Communities v2 over the subject, at res 8 (CONUS): the area-weighted
-- mean annual burn probability and conditional flame length, and the share of the
-- subject's ground where housing-unit risk is mapped (housing density above zero).
WITH c AS MATERIALIZED (SELECT DISTINCT h0, h8::UBIGINT AS h8 FROM ({{CELLS}})),
bp AS (SELECT b.h0, b.h8, AVG(b.bp) AS bp
       FROM read_parquet('s3://public-fire/wrc-2-bp-conus/hex/h0=*/data_0.parquet') b
       SEMI JOIN c ON b.h0 = c.h0 AND b.h8 = c.h8 GROUP BY 1, 2),
cfl AS (SELECT f.h0, f.h8, AVG(f.cfl) AS cfl
        FROM read_parquet('s3://public-fire/wrc-2-cfl-conus/hex/h0=*/data_0.parquet') f
        SEMI JOIN c ON f.h0 = c.h0 AND f.h8 = c.h8 GROUP BY 1, 2),
hr AS (SELECT DISTINCT r.h0, r.h8
       FROM read_parquet('s3://public-fire/wrc-2-pa-hurisk-conus/hex/h0=*/data_0.parquet') r
       SEMI JOIN c ON r.h0 = c.h0 AND r.h8 = c.h8
       WHERE r.hurisk > 0)
SELECT AVG(bp.bp) AS mean_bp,
       AVG(cfl.cfl) AS mean_cfl,
       COUNT(hr.h8) / COUNT(*)::DOUBLE AS frac_housing,
       COUNT(*) FILTER (WHERE bp.bp IS NOT NULL) / COUNT(*)::DOUBLE AS frac_mapped
FROM c
LEFT JOIN bp ON bp.h0 = c.h0 AND bp.h8 = c.h8
LEFT JOIN cfl ON cfl.h0 = c.h0 AND cfl.h8 = c.h8
LEFT JOIN hr ON hr.h0 = c.h0 AND hr.h8 = c.h8
