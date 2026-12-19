-- Wildfire Hazard Potential 2023 classes over the whole subject, burned or not.
-- WHP is native at res 9 (CONUS only); a subject indexed at res 10 is read through
-- its res-9 parents, one at res 8 through its res-8 cells.
WITH c AS MATERIALIZED (
  SELECT DISTINCT h0, h8::UBIGINT AS h8, h3_cell_to_parent(h10::UBIGINT, 9) AS h9 FROM ({{CELLS}})),
w AS (
  SELECT DISTINCT w.h0, w.h9, w.whp_class
  FROM read_parquet('s3://public-fire/whp-2023-classified-conus/hex/h0=*/data_0.parquet') w
  SEMI JOIN c ON w.h0 = c.h0 AND w.h8 = c.h8 AND (c.h9 IS NULL OR w.h9 = c.h9)
)
SELECT CASE whp_class WHEN 1 THEN 'Very low' WHEN 2 THEN 'Low' WHEN 3 THEN 'Moderate'
                      WHEN 4 THEN 'High' WHEN 5 THEN 'Very high' WHEN 6 THEN 'Non-burnable'
                      ELSE 'Water' END AS class,
       whp_class,
       SUM(h3_cell_area(h9, 'km^2')) * 247.105 AS acres,
       SUM(h3_cell_area(h9, 'km^2')) / SUM(SUM(h3_cell_area(h9, 'km^2'))) OVER () AS frac,
       SUM(SUM(h3_cell_area(h9, 'km^2')) FILTER (WHERE whp_class IN (4, 5))) OVER ()
         / SUM(SUM(h3_cell_area(h9, 'km^2'))) OVER () AS frac_high,
       SUM(SUM(h3_cell_area(h9, 'km^2')) FILTER (WHERE whp_class IN (4, 5))) OVER () * 247.105 AS high_acres
FROM w
GROUP BY whp_class
ORDER BY whp_class
