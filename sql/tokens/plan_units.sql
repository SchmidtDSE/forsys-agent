-- ForSys stages 1-3 as one table: a row per res-8 planning unit (about 182 acres) in
-- the subject, with its screens and its weighted priority score.
--   land       PAD-US Fee for ownership: GAP 3 (multiple use), and no fee area at all
--              (mostly private). PAD-US Combined for the screens: GAP 1 or
--              wilderness-like designations (no mechanical treatment) and GAP 2. A unit
--              touching any GAP 1 or 2 ground is screened out whole, which is conservative.
--   burned     inside an MTBS perimeter (any type) since {{BURN_SINCE}}: fuel already reduced.
--   canopy     LANDFIRE 2024 forest canopy cover, averaged over the unit's 49 res-10
--              cells with non-forest as 0; the threshold keeps units worth treating.
--   priorities, each scaled 0-1 inside the planning area's eligible units:
--     wui      housing density (SILVIS 2020) within 5 rings (~4.6 km), log-scaled,
--              since national forest units are mostly uninhabited themselves;
--     hazard   Wildfire Hazard Potential 2023 (continuous index), log-scaled;
--     carbon   irrecoverable carbon 2024 (Conservation International), Mg C.
-- The score is the weighted mean of the three, with the reader's weights.
WITH units AS MATERIALIZED (SELECT DISTINCT h0, h8::UBIGINT AS h8 FROM ({{CELLS}})),
pad AS MATERIALIZED (       -- protection screens: designations overlay fee, so Combined
  SELECT p.h0, p.h8::UBIGINT AS h8,
         bool_or(p.GAP_Sts = '1' OR p.IUCN_Cat IN ('Ia', 'Ib') OR p.Des_Tp IN ('WA', 'SW', 'RNA')) AS gap1,
         bool_or(p.GAP_Sts = '2') AS gap2
  FROM read_parquet('s3://public-padus/padus-4-1/combined/hex/h0=*/data_0.parquet') p
  SEMI JOIN units u ON p.h0 = u.h0 AND p.h8 = u.h8
  GROUP BY 1, 2),
fee AS MATERIALIZED (       -- ownership: Combined's forest proclamation boundaries cover
  SELECT p.h0, p.h8::UBIGINT AS h8,  -- private inholdings as GAP 4, so land status is Fee's
         bool_or(p.GAP_Sts = '3') AS gap3,
         bool_or(p.GAP_Sts = '4') AS gap4
  FROM read_parquet('s3://public-padus/padus-4-1/fee/hex/h0=*/data_0.parquet') p
  SEMI JOIN units u ON p.h0 = u.h0 AND p.h8 = u.h8
  GROUP BY 1, 2),
burned AS MATERIALIZED (
  SELECT DISTINCT f.h0, f.h8
  FROM read_parquet('s3://public-fire/mtbs-perimeters-1984-2024/hex/h0=*/data_0.parquet') f
  SEMI JOIN units u ON f.h0 = u.h0 AND f.h8 = u.h8
  WHERE year(f.Ig_Date) >= {{BURN_SINCE}}),
canopy AS MATERIALIZED (
  SELECT c.h0, c.h8::UBIGINT AS h8, SUM(c.cc) / 49.0 AS cc
  FROM read_parquet('s3://public-landfire/landfire-2024-cc/hex/h0=*/data_0.parquet') c
  SEMI JOIN units u ON c.h0 = u.h0 AND c.h8 = u.h8
  WHERE NOT isnan(c.cc)
  GROUP BY 1, 2),
hazard AS MATERIALIZED (
  SELECT w.h0, w.h8::UBIGINT AS h8, AVG(w.whp_index) AS whp
  FROM read_parquet('s3://public-fire/whp-2023-continuous-conus/hex/h0=*/data_0.parquet') w
  SEMI JOIN units u ON w.h0 = u.h0 AND w.h8 = u.h8
  WHERE NOT isnan(w.whp_index)
  GROUP BY 1, 2),
carbon AS MATERIALIZED (
  SELECT k.h0, k.h8::UBIGINT AS h8, SUM(k.carbon) AS carbon_mg
  FROM read_parquet('s3://public-carbon/irrecoverable-carbon-2024/hex/h0=*/data_0.parquet') k
  SEMI JOIN units u ON k.h0 = u.h0 AND k.h8 = u.h8
  WHERE NOT isnan(k.carbon)
  GROUP BY 1, 2),
ring AS MATERIALIZED (
  SELECT DISTINCT r.nb AS h8, h3_cell_to_parent(r.nb, 0)::BIGINT AS h0
  FROM units u CROSS JOIN UNNEST(h3_grid_disk(u.h8, 5)) AS r(nb)),
wui AS MATERIALIZED (
  SELECT w.h0, w.h8, AVG(w.HUDEN2020) AS hu_den
  FROM read_parquet('s3://public-wui/wui-2020/hex/h0=*/data_0.parquet') w
  SEMI JOIN ring r ON w.h0 = r.h0 AND w.h8 = r.h8
  GROUP BY 1, 2),
exposure AS MATERIALIZED (
  SELECT u.h8, COALESCE(MAX(w.hu_den), 0) AS nbr_hu_den
  FROM units u CROSS JOIN UNNEST(h3_grid_disk(u.h8, 5)) AS r(nb)
  LEFT JOIN wui w ON w.h8 = r.nb AND w.h0 = h3_cell_to_parent(r.nb, 0)::BIGINT
  GROUP BY u.h8),
a AS (
  SELECT u.h0, u.h8,
         COALESCE(o.gap3, false) AS gap3, COALESCE(p.gap1, false) AS gap1,
         COALESCE(p.gap2, false) AS gap2, COALESCE(o.gap4, false) AS gap4,
         o.h8 IS NULL AS not_padus,
         b.h8 IS NOT NULL AS burned,
         COALESCE(c.cc, 0) AS cc, h.whp, k.carbon_mg, e.nbr_hu_den
  FROM units u
  LEFT JOIN pad p ON p.h0 = u.h0 AND p.h8 = u.h8
  LEFT JOIN fee o ON o.h0 = u.h0 AND o.h8 = u.h8
  LEFT JOIN burned b ON b.h0 = u.h0 AND b.h8 = u.h8
  LEFT JOIN canopy c ON c.h0 = u.h0 AND c.h8 = u.h8
  LEFT JOIN hazard h ON h.h0 = u.h0 AND h.h8 = u.h8
  LEFT JOIN carbon k ON k.h0 = u.h0 AND k.h8 = u.h8
  LEFT JOIN exposure e ON e.h8 = u.h8),
s AS (
  SELECT *,
         ('{{LAND}}' = 'all' OR gap3) AS in_land,
         NOT gap1 AND NOT ('{{GAP2}}' = 'exclude' AND gap2) AS permitted,
         ('{{LAND}}' = 'all' OR gap3) AND NOT gap1 AND NOT ('{{GAP2}}' = 'exclude' AND gap2)
           AND NOT burned AND cc >= {{CANOPY}} AND whp IS NOT NULL AS eligible
  FROM a)
SELECT s.*,
       CASE WHEN eligible THEN
         ( {{W_WUI}} * COALESCE(ln(1 + nbr_hu_den) / NULLIF(MAX(ln(1 + nbr_hu_den)) FILTER (WHERE eligible) OVER (), 0), 0)
         + {{W_HAZARD}} * COALESCE(ln(1 + whp) / NULLIF(MAX(ln(1 + whp)) FILTER (WHERE eligible) OVER (), 0), 0)
         + {{W_CARBON}} * COALESCE(carbon_mg / NULLIF(MAX(carbon_mg) FILTER (WHERE eligible) OVER (), 0), 0)
         ) / NULLIF({{W_WUI}} + {{W_HAZARD}} + {{W_CARBON}}, 0)
       END AS score
FROM s
