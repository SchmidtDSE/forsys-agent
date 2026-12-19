-- Burned acres by MTBS incident type. A cell inside fires of two types counts in both.
WITH f AS MATERIALIZED ({{FIRES}})
SELECT Incid_Type AS type,
       COUNT(DISTINCT _cng_fid) AS n_fires,
       SUM(h3_cell_area(h10, 'km^2')) * 247.105 AS acres
FROM (SELECT DISTINCT Incid_Type, _cng_fid, h0, h10 FROM f)
GROUP BY 1 ORDER BY acres DESC
