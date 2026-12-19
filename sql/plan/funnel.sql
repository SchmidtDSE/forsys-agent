-- The ForSys funnel for the planning area: units, the screens that remove them, and the
-- seeds whose full k-ring is eligible. The land split is for the whole planning area.
WITH u AS MATERIALIZED ({{PLAN_UNITS}}),
e AS (SELECT h8 FROM u WHERE eligible),
seeds AS (
  SELECT s.h8 FROM e s CROSS JOIN UNNEST(h3_grid_disk(s.h8, {{K}})) AS r(nb)
  JOIN e x ON x.h8 = r.nb
  GROUP BY s.h8 HAVING COUNT(*) = 1 + 3 * {{K}} * ({{K}} + 1))
SELECT COUNT(*) AS units,
       SUM(h3_cell_area(h8, 'km^2')) * 247.105 AS acres,
       COUNT(*) FILTER (WHERE in_land) AS in_land,
       COUNT(*) FILTER (WHERE in_land AND permitted) AS permitted,
       COUNT(*) FILTER (WHERE in_land AND permitted AND NOT burned) AS unburned,
       COUNT(*) FILTER (WHERE eligible) AS eligible,
       SUM(h3_cell_area(h8, 'km^2')) FILTER (WHERE eligible) * 247.105 AS eligible_acres,
       (SELECT COUNT(*) FROM seeds) AS seeds,
       COUNT(*) FILTER (WHERE gap3 AND NOT gap1 AND NOT gap2) / NULLIF(COUNT(*), 0)::DOUBLE AS frac_gap3,
       COUNT(*) FILTER (WHERE gap1 OR gap2) / NULLIF(COUNT(*), 0)::DOUBLE AS frac_gap12,
       COUNT(*) FILTER (WHERE not_padus) / NULLIF(COUNT(*), 0)::DOUBLE AS frac_private
FROM u
