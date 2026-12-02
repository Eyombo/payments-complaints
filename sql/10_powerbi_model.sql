-- 10_powerbi_model.sql
-- Step 10: shape the data into a STAR SCHEMA for Power BI.
--
-- A star schema = one central FACT table (one row per event, here per
-- complaint) linked to small DIMENSION tables (one row per thing you filter
-- or group by). Drawn out, the dimensions sit around the fact like a star:
--
--                    dim_date
--                       |
--   dim_company --- fact_complaints --- dim_root_cause
--
-- Why Power BI prefers this over one wide table:
-- - Each company / root cause detail is stored once, not 37,218 times, so
--   the model is smaller and faster.
-- - Power BI's date features need a separate, gap-free calendar table.
-- - Filters flow in one direction (dimension -> fact), which keeps the
--   DAX measures simple and predictable.
--
-- 11_export.sql writes these four views to exports/powerbi/*.parquet.

------------------------------------------------------------------------------
-- FACT: one row per complaint. Only keys, dates, flags and the few text
-- fields you'd filter on; anything that belongs to a company or root cause
-- lives in its dimension table instead.
------------------------------------------------------------------------------
CREATE OR REPLACE VIEW fact_complaints AS
SELECT
  complaint_id,

  -- Keys: each one matches a column in a dimension table.
  received_date,                -- -> dim_date[date]
  company,                      -- -> dim_company[company]
  root_cause,                   -- -> dim_root_cause[root_cause]

  -- Details used for filtering and drill-down.
  issue,
  sub_product,
  company_response,
  submitted_via,
  state,
  sent_date,                    -- kept for reference; NOT linked to dim_date
                                -- (two date links to one table confuse Power BI)
  days_to_company,
  is_older_american,
  is_servicemember,

  -- Ready-made flags, so the DAX measures stay one-liners.
  -- "Decided" = no longer In progress (see 08_timely_response.sql for why
  -- late-reply rates are measured on decided complaints only).
  company_response <> 'In progress'  AS is_decided,
  NOT timely_response                AS is_untimely
FROM complaints_mapped;

------------------------------------------------------------------------------
-- DIMENSION: calendar, one row per day with no gaps.
-- In Power BI, "Mark as date table" on this table unlocks the date features.
------------------------------------------------------------------------------
CREATE OR REPLACE VIEW dim_date AS
WITH days AS (
  -- generate_series makes one row per day between the first and last
  -- complaint dates. It returns timestamps, so each is cast to DATE.
  SELECT CAST(unnest(generate_series(
           (SELECT MIN(received_date) FROM complaints_mapped),
           (SELECT MAX(received_date) FROM complaints_mapped),
           INTERVAL 1 DAY)) AS DATE)                    AS date
)
SELECT
  date,
  year(date)                                            AS year,
  CAST(date_trunc('month', date) AS DATE)               AS month_start,
  strftime(date, '%b %Y')                               AS month_name,     -- "Oct 2025"
  -- Text like "Apr 2026" sorts alphabetically (Apr before Jan) in Power BI.
  -- This number (202604) sorts correctly: in Power BI, select month_name
  -- and choose "Sort by column" -> month_sort.
  year(date) * 100 + month(date)                        AS month_sort,
  strftime(date, '%a')                                  AS weekday_name,   -- "Mon"
  isodow(date)                                          AS weekday_sort,   -- 1 = Monday
  isodow(date) IN (6, 7)                                AS is_weekend,
  -- Same partial-month rule as 07_monthly_trend.sql: the first and last
  -- months hold only part of a month, so trend visuals can filter them out.
  date_trunc('month', date) IN (
    (SELECT MIN(received_month) FROM complaints_mapped),
    (SELECT MAX(received_month) FROM complaints_mapped)) AS is_partial_month
FROM days;

------------------------------------------------------------------------------
-- DIMENSION: one row per company, with ranking details from step 9.
------------------------------------------------------------------------------
CREATE OR REPLACE VIEW dim_company AS
SELECT
  c.company,
  COUNT(*)                                     AS total_complaints,
  -- Companies with 100+ complaints are the ones fairly ranked (step 9).
  -- Use this as a filter on the companies page so tiny companies with
  -- 2 complaints don't top the "% late" charts by chance.
  COUNT(*) >= 100                              AS is_ranked,
  -- LEFT JOIN: companies under 100 complaints have no rank, so they get NULL.
  r.rank_slowest,
  r.main_root_cause
FROM complaints_mapped AS c
LEFT JOIN company_ranking AS r
  ON r.company = c.company
GROUP BY c.company, r.rank_slowest, r.main_root_cause;

------------------------------------------------------------------------------
-- DIMENSION: one row per root cause, from the seed mapping.
------------------------------------------------------------------------------
CREATE OR REPLACE VIEW dim_root_cause AS
WITH per_root_cause AS (
  SELECT root_cause, owner_team, COUNT(*) AS total_complaints
  FROM complaints_mapped
  GROUP BY root_cause, owner_team
)
SELECT
  root_cause,
  owner_team,
  -- Short names fit chart axes better than the full labels.
  CASE root_cause
    WHEN 'Fraud and unauthorized activity' THEN 'Fraud'
    WHEN 'Transaction failure or delay'    THEN 'Transaction failure'
    WHEN 'Account access and management'   THEN 'Account access'
    WHEN 'Fees and disclosures'            THEN 'Fees & disclosures'
    WHEN 'Customer service'                THEN 'Customer service'
    ELSE root_cause            -- a new root cause still gets a label
  END                                          AS root_cause_short,
  -- 1 = biggest root cause. Use "Sort by column" in Power BI so charts and
  -- legends always list root causes in this order, biggest first.
  ROW_NUMBER() OVER (ORDER BY total_complaints DESC) AS sort_order
FROM per_root_cause;

------------------------------------------------------------------------------
-- CHECKS: referential integrity.
-- Every key in the fact table must exist in its dimension. A fact row with
-- no matching dimension row (an "orphan") falls into a "(Blank)" bucket in
-- Power BI visuals, so totals look wrong.
------------------------------------------------------------------------------

-- Row counts of the model, plus orphan counts (all should be 0).
-- ANTI JOIN keeps the fact rows that have NO match in the dimension.
SELECT
  (SELECT COUNT(*) FROM fact_complaints)                   AS fact_rows,
  (SELECT COUNT(*) FROM dim_date)                          AS date_rows,
  (SELECT COUNT(*) FROM dim_company)                       AS company_rows,
  (SELECT COUNT(*) FROM dim_root_cause)                    AS root_cause_rows,
  (SELECT COUNT(*) FROM fact_complaints f
     ANTI JOIN dim_date d ON f.received_date = d.date)     AS orphan_dates,
  (SELECT COUNT(*) FROM fact_complaints f
     ANTI JOIN dim_company c USING (company))              AS orphan_companies,
  (SELECT COUNT(*) FROM fact_complaints f
     ANTI JOIN dim_root_cause r USING (root_cause))        AS orphan_root_causes;

-- Each dimension key must also be unique, or Power BI can't build a
-- one-to-many relationship (it would see "many-to-many" and warn).
-- Power BI compares text IGNORING case, so "Abc" and "ABC" count as the
-- same key there. The text keys are therefore checked with lower(), the way
-- Power BI sees them; a plain DuckDB check would miss case-only duplicates.
SELECT
  CASE
    WHEN (SELECT COUNT(*) FROM fact_complaints) <> (SELECT COUNT(*) FROM complaints_mapped)
      THEN error('fact_complaints row count differs from complaints_mapped')
    WHEN (SELECT COUNT(*) FROM fact_complaints f ANTI JOIN dim_date d ON f.received_date = d.date) > 0
      OR (SELECT COUNT(*) FROM fact_complaints f ANTI JOIN dim_company c USING (company)) > 0
      OR (SELECT COUNT(*) FROM fact_complaints f ANTI JOIN dim_root_cause r USING (root_cause)) > 0
      THEN error('Some fact rows have no matching dimension row (orphans)')
    WHEN (SELECT COUNT(*) - COUNT(DISTINCT date) FROM dim_date) > 0
      OR (SELECT COUNT(*) - COUNT(DISTINCT lower(trim(company))) FROM dim_company) > 0
      OR (SELECT COUNT(*) - COUNT(DISTINCT lower(trim(root_cause))) FROM dim_root_cause) > 0
      THEN error('A dimension key is duplicated')
    ELSE 'PASS: star schema keys are complete and unique'
  END AS model_check;
