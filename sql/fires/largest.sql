-- The fires with the most burned ground inside the subject.
WITH f AS MATERIALIZED ({{FIRES}}),
inside AS (SELECT _cng_fid, SUM(h3_cell_area(h10, 'km^2')) * 247.105 AS acres_inside
           FROM (SELECT DISTINCT _cng_fid, h0, h10 FROM f) GROUP BY _cng_fid)
SELECT array_to_string(list_transform(string_split(lower(trim(p.Incid_Name)), ' '), w -> upper(w[1]) || w[2:]), ' ') AS fire,
       CAST(year(p.Ig_Date) AS VARCHAR) AS year, p.Incid_Type AS type,
       p.BurnBndAc AS fire_acres, i.acres_inside
FROM inside i
JOIN read_parquet('https://s3-west.nrp-nautilus.io/public-fire/mtbs-perimeters-1984-2024.parquet') p USING (_cng_fid)
ORDER BY i.acres_inside DESC
LIMIT 15
