-- What the burned ground that was forest before its fire is mapped as in 2025.
-- Each burned res-10 cell, dated by its latest fire in the report's window, with the
-- last Annual NLCD map year before that fire. Fires before 1986 have no pre-fire map and
-- fires in 2025 no post-fire one, so both are left out.
WITH b AS MATERIALIZED (SELECT h0, h10::UBIGINT AS h10, MAX(yr) AS yr FROM ({{FIRES}}) GROUP BY 1, 2),
bc AS MATERIALIZED (
  SELECT *, list_max(list_filter([1985, 1990, 1994, 1996, 1998, 2000, 2001, 2005, 2010, 2015, 2016, 2017,
                                  2018, 2019, 2020, 2021, 2022, 2023, 2024], x -> x < yr)) AS pre
  FROM b WHERE yr BETWEEN 1986 AND 2024),
n AS (
  SELECT n.year, n.h0, n.h10, n.nlcd::INTEGER AS nlcd
  FROM read_parquet('s3://public-land-cover/nlcd/hex/year=*/h0=*/data_0.parquet', hive_partitioning = true) n
  SEMI JOIN bc ON n.h0 = bc.h0 AND n.h10 = bc.h10
  WHERE n.year IN (SELECT DISTINCT pre FROM bc) OR n.year = 2025),
j AS (
  SELECT h3_cell_area(bc.h10, 'km^2') AS km2, p.nlcd AS before, a.nlcd AS now
  FROM bc JOIN n p ON p.h0 = bc.h0 AND p.h10 = bc.h10 AND p.year = bc.pre
          JOIN n a ON a.h0 = bc.h0 AND a.h10 = bc.h10 AND a.year = 2025)
SELECT CASE WHEN now IN (41, 42, 43) THEN 'Forest'
            WHEN now = 52 THEN 'Shrub'
            WHEN now = 71 THEN 'Grassland'
            WHEN now BETWEEN 21 AND 24 THEN 'Developed'
            WHEN now = 31 THEN 'Barren'
            WHEN now IN (81, 82) THEN 'Agriculture'
            ELSE 'Water or wetland' END AS cover,
       SUM(km2) * 247.105 AS acres
FROM j WHERE before IN (41, 42, 43)
GROUP BY 1 ORDER BY acres DESC
