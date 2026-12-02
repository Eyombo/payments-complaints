-- 11_export.sql
-- Step 11: export the mapped complaints to files that Power BI can import.
--
-- complaints_mapped is exported: the clean data plus root_cause and
-- owner_team. `raw` is all text with "None" placeholders, so it is not
-- useful in Power BI. This step runs last so the files include the mapping.
-- Files are written to the exports/ folder (data.py creates it if missing)
-- and are overwritten on every run, so they always match the current data.

-- CSV: opens anywhere (Power BI: Get Data > Text/CSV).
-- - HEADER writes the column names as the first line.
-- - TIMESTAMPFORMAT / DATEFORMAT write dates as ISO text (2026-06-30 18:53:35),
--   which Power BI recognises as dates regardless of the PC's region settings.
--   Times are in UTC.
COPY complaints_mapped
TO 'exports/complaints_mapped.csv'
(HEADER, DELIMITER ',', TIMESTAMPFORMAT '%Y-%m-%d %H:%M:%S', DATEFORMAT '%Y-%m-%d');

-- Parquet: a compact file that stores each column's type (dates stay dates,
-- true/false stays true/false), so Power BI needs no type fixing on import
-- (Power BI: Get Data > Parquet). Roughly a tenth of the CSV's size.
COPY complaints_mapped
TO 'exports/complaints_mapped.parquet'
(FORMAT parquet);

-- Power BI star schema (built in 10_powerbi_model.sql): one Parquet file per
-- table, in their own folder. In Power BI, load all four, then link them
-- (see powerbi/README.md).
COPY fact_complaints TO 'exports/powerbi/fact_complaints.parquet' (FORMAT parquet);
COPY dim_date        TO 'exports/powerbi/dim_date.parquet'        (FORMAT parquet);
COPY dim_company     TO 'exports/powerbi/dim_company.parquet'     (FORMAT parquet);
COPY dim_root_cause  TO 'exports/powerbi/dim_root_cause.parquet'  (FORMAT parquet);

-- Small summary tables from the analysis steps (07-09). Unlike the full
-- exports, these are committed to GitHub: they are tiny, and they let
-- anyone see the results without rebuilding the database.
COPY monthly_trend        TO 'exports/summary_monthly_trend.csv'        (HEADER);
COPY timely_by_root_cause TO 'exports/summary_timely_by_root_cause.csv' (HEADER);
COPY (SELECT * FROM company_ranking ORDER BY rank_slowest, complaints DESC)
                          TO 'exports/summary_company_ranking.csv'      (HEADER);

-- Confirm what was written: row count read back from each exported file.
SELECT
  (SELECT COUNT(*) FROM read_csv('exports/complaints_mapped.csv'))         AS csv_rows,
  (SELECT COUNT(*) FROM read_parquet('exports/complaints_mapped.parquet')) AS parquet_rows;
