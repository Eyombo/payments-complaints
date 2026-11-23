-- 05_issue_shares.sql
-- Analysis: how many complaints each issue has, and its share of all complaints.
--
-- The trick: put the grand total on every row with a window function, so each
-- group's share is computed in ONE query (no separate "total" query or join).
--
-- How SQL evaluates this query, step by step (not the order it is written in):
--   1. FROM      take every row of complaints_clean (37,218 complaints)
--   2. GROUP BY  collapse them into one row per issue (16 issues)
--   3. COUNT(*)  count the complaints in each issue group
--   4. OVER ()   window functions run AFTER grouping, so they see the 16
--                group rows; SUM(COUNT(*)) OVER () adds up those 16 counts
--                = the grand total, repeated on every row
--   5. SELECT    divide each count by that total to get the share
--   6. ORDER BY  sort largest issue first
-- The same query also runs unchanged in SQL Server (T-SQL).

SELECT
  issue,

  -- Step 3: complaints in this issue.
  COUNT(*)                                    AS complaints,

  -- Step 4: grand total next to every group.
  -- OVER () with empty brackets = "the window is all rows of the result",
  -- so the sum covers every group, not just the current one.
  SUM(COUNT(*)) OVER ()                       AS grand_total,

  -- Step 5: share of all complaints, as a percentage.
  -- 100.0 (not 100) forces decimal maths; in SQL Server, integer / integer
  -- would round down to a whole number (e.g. 3 / 4 = 0).
  ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_total,

  -- Bonus: running total of the share, top issue first. Shows how few issues
  -- make up most complaints (e.g. "the top 3 issues are 70% of the volume").
  -- ORDER BY inside OVER makes the sum add up row by row in that order.
  ROUND(100.0 * SUM(COUNT(*)) OVER (ORDER BY COUNT(*) DESC, issue)
              / SUM(COUNT(*)) OVER (), 1)    AS cumulative_pct

FROM complaints_clean       -- Step 1
GROUP BY issue              -- Step 2
ORDER BY complaints DESC;   -- Step 6
