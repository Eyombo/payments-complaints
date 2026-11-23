-- 06_root_cause_mapping.sql
-- Step 6: load the issue -> root cause -> owner team mapping, and check that
-- every issue in the complaints is mapped exactly once.
--
-- The mapping lives in sql/seeds/issue_root_cause.csv, a small hand-made
-- "seed" file. Editing the CSV and re-running data.py updates everything.
-- Mapping decisions (where an issue could fit more than one root cause):
-- - "Lost or stolen money order"  -> Transaction failure or delay
-- - "Incorrect exchange rate"     -> Fees and disclosures
-- - "Overdraft, savings, or rewards features" -> Fees and disclosures

-- Load the seed into a table. Columns are named and typed explicitly, so a
-- renamed or missing column in the CSV fails here instead of later.
CREATE OR REPLACE TABLE issue_root_cause AS
SELECT *
FROM read_csv(
  'sql/seeds/issue_root_cause.csv',
  header  = true,
  columns = {'issue': 'VARCHAR', 'root_cause': 'VARCHAR', 'owner_team': 'VARCHAR'}
);

-- Check 1: every issue, with its mapping and complaint count.
-- LEFT JOIN keeps issues that have no match, so an unmapped issue shows up
-- here with a blank (NULL) root cause instead of silently disappearing.
SELECT
  c.issue,
  m.root_cause,
  m.owner_team,
  COUNT(*)                        AS complaints
FROM complaints_clean AS c
LEFT JOIN issue_root_cause AS m USING (issue)
GROUP BY ALL                      -- group by every non-aggregated column
ORDER BY m.root_cause, complaints DESC;

-- Check 2: one summary row of the three ways a mapping can go wrong.
-- - unmapped_issues:  in the data but not in the CSV (would be lost in joins)
-- - unused_seed_rows: in the CSV but not in the data (usually a typo)
-- - duplicate_issues: listed twice in the CSV (would double-count complaints)
SELECT
  (SELECT COUNT(DISTINCT issue) FROM complaints_clean)              AS issues_in_data,
  (SELECT COUNT(*) FROM issue_root_cause)                           AS seed_rows,
  (SELECT COUNT(DISTINCT issue) FROM complaints_clean
     WHERE issue NOT IN (SELECT issue FROM issue_root_cause))       AS unmapped_issues,
  (SELECT COUNT(*) FROM issue_root_cause
     WHERE issue NOT IN (SELECT issue FROM complaints_clean))       AS unused_seed_rows,
  (SELECT COUNT(*) - COUNT(DISTINCT issue) FROM issue_root_cause)   AS duplicate_issues;

-- Check 3: stop the pipeline if any of those counts is not zero.
-- error() raises an error with this message, so data.py halts here rather
-- than carrying a broken mapping into the analysis and Power BI.
SELECT
  CASE
    WHEN (SELECT COUNT(DISTINCT issue) FROM complaints_clean
            WHERE issue NOT IN (SELECT issue FROM issue_root_cause)) > 0
      THEN error('Some issues have no root cause: add them to sql/seeds/issue_root_cause.csv')
    WHEN (SELECT COUNT(*) FROM issue_root_cause
            WHERE issue NOT IN (SELECT issue FROM complaints_clean)) > 0
      THEN error('The seed CSV has issues not found in the data: check spelling')
    WHEN (SELECT COUNT(*) - COUNT(DISTINCT issue) FROM issue_root_cause) > 0
      THEN error('An issue appears more than once in the seed CSV')
    ELSE 'PASS: all issues mapped exactly once'
  END AS mapping_check;
