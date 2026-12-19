-- What each wildfire product records for the same fires: events in the same years whose
-- footprint or point of origin falls on the burned ground.
WITH f AS MATERIALIZED ({{FIRES}}),
b AS MATERIALIZED (SELECT DISTINCT h0, h8, h10 FROM f),
b8 AS (SELECT DISTINCT h0, h8 FROM b),
yrs AS (SELECT MIN(yr) AS lo, MAX(yr) AS hi FROM f),
usgs AS (
  SELECT COUNT(DISTINCT _cng_fid) AS n
  FROM read_parquet('s3://public-fire/usgs-fires-2021/combined/hex/h0=*/data_0.parquet') u
  SEMI JOIN b8 ON u.h0 = b8.h0 AND u.h8 = b8.h8
  WHERE u.Fire_Year BETWEEN (SELECT lo FROM yrs) AND (SELECT hi FROM yrs)
),
fired AS (
  SELECT COUNT(DISTINCT id) AS n
  FROM read_parquet('s3://public-fire/fired-events-2001-2021/hex/h0=*/data_0.parquet') e
  SEMI JOIN b8 ON e.h0 = b8.h0 AND e.h8 = b8.h8
  WHERE e.ig_year BETWEEN (SELECT lo FROM yrs) AND (SELECT hi FROM yrs)
),
fod AS (
  SELECT COUNT(DISTINCT FOD_ID) AS n,
         COUNT(DISTINCT FOD_ID) FILTER (WHERE NWCG_CAUSE_CLASSIFICATION = 'Human') AS n_human
  FROM read_parquet('s3://public-fire/fpa-fod-1992-2024/hex/h0=*/data_0.parquet') o
  SEMI JOIN b ON o.h0 = b.h0 AND o.h10 = b.h10
  WHERE o.FIRE_YEAR BETWEEN (SELECT lo FROM yrs) AND (SELECT hi FROM yrs)
),
ics AS (
  SELECT COUNT(DISTINCT INCIDENT_ID) AS n
  FROM read_parquet('s3://public-fire/ics-209-plus-1999-2020/wf-incidents/hex/h0=*/data_0.parquet') i
  SEMI JOIN b8 ON i.h0 = b8.h0 AND i.h8 = b8.h8
  WHERE i.START_YEAR BETWEEN (SELECT lo FROM yrs) AND (SELECT hi FROM yrs)
)
SELECT 'MTBS perimeters' AS product, '1984–2024' AS years, (SELECT COUNT(DISTINCT _cng_fid) FROM f) AS records,
       'Large fires mapped from Landsat, with burn severity; the fires this report counts' AS what
UNION ALL SELECT 'USGS combined perimeters', '1878–2020', (SELECT n FROM usgs), 'Perimeters merged from dozens of federal, state and local sources, small fires included'
UNION ALL SELECT 'FIRED events', '2001 to May 2021', (SELECT n FROM fired), 'Daily MODIS burned-area events, with spread rate and duration'
UNION ALL SELECT 'FPA-FOD ignitions', '1992–2024', (SELECT n FROM fod), 'Reported ignitions on the burned ground; ' || (SELECT n_human FROM fod) || ' human-caused'
UNION ALL SELECT 'ICS-209-PLUS incidents', '1999–2020', (SELECT n FROM ics), 'Incident reports: structures, fatalities, evacuations and cost'
