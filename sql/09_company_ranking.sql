-- 09_company_ranking.sql
-- Analysis: which companies are slowest to respond to complaints?
--
-- "Slowest" = highest share of late (untimely) replies. The CFPB data has
-- no resolution date, so this is the closest measure of company speed.
-- (days_to_company is not used: it measures how fast the CFPB forwards a
-- complaint, which the company does not control.)
--
-- Key decision: only companies with at least 100 complaints are ranked.
-- Half of the 476 companies have 2 complaints or fewer; one late reply out
-- of 2 would rank as "50% late", which is noise, not a pattern. The 31
-- companies with 100+ complaints still cover 90% of all complaints.

CREATE OR REPLACE VIEW company_ranking AS

-- Step 1: one row per company, with its counts.
-- HAVING filters AFTER grouping (WHERE filters rows BEFORE grouping), so it
-- can test an aggregate like COUNT(*). That is how the 100 minimum works.
WITH per_company AS (
  SELECT
    company,
    COUNT(*)                                                   AS complaints,
    COUNT(*) FILTER (WHERE company_response <> 'In progress')  AS decided,
    COUNT(*) FILTER (WHERE NOT timely_response)                AS untimely,
    COUNT(*) FILTER (WHERE company_response = 'In progress')   AS in_progress
  FROM complaints_mapped
  GROUP BY company
  HAVING COUNT(*) >= 100
),

-- Step 2: each company's biggest root cause, to show WHAT its complaints
-- are mostly about. ROW_NUMBER() OVER (PARTITION BY company ...) numbers the
-- rows 1, 2, 3... separately within each company (PARTITION BY = "restart
-- the numbering for every company"), ordered by complaint count, so row 1
-- is that company's largest root cause.
root_cause_rank AS (
  SELECT
    company,
    root_cause,
    COUNT(*)                                                   AS complaints,
    ROW_NUMBER() OVER (PARTITION BY company
                       ORDER BY COUNT(*) DESC, root_cause)     AS rn
  FROM complaints_mapped
  GROUP BY company, root_cause
)

-- Step 3: combine the two and rank.
SELECT
  -- RANK() gives 1 to the latest-replying company. Companies with the same
  -- rate share a rank (e.g. all the 0%-late companies tie at the bottom).
  RANK() OVER (ORDER BY 1.0 * p.untimely / p.decided DESC)     AS rank_slowest,
  p.company,
  p.complaints,
  p.decided,
  p.untimely,
  ROUND(100.0 * p.untimely / p.decided, 1)                     AS pct_untimely,
  p.in_progress,
  -- Share of ALL late replies in the data (all 476 companies, not just the
  -- 31 ranked ones). A window SUM here would only add up the ranked
  -- companies (432 of 791 late replies) and overstate each share, so the
  -- true total comes from a subquery over the whole table instead.
  ROUND(100.0 * p.untimely / (SELECT COUNT(*) FROM complaints_mapped
                              WHERE NOT timely_response), 1)   AS pct_of_all_untimely,
  r.root_cause                                                 AS main_root_cause,
  ROUND(100.0 * r.complaints / p.complaints, 1)                AS main_root_cause_pct
FROM per_company AS p
JOIN root_cause_rank AS r
  ON r.company = p.company
 AND r.rn = 1;                       -- keep only each company's top root cause

-- Result 1: the full ranking, slowest first.
SELECT *
FROM company_ranking
ORDER BY rank_slowest, complaints DESC;

-- Result 2: summary. How concentrated is the lateness?
SELECT
  COUNT(*)                                          AS companies_ranked,
  COUNT(*) FILTER (WHERE untimely = 0)              AS companies_never_late,
  SUM(untimely)                                     AS untimely_ranked_companies,
  (SELECT COUNT(*) FROM complaints_mapped
     WHERE NOT timely_response)                     AS untimely_all_companies,
  -- Share of all late replies that come from the 3 slowest companies.
  ROUND(100.0 * SUM(untimely) FILTER (WHERE rank_slowest <= 3)
        / (SELECT COUNT(*) FROM complaints_mapped WHERE NOT timely_response), 1)
                                                    AS pct_untimely_from_top3
FROM company_ranking;
