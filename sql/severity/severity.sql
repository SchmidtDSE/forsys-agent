-- MTBS burn severity on each burned cell in the year its fire burned, from the
-- conterminous and Alaska mosaics. MTBS maps only the fires it has perimeters for,
-- but not every one of them has a severity mosaic, and Hawaii and Puerto Rico have none.
WITH f AS MATERIALIZED (SELECT DISTINCT h0, h10, yr FROM ({{FIRES}})),
yrs AS (SELECT MIN(yr) AS lo, MAX(yr) AS hi FROM f),
sev AS (
  SELECT severity, frac, h0, h10, year FROM read_parquet('s3://public-fire/mtbs-severity-1984-2024-conus/hex-fractions/year=*/h0=*/data_0.parquet', hive_partitioning = true)
  UNION ALL
  SELECT severity, frac, h0, h10, year FROM read_parquet('s3://public-fire/mtbs-severity-1984-2024-ak/hex-fractions/year=*/h0=*/data_0.parquet', hive_partitioning = true)
),
m AS (
  SELECT m.severity, SUM(m.frac * h3_cell_area(m.h10, 'km^2')) * 247.105 AS acres
  FROM sev m
  JOIN f ON m.h0 = f.h0 AND m.h10 = f.h10 AND m.year = f.yr
  WHERE m.year BETWEEN (SELECT lo FROM yrs) AND (SELECT hi FROM yrs)
    AND m.severity BETWEEN 1 AND 5
  GROUP BY m.severity
),
burned AS (SELECT SUM(h3_cell_area(h10, 'km^2')) * 247.105 AS acres FROM (SELECT DISTINCT h0, h10 FROM f))
SELECT CASE severity WHEN 1 THEN 'Unburned to low' WHEN 2 THEN 'Low' WHEN 3 THEN 'Moderate'
                     WHEN 4 THEN 'High' WHEN 5 THEN 'Increased greenness' END AS class,
       severity, acres,
       acres / NULLIF((SELECT SUM(acres) FROM m WHERE severity BETWEEN 1 AND 4), 0) AS frac_of_mapped,
       (SELECT SUM(acres) FROM m) / NULLIF((SELECT acres FROM burned), 0) AS frac_mapped,
       (SELECT SUM(acres) FROM m WHERE severity = 4) AS high_acres,
       (SELECT SUM(acres) FROM m WHERE severity = 4) / NULLIF((SELECT SUM(acres) FROM m WHERE severity BETWEEN 1 AND 4), 0) AS frac_high
FROM m ORDER BY severity
