-- 03_checks.sql
-- Step 3: sanity checks on the clean view. Each query prints one result.
-- Nothing here changes the database; it only reads.

-- Column names and types of the clean view.
DESCRIBE complaints_clean;

-- Row counts must match (37,218), and no date may fail to parse.
-- strptime() raises an error on a bad date, so a successful run already
-- proves every date matched the format string; the NULL counts double-check.
SELECT
  (SELECT COUNT(*) FROM raw)                         AS raw_rows,
  COUNT(*)                                           AS clean_rows,
  COUNT(*) FILTER (date_received IS NULL)            AS null_received,
  COUNT(*) FILTER (date_sent_to_company IS NULL)     AS null_sent
FROM complaints_clean;

-- Overall summary: date range, delivery times and timely-response rate.
SELECT
  MIN(date_received)                                 AS first_received,
  MAX(date_received)                                 AS last_received,
  MEDIAN(days_to_company)                            AS median_days_to_company,
  MAX(days_to_company)                               AS max_days_to_company,
  ROUND(AVG(timely_response::INT) * 100, 1)          AS pct_timely
FROM complaints_clean;

-- A few cleaned rows, to eyeball the date formatting.
SELECT complaint_id, date_received, date_sent_to_company, received_date, received_month, days_to_company
FROM complaints_clean
LIMIT 5;

-- Complaints per month: every received_month must be the 1st of a month.
SELECT
  received_month,
  COUNT(*)                                           AS complaints
FROM complaints_clean
GROUP BY received_month
ORDER BY received_month;
