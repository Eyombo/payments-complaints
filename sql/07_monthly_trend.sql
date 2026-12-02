-- 07_monthly_trend.sql
-- Analysis: are complaints rising or falling, month by month?
--
-- Two traps this query avoids:
-- 1. Partial months. The data starts on 19 Oct 2025 and ends on 16 Oct 2026,
--    so the first and last months hold only about half a month of complaints.
--    Their raw totals look like sudden drops, so they are flagged.
-- 2. Months have different lengths. February (28 days) would look quieter
--    than March (31 days) even at the same daily rate. Dividing by the days
--    covered gives complaints PER DAY, which is fair to compare.

-- A view, so Power BI exports and later queries can reuse the result.
CREATE OR REPLACE VIEW monthly_trend AS

-- CTE (WITH ... AS): a named sub-result, like a temporary table that only
-- exists for this one query. It keeps each step readable on its own.
WITH per_month AS (
  SELECT
    received_month                      AS month,
    COUNT(*)                            AS complaints,
    -- Distinct dates with at least one complaint = days of data in the month.
    COUNT(DISTINCT received_date)       AS days_covered
  FROM complaints_mapped
  GROUP BY received_month
)

SELECT
  month,
  complaints,
  days_covered,

  -- A month is partial if it is the first or last month in the data.
  -- The subqueries find those two months, so nothing is hard-coded and the
  -- flag stays right if a newer CSV is loaded.
  month IN ((SELECT MIN(month) FROM per_month),
            (SELECT MAX(month) FROM per_month)) AS is_partial_month,

  -- Complaints per day: the fair way to compare months of any length.
  ROUND(complaints / days_covered, 1)  AS complaints_per_day,

  -- Change in the daily rate vs the previous month, in %.
  -- LAG(x) OVER (ORDER BY month) is a window function that reads x from the
  -- PREVIOUS row (the month before). The first month has no previous row,
  -- so LAG returns NULL there, and so does the change.
  ROUND(100.0 * (complaints / days_covered
                 - LAG(complaints / days_covered) OVER (ORDER BY month))
               / LAG(complaints / days_covered) OVER (ORDER BY month), 1)
                                        AS pct_change_per_day

FROM per_month;

-- Result 1: the trend table.
SELECT *
FROM monthly_trend
ORDER BY month;

-- Result 2: one-line summary over FULL months only (partial ones excluded).
-- arg_min(x, y) returns the x on the row where y is smallest, e.g. the
-- daily rate in the earliest month; arg_max does the same for the largest.
SELECT
  COUNT(*)                                            AS full_months,
  ROUND(AVG(complaints_per_day), 1)                   AS avg_per_day,
  arg_min(complaints_per_day, month)                  AS first_full_month_per_day,
  arg_max(complaints_per_day, month)                  AS last_full_month_per_day,
  ROUND(100.0 * (arg_max(complaints_per_day, month) - arg_min(complaints_per_day, month))
              / arg_min(complaints_per_day, month), 1) AS pct_change_first_to_last,
  arg_max(month, complaints_per_day)                  AS busiest_month,
  arg_min(month, complaints_per_day)                  AS quietest_month
FROM monthly_trend
WHERE NOT is_partial_month;

-- Result 3: the same trend split by root cause, one column per root cause.
-- This is a "pivot": turning the values of one column (root_cause) into
-- separate columns. It is written with conditional aggregation: one
-- COUNT(*) FILTER (WHERE ...) per root cause, each counting only its own rows.
-- This works in every SQL database (DuckDB's PIVOT shortcut does not, and
-- also breaks the statement splitter in data.py).
-- Trade-off: the 5 root causes are named by hand, so a new root cause in the
-- seed CSV needs a new line here.
-- Only full months are included, so every row is comparable.
SELECT
  received_month                                                              AS month,
  COUNT(*) FILTER (WHERE root_cause = 'Fraud and unauthorized activity')      AS fraud,
  COUNT(*) FILTER (WHERE root_cause = 'Transaction failure or delay')         AS transaction_failure,
  COUNT(*) FILTER (WHERE root_cause = 'Account access and management')        AS account_access,
  COUNT(*) FILTER (WHERE root_cause = 'Fees and disclosures')                 AS fees_disclosures,
  COUNT(*) FILTER (WHERE root_cause = 'Customer service')                     AS customer_service,
  -- Fraud's share of the month, to see if the biggest root cause is growing.
  ROUND(100.0 * COUNT(*) FILTER (WHERE root_cause = 'Fraud and unauthorized activity')
              / COUNT(*), 1)                                                  AS fraud_pct
FROM complaints_mapped
WHERE received_month IN (SELECT month FROM monthly_trend WHERE NOT is_partial_month)
GROUP BY received_month
ORDER BY month;
