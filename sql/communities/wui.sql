-- Burned ground by SILVIS 2020 wildland-urban interface class. The WUI is mapped by
-- census block; a res-10 cell takes the class of the block it falls in.
WITH b AS MATERIALIZED (SELECT DISTINCT h0, h10 FROM ({{FIRES}})),
w AS (
  SELECT w.h0, w.h10, ANY_VALUE(w.WUIFLAG2020) AS flag, ANY_VALUE(w.WUICLASS2020) AS cls
  FROM read_parquet('s3://public-wui/wui-2020/hex/h0=*/data_0.parquet') w
  SEMI JOIN b ON w.h0 = b.h0 AND w.h10 = b.h10
  GROUP BY 1, 2
),
j AS (SELECT h3_cell_area(b.h10, 'km^2') AS km2, w.flag, w.cls FROM b LEFT JOIN w ON w.h0 = b.h0 AND w.h10 = b.h10)
SELECT CASE WHEN flag = 1 THEN 'Intermix (homes among wildland vegetation)'
            WHEN flag = 2 THEN 'Interface (homes next to wildland vegetation)'
            WHEN cls LIKE 'Uninhabited%' THEN 'Uninhabited'
            WHEN cls = 'Water' THEN 'Water'
            WHEN cls IS NULL THEN 'Not mapped'
            ELSE 'Inhabited, not WUI' END AS wui,
       SUM(km2) * 247.105 AS acres,
       SUM(km2) / SUM(SUM(km2)) OVER () AS frac,
       SUM(SUM(km2) FILTER (WHERE flag IN (1, 2))) OVER () / SUM(SUM(km2)) OVER () AS frac_wui,
       SUM(SUM(km2) FILTER (WHERE flag IN (1, 2))) OVER () * 247.105 AS wui_acres
FROM j GROUP BY 1 ORDER BY acres DESC
