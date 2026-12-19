-- Burned acres by ignition year; a cell burned twice in one year counts once.
WITH f AS MATERIALIZED ({{FIRES}})
SELECT CAST(yr AS VARCHAR) AS year,
       COUNT(DISTINCT _cng_fid) AS n_fires,
       SUM(h3_cell_area(h10, 'km^2')) * 247.105 AS acres
FROM (SELECT DISTINCT yr, _cng_fid, h0, h10 FROM f)
GROUP BY yr ORDER BY yr
