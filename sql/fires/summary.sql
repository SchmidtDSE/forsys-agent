-- Fires counted, burned acres, and ground inside two or more perimeters.
WITH f AS MATERIALIZED ({{FIRES}}),
cells AS (SELECT h0, h10, COUNT(DISTINCT _cng_fid) AS n FROM f GROUP BY h0, h10)
SELECT (SELECT COUNT(DISTINCT _cng_fid) FROM f) AS n_fires,
       COALESCE(SUM(h3_cell_area(h10, 'km^2')), 0) * 247.105 AS burned_acres,
       COALESCE(SUM(h3_cell_area(h10, 'km^2')) FILTER (WHERE n > 1), 0) * 247.105 AS reburned_acres,
       COALESCE(SUM(h3_cell_area(h10, 'km^2')) FILTER (WHERE n > 1), 0) / NULLIF(SUM(h3_cell_area(h10, 'km^2')), 0) AS frac_reburned
FROM cells
