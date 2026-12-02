-- 08_timely_response.sql
-- Analysis: how often do companies reply to complaints on time?
--
-- "Timely response" = the company replied within the CFPB's deadline
-- (it does NOT mean the problem was solved).
--
-- Key decision: measure it on DECIDED complaints only.
-- All 969 complaints still "In progress" are marked timely, because their
-- deadline hasn't passed yet. Counting them would flatter the rate, so the
-- main measure leaves them out. Result 1 shows both versions side by side.

-- Result 1: the overall rate, two ways.
-- FILTER (WHERE ...) applies a condition to one aggregate only, so several
-- differently filtered counts fit in a single SELECT.
SELECT
  COUNT(*)                                                     AS complaints,
  COUNT(*) FILTER (WHERE company_response = 'In progress')     AS in_progress,
  COUNT(*) FILTER (WHERE NOT timely_response)                  AS untimely,
  -- AVG of true/false (cast to 1/0) = the share that is true.
  ROUND(100.0 * AVG(timely_response::INT), 1)                  AS pct_timely_all,
  ROUND(100.0 * AVG(timely_response::INT)
        FILTER (WHERE company_response <> 'In progress'), 1)   AS pct_timely_decided
FROM complaints_mapped;

-- Result 2: late replies by root cause (saved as a view for the export).
CREATE OR REPLACE VIEW timely_by_root_cause AS
WITH per_root_cause AS (
  SELECT
    root_cause,
    owner_team,
    COUNT(*)                                                   AS complaints,
    COUNT(*) FILTER (WHERE company_response <> 'In progress')  AS decided,
    COUNT(*) FILTER (WHERE NOT timely_response)                AS untimely
  FROM complaints_mapped
  GROUP BY root_cause, owner_team
)
SELECT
  root_cause,
  owner_team,
  complaints,
  decided,
  untimely,
  -- Late replies as a % of decided complaints. The CTE above computed the
  -- counts first, so this line can simply divide them.
  ROUND(100.0 * untimely / decided, 2)                         AS pct_untimely,
  -- This root cause's share of ALL late replies (the grand-total trick):
  -- shows where the lateness actually piles up.
  ROUND(100.0 * untimely / SUM(untimely) OVER (), 1)           AS pct_of_all_untimely
FROM per_root_cause;

SELECT *
FROM timely_by_root_cause
ORDER BY pct_untimely DESC;
