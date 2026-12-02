-- 02_clean_view.sql
-- Step 2: a clean, properly typed view of `raw` named `complaints_clean`.
--
-- A VIEW stores the query, not a copy of the data: it always reflects the
-- current `raw` table, so re-loading the CSV needs no extra rebuild step.
--
-- What profiling of `raw` showed, and how each finding is handled:
-- - Dates are not plain YYYY-MM-DD. Every value in both date columns is an
--   ISO 8601 UTC timestamp like 2026-06-30T18:53:35.000Z, so they are parsed
--   with the format string '%Y-%m-%dT%H:%M:%S.%gZ' (checked: all rows parse).
-- - Missing values are the literal text "None", not real blanks, so they are
--   turned into NULL (otherwise "None" would be counted as a category).
-- - Sub-issue is "None" on every row, so it is left out.
-- - Some ZIP codes are fully masked ("XXXXX"); these become NULL.
-- - Tags combine two flags in one string, so they are split into two columns.
-- - No duplicate Complaint IDs and no complaint was sent to a company before
--   it was received, so no rows need to be filtered out.
-- - One company is spelled two ways ("First Technology Federal Credit Union"
--   and "FIRST TECHNOLOGY FEDERAL CREDIT UNION"). DuckDB treats these as two
--   companies, but Power BI ignores case and saw a duplicate, which broke the
--   company relationship. Each company now uses one spelling (see below).

-- The old `complaints` table from clean.py is replaced by this view.
DROP TABLE IF EXISTS complaints;

CREATE OR REPLACE VIEW complaints_clean AS

-- Parse each date once here, so the main query can reuse the parsed values.
WITH parsed AS (
  SELECT
    *,
    -- Format string, piece by piece:
    --   %Y-%m-%d  year-month-day     2026-06-30
    --   T         literal letter T separating date and time
    --   %H:%M:%S  hours:minutes:seconds  18:53:35
    --   .%g       literal dot, then milliseconds  .000
    --   Z         literal Z, meaning the time is in UTC
    -- The result is a plain TIMESTAMP holding the UTC time. Unlike TIMESTAMPTZ,
    -- it is not shifted to the computer's local time zone when displayed.
    strptime("Date received",        '%Y-%m-%dT%H:%M:%S.%gZ') AS received_ts,
    strptime("Date sent to company", '%Y-%m-%dT%H:%M:%S.%gZ') AS sent_ts
  FROM raw
),

-- One spelling per company. Names are grouped the way Power BI compares
-- them (lower case, outer spaces trimmed), and each group keeps the spelling
-- used most often. arg_max(spelling, n) returns the spelling with the
-- highest count n; if two spellings tie, the alphabetically last one wins,
-- so the choice is the same on every run.
company_spellings AS (
  SELECT lower(trim("Company")) AS company_key, "Company" AS spelling, COUNT(*) AS n
  FROM raw
  GROUP BY ALL
),
company_names AS (
  SELECT company_key, arg_max(spelling, (n, spelling)) AS company
  FROM company_spellings
  GROUP BY company_key
)

SELECT
  -- Unique ID for each complaint, as a number so it sorts and joins correctly.
  CAST("Complaint ID" AS BIGINT)                AS complaint_id,

  -- Full timestamps (UTC), plus date-only versions for daily/monthly grouping.
  received_ts                                   AS date_received,
  sent_ts                                       AS date_sent_to_company,
  CAST(received_ts AS DATE)                     AS received_date,
  CAST(sent_ts AS DATE)                         AS sent_date,

  -- Month versions: each date rounded down to the 1st of its month
  -- (2026-06-30 -> 2026-06-01), so GROUP BY puts a whole month in one row.
  CAST(date_trunc('month', received_ts) AS DATE) AS received_month,
  CAST(date_trunc('month', sent_ts) AS DATE)     AS sent_month,

  -- Days between the CFPB receiving a complaint and forwarding it, as a
  -- decimal (0.5 = 12 hours). epoch() gives seconds; 86400 seconds = 1 day.
  ROUND((epoch(sent_ts) - epoch(received_ts)) / 86400, 2) AS days_to_company,

  -- What the complaint is about.
  "Product"                                     AS product,
  "Sub-product"                                 AS sub_product,
  "Issue"                                       AS issue,

  -- Which company it is about (one spelling per company, from the join
  -- below), and how the company replied.
  cn.company                                    AS company,
  NULLIF("Company public response", 'None')     AS company_public_response,
  "Company response to consumer"                AS company_response,

  -- "Yes"/"No" becomes true/false, so the timely rate is simply AVG().
  "Timely response?" = 'Yes'                    AS timely_response,

  -- Where the consumer is, and how they filed.
  NULLIF("State", 'None')                       AS state,
  NULLIF(NULLIF("ZIP code", 'None'), 'XXXXX')   AS zip_code,
  "Submitted via"                               AS submitted_via,

  -- One true/false flag per tag. coalesce() turns "no tag" into false.
  coalesce(contains("Tags", 'Older American'), false) AS is_older_american,
  coalesce(contains("Tags", 'Servicemember'), false)  AS is_servicemember

FROM parsed
-- Swap each raw company name for its single chosen spelling. Every raw name
-- has exactly one match here, so the join neither adds nor drops rows.
JOIN company_names AS cn
  ON cn.company_key = lower(trim(parsed."Company"));
