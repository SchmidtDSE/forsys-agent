SELECT array_to_string(list_transform(string_split(lower(trim(Incid_Name)), ' '), w -> upper(w[1]) || w[2:]), ' ') AS fire,
       year(Ig_Date) AS year, strftime(Ig_Date, '%B %-d, %Y') AS ignited,
       printf('%,d', BurnBndAc) AS acres, Incid_Type AS type,
       Asmnt_Type AS assessment, Event_ID AS event_id
FROM read_parquet('https://s3-west.nrp-nautilus.io/public-fire/mtbs-perimeters-1984-2024.parquet')
WHERE _cng_fid = TRY_CAST('{{ID}}' AS BIGINT)
