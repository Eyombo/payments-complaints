-- 05_complaints_mapped.sql
-- Step 5: give every complaint its root cause and owner team.
--
-- complaints_mapped = complaints_clean + two columns from the mapping table
-- (loaded and checked in 04_root_cause_mapping.sql). This is the table the
-- analysis, the exports and Power BI use from here on.

-- A VIEW, like complaints_clean: it stores the query, not a copy, so editing
-- the seed CSV and re-running data.py updates it automatically.
CREATE OR REPLACE VIEW complaints_mapped AS
SELECT
  c.*,                      -- every column of the clean complaint
  m.root_cause,             -- e.g. "Fraud and unauthorized activity"
  m.owner_team              -- e.g. "Fraud and risk operations"
FROM complaints_clean AS c
-- LEFT JOIN keeps every complaint even if its issue had no match. Step 4
-- already stops the pipeline when an issue is unmapped, so in practice
-- every row gets a root cause; LEFT JOIN is the safe default either way.
LEFT JOIN issue_root_cause AS m
  ON c.issue = m.issue;

-- Check 1: the join must not add or lose rows.
-- If an issue were listed twice in the seed, its complaints would be
-- duplicated here; step 4 blocks that, and this count confirms it.
SELECT
  (SELECT COUNT(*) FROM complaints_clean)                         AS clean_rows,
  COUNT(*)                                                        AS mapped_rows,
  COUNT(*) FILTER (root_cause IS NULL)                            AS rows_without_root_cause
FROM complaints_mapped;

-- Check 2: stop the pipeline if the counts don't line up.
SELECT
  CASE
    WHEN (SELECT COUNT(*) FROM complaints_mapped) <> (SELECT COUNT(*) FROM complaints_clean)
      THEN error('complaints_mapped has a different row count from complaints_clean')
    WHEN (SELECT COUNT(*) FROM complaints_mapped WHERE root_cause IS NULL) > 0
      THEN error('Some complaints have no root cause')
    ELSE 'PASS: every complaint has exactly one root cause'
  END AS mapped_check;

-- Result: complaints per root cause, with each one's share of the total.
-- SUM(COUNT(*)) OVER () puts the grand total next to every group (the same
-- trick as 06_issue_shares.sql), and the running total shows how much of
-- the volume the biggest root causes cover together.
SELECT
  root_cause,
  owner_team,
  COUNT(*)                                                        AS complaints,
  ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)              AS pct_of_total,
  ROUND(100.0 * SUM(COUNT(*)) OVER (ORDER BY COUNT(*) DESC, root_cause)
              / SUM(COUNT(*)) OVER (), 1)                         AS cumulative_pct,
  -- Share answered on time; AVG of true/false (as 1/0) = the true share.
  ROUND(100.0 * AVG(timely_response::INT), 1)                     AS pct_timely
FROM complaints_mapped
GROUP BY root_cause, owner_team
ORDER BY complaints DESC;
