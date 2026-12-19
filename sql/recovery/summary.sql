-- Forest before each fire and in 2025 on the burned ground (Annual NLCD forest = classes 41-43).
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
SELECT SUM(km2) FILTER (WHERE before IN (41, 42, 43)) / SUM(km2) AS frac_forest_before,
       SUM(km2) FILTER (WHERE now IN (41, 42, 43)) / SUM(km2) AS frac_forest_now,
       SUM(km2) FILTER (WHERE before IN (41, 42, 43) AND now NOT IN (41, 42, 43))
         / NULLIF(SUM(km2) FILTER (WHERE before IN (41, 42, 43)), 0) AS frac_forest_lost,
       SUM(km2) FILTER (WHERE before IN (41, 42, 43) AND now NOT IN (41, 42, 43)) * 247.105 AS acres_forest_lost,
       SUM(km2) * 247.105 AS acres_compared
FROM j
