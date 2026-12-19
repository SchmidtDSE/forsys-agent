-- The funnel as bars: planning units left after each screen.
WITH f AS ({{PLAN_FUNNEL}})
SELECT * FROM (VALUES
  (1, 'Planning units', (SELECT units FROM f)),
  (2, 'On the land planned', (SELECT in_land FROM f)),
  (3, 'Outside GAP 1–2 and wilderness', (SELECT permitted FROM f)),
  (4, 'Not recently burned', (SELECT unburned FROM f)),
  (5, 'Enough canopy (eligible)', (SELECT eligible FROM f)),
  (6, 'Valid project seeds', (SELECT seeds FROM f))
) AS t(ord, step, units)
ORDER BY ord
