-- 02_checks.sql  (T-SQL, for SQL Server)
-- Sanity checks after loading. Read-only: nothing here changes the data.

USE PaymentsComplaints;
GO

-- Row count should be 37,218, the same as DuckDB's complaints_clean.
SELECT COUNT(*) AS rows_loaded
FROM dbo.complaints_clean;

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
FROM dbo.complaints_clean;

-- A few rows to eyeball the types (dates, decimals, 1/0 flags).
SELECT TOP (5) complaint_id, date_received, received_month, days_to_company,
               company, timely_response, state
FROM dbo.complaints_clean
ORDER BY complaint_id;
