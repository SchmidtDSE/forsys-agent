-- ICS-209-PLUS incident reports (1999-2020) whose point of origin falls on the burned
-- ground (joined at res 8) in the years the counted fires burned.
WITH f AS MATERIALIZED ({{FIRES}}),
b8 AS MATERIALIZED (SELECT DISTINCT h0, h8 FROM f),
yrs AS (SELECT MIN(yr) AS lo, MAX(yr) AS hi FROM f)
SELECT COUNT(*) AS n_incidents,
       CAST(COALESCE(SUM(STR_DESTROYED_TOTAL), 0) AS BIGINT) AS destroyed,
       CAST(COALESCE(SUM(STR_DESTROYED_RES_TOTAL), 0) AS BIGINT) AS destroyed_res,
       CAST(COALESCE(SUM(FATALITIES), 0) AS BIGINT) AS fatalities,
       CAST(COALESCE(SUM(PEAK_EVACUATIONS), 0) AS BIGINT) AS evacuations
FROM (SELECT DISTINCT INCIDENT_ID, STR_DESTROYED_TOTAL, STR_DESTROYED_RES_TOTAL, FATALITIES, PEAK_EVACUATIONS
      FROM read_parquet('s3://public-fire/ics-209-plus-1999-2020/wf-incidents/hex/h0=*/data_0.parquet') i
      SEMI JOIN b8 ON i.h0 = b8.h0 AND i.h8 = b8.h8
      WHERE i.START_YEAR BETWEEN (SELECT lo FROM yrs) AND (SELECT hi FROM yrs))
