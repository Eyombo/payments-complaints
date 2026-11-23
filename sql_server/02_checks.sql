-- 02_checks.sql  (T-SQL, for SQL Server)
-- Sanity checks after loading. Read-only: nothing here changes the data.

USE PaymentsComplaints;
GO

-- Row count should be 37,218, the same as DuckDB's complaints_mapped.
-- Every row should have a root cause.
SELECT
  COUNT(*)                                            AS rows_loaded,
  SUM(CASE WHEN root_cause IS NULL THEN 1 ELSE 0 END) AS rows_without_root_cause
FROM dbo.complaints_mapped;

-- Summary that should match the DuckDB checks (03_checks.sql).
-- - BIT can't be averaged directly, so it is cast to a number first.
-- - PERCENTILE_CONT(0.5) is the median; in SQL Server it is a window
--   function, so it needs OVER () and DISTINCT to return a single row.
SELECT DISTINCT
  MIN(date_received)    OVER ()                                    AS first_received,
  MAX(date_received)    OVER ()                                    AS last_received,
  PERCENTILE_CONT(0.5)  WITHIN GROUP (ORDER BY days_to_company) OVER () AS median_days_to_company,
  MAX(days_to_company)  OVER ()                                    AS max_days_to_company,
  CAST(AVG(CAST(timely_response AS DECIMAL(5, 4))) OVER () * 100 AS DECIMAL(5, 1)) AS pct_timely
FROM dbo.complaints_mapped;

-- Root cause shares; should match the result of DuckDB's 05_complaints_mapped.sql.
-- 100.0 forces decimal maths (integer / integer would round down to 0).
SELECT
  root_cause,
  owner_team,
  COUNT(*)                                                         AS complaints,
  CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5, 1))  AS pct_of_total
FROM dbo.complaints_mapped
GROUP BY root_cause, owner_team
ORDER BY complaints DESC;
