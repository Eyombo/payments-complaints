# Payments Complaint Intelligence: build report

A step-by-step record of how this project was built, from a raw CSV to a 2-page Power BI dashboard: what was done at each step, why, and what was checked. The [README](../README.md) summarises the results. This report explains how they were produced.

**Author:** Basil Ado Eyombo
**Stack:** Python 3.13, DuckDB, SQL (DuckDB and T-SQL), SQL Server 2022 Express, Power BI Desktop, Git and GitHub

---

## Contents

1. [The question](#1-the-question)
2. [Tools and setup](#2-tools-and-setup)
3. [The data](#3-the-data)
4. [The pipeline at a glance](#4-the-pipeline-at-a-glance)
5. [Step by step: the SQL pipeline](#5-step-by-step-the-sql-pipeline)
6. [Publishing to SQL Server](#6-publishing-to-sql-server)
7. [Step by step: the Power BI dashboard](#7-step-by-step-the-power-bi-dashboard)
8. [Checking the dashboard against the SQL](#8-checking-the-dashboard-against-the-sql)
9. [Findings](#9-findings)
10. [Problems met and how they were fixed](#10-problems-met-and-how-they-were-fixed)
11. [Caveats](#11-caveats)
12. [What's next](#12-whats-next)
13. [Concepts used](#13-concepts-used)

---

## 1. The question

> **What should a digital payments operations team fix first?**

Payments companies receive thousands of complaints, but volume alone doesn't tell a team where to act. The project breaks the question into four smaller ones:

| Sub-question | Answered in |
|---|---|
| What are customers complaining about, and is it growing? | Steps 6–7, dashboard page 1 |
| Which root cause does each complaint belong to, and which team owns the fix? | Steps 4–5 |
| Are companies replying on time, and where do the late replies pile up? | Step 8 |
| Which companies reply late? | Step 9 |

## 2. Tools and setup

| Tool | Used for | Notes |
|---|---|---|
| **Python 3.13** | runs the pipeline (`data.py`) and the SQL Server load | Python 3.15 is the laptop's default, but DuckDB has no package for it yet, so every command uses `py -3.13`. |
| **DuckDB** | the analysis database: one file, `data/complaints.duckdb`, no server needed | Fast on CSV and Parquet, standard SQL. |
| **SQL files** (`sql/01`–`11`) | all the logic, one numbered file per step | `data.py` runs them in order, so the whole pipeline rebuilds with one command. |
| **SQL Server 2022 Express** | a second, "production-style" copy of the clean data | Installed with `winget --source winget` (the Microsoft Store source failed with a certificate error). |
| **Power BI Desktop** | the dashboard | The browser version (Power BI Service) can't load local files or create the model, so Desktop is used. |
| **Git and GitHub** | version history and the public portfolio | Repo: `github.com/Eyombo/payments-complaints` |

**Run everything:**

```powershell
py -3.13 data.py              # rebuild DuckDB + exports
py -3.13 load_sqlserver.py    # optional: copy to SQL Server
```

## 3. The data

| | |
|---|---|
| Source | CFPB Consumer Complaint Database (U.S. Consumer Financial Protection Bureau) |
| Filter | Product = "Money transfer, virtual currency, or money service" |
| Date received | 19 Oct 2025 – 16 Oct 2026 |
| Rows | 37,218 complaints |
| Companies | 476 (after merging one company spelled two ways) |
| Biggest sub-product | Mobile or digital wallet: 19,370 complaints (52%) |

The raw CSV isn't stored in Git (see `data/README.md` for how to download it). Only code, small summary files and the dashboard are committed.

## 4. The pipeline at a glance

```
complaints.csv
   │
   ├─ 01 load_raw            raw table, every column as text
   ├─ 02 clean_view          typed, cleaned view: complaints_clean
   ├─ 03 checks              row counts, parse failures, summary
   ├─ 04 root_cause_mapping  seed CSV: 16 issues → 5 root causes + owner teams
   ├─ 05 complaints_mapped   complaints + root cause + owner team
   ├─ 06 issue_shares        each issue's share of all complaints
   ├─ 07 monthly_trend       complaints per day, by month
   ├─ 08 timely_response     on-time reply rate, by root cause
   ├─ 09 company_ranking     companies with 100+ complaints, ranked by % late
   ├─ 10 powerbi_model       star schema: 1 fact + 3 dimension views
   └─ 11 export              Parquet for Power BI, summary CSVs for GitHub
          │
          ├──► Power BI Desktop (2-page dashboard)
          └──► SQL Server Express (dbo.complaints_mapped)
```

**Design choice: logic lives in SQL files, not in Python.** `data.py` only opens the database and runs each `sql/*.sql` file in numbered order. Every step can be read, reviewed and rerun on its own. Each file starts with comments explaining what it does and why.

**Design choice: the pipeline stops itself when something is wrong.** Key steps end with a check that calls DuckDB's `error()` function when a rule is broken (an unmapped issue, a lost row, a duplicated key). A broken input fails loudly instead of quietly producing wrong charts.

## 5. Step by step: the SQL pipeline

### Step 1: load the raw CSV (`sql/01_load_raw.sql`)

**What:** `CREATE OR REPLACE TABLE raw AS SELECT * FROM read_csv(..., header = true, all_varchar = true)`.

**Why every column is text:** if DuckDB guessed a column's type wrongly (say a ZIP code `01234` as a number), values would be silently changed. Loading as text keeps the file exactly as it is. Types are set deliberately in the next step.

**Check:** 37,218 rows in.

### Step 2: build the clean view (`sql/02_clean_view.sql`)

**What:** a **view** called `complaints_clean`. A view is a saved query: it stores no data, so it always reflects the raw table.

| Cleaning rule | How | Why |
|---|---|---|
| Parse dates | `strptime(..., '%Y-%m-%dT%H:%M:%S.%gZ')` | The CSV stores ISO 8601 UTC timestamps like `2026-03-04T00:00:00.000Z`. The format string was chosen after looking at the actual values. |
| Add date parts | `received_date`, `received_month`, `sent_date` | Needed for trends and for the Power BI date table. |
| Add `days_to_company` | `(epoch(sent) - epoch(received)) / 86400` | How long the CFPB took to forward the complaint. |
| `"None"` → NULL | `NULLIF(column, 'None')` | Missing values were stored as the word "None". Left as text, they would be counted as a real category. |
| Masked ZIP → NULL | `'XXXXX'` → NULL | A fully masked ZIP code carries no information. |
| Flags | `timely_response`, `is_older_american`, `is_servicemember` | Yes/No text and tag lists become true/false columns that are easy to count. |
| Merge company spellings | `lower(trim(company))` key, most common spelling wins (`arg_max`) | "First Technology Federal Credit Union" appeared in two capitalisations. Power BI treats them as one key and refused the relationship (see §10). |

### Step 3: data quality checks (`sql/03_checks.sql`)

| Rule | Result | Decision |
|---|---|---|
| Duplicate Complaint ID | 0 | nothing to fix |
| Dates that failed to parse | 0 of 37,218 | nothing to fix |
| Sent to company *before* received | 0 | nothing to fix |
| Text `"None"` used for missing values | several columns | converted to NULL (step 2) |
| Sub-issue | `"None"` on every row | column dropped |
| ZIP fully masked | some rows | converted to NULL (step 2) |

**Lesson:** a check that finds nothing is still worth keeping and recording. It proves the data was tested, and it will catch problems in future downloads.

### Step 4: map issues to root causes (`sql/04_root_cause_mapping.sql`)

**What:** the CFPB gives 16 detailed "issues". An ops team needs fewer, actionable groups, each with an owner. A **seed file**, `sql/seeds/issue_root_cause.csv`, maps each issue to one of 5 root causes and an owner team:

| Root cause | Owner team | Issues mapped |
|---|---|---|
| Fraud and unauthorized activity | Fraud and risk operations | 2 |
| Transaction failure or delay | Payment operations | 5 |
| Account access and management | Account operations | 2 |
| Fees and disclosures | Product and compliance | 5 |
| Customer service | Customer service | 2 |

**Judgement calls** (documented in the file header and the README): "Lost or stolen money order" → transaction failure; "Incorrect exchange rate" and "Overdraft, savings, or rewards features" → fees and disclosures.

**Why a seed CSV and not a long `CASE` statement:** the mapping is a business decision, not code. In a CSV, a non-technical colleague can review and change it.

**Checks** (the pipeline stops if any fails):
- **Unmapped issues:** issues in the data but missing from the seed (an `ANTI JOIN`)
- **Unused mappings:** rows in the seed that match no issue, which catches typos
- **Duplicates:** an issue mapped twice

**Result:** `PASS: all issues mapped exactly once`.

### Step 5: attach root causes to every complaint (`sql/05_complaints_mapped.sql`)

**What:** view `complaints_mapped` = `complaints_clean` + `root_cause` + `owner_team`, using a `LEFT JOIN` to the seed.

**Checks:** the row count must still be exactly 37,218 (a join must not add or lose rows), and no complaint may have a NULL root cause.

**First result: share of complaints per root cause**

| Root cause | Complaints | Share | Cumulative |
|---|---|---|---|
| Fraud and unauthorized activity | 17,878 | 48.0% | 48.0% |
| Transaction failure or delay | 9,487 | 25.5% | 73.5% |
| Account access and management | 6,439 | 17.3% | 90.8% |
| Fees and disclosures | 1,807 | 4.9% | 95.7% |
| Customer service | 1,607 | 4.3% | 100.0% |

### Step 6: issue shares (`sql/06_issue_shares.sql`)

**Technique, the grand-total trick:** `SUM(COUNT(*)) OVER ()` puts the overall total next to every group in a single query, so each group's share is just `count / grand_total`. A running `SUM ... OVER (ORDER BY ...)` adds the cumulative %.

**Top 5 issues**

| Issue | Root cause | Complaints | Share |
|---|---|---|---|
| Fraud or scam | Fraud | 11,123 | 29.9% |
| Unauthorized transactions or other transaction problem | Fraud | 6,755 | 18.1% |
| Other transaction problem | Transaction failure | 5,882 | 15.8% |
| Trouble accessing funds in your mobile or digital wallet | Account access | 3,965 | 10.7% |
| Money was not available when promised | Transaction failure | 2,792 | 7.5% |

### Step 7: monthly trend (`sql/07_monthly_trend.sql`)

**Two decisions that make the trend fair:**
1. **Complaints per day, not per month.** February has 28 days and March 31. Raw monthly totals would make February look artificially quiet.
2. **Flag partial months.** The data starts on 19 Oct 2025 and ends on 16 Oct 2026, so both Octobers hold only part of a month. They're flagged (`is_partial_month`) and left out of trend charts.

**Technique:** `LAG()` gives the previous month's value for a month-on-month % change. A conditional-aggregation pivot (`COUNT(*) FILTER (WHERE root_cause = ...)`) gives one column per root cause. DuckDB's own `PIVOT` broke the Python runner (see §10).

**Result:** complaints per day rose from **86.8 (Nov 2025)** to **114.8 (Sep 2026)**, **+32%**, with dips in Feb, May–Jun and Aug.

### Step 8: timely response (`sql/08_timely_response.sql`)

**Definition:** "timely" means the company replied within the CFPB's deadline. It does **not** mean the problem was solved.

**Key decision: measure on decided complaints only.** The 969 complaints still "In progress" are all marked timely, because their deadline hasn't passed yet. Including them would flatter the rate.

| Measure | Value |
|---|---|
| Timely, all complaints | 97.9% |
| Timely, decided complaints only (used) | **97.8%** |
| Late replies | **791** |

**By root cause:**

| Root cause | % answered late | Share of all late replies |
|---|---|---|
| Transaction failure | 4.4% | **51.6%** |
| Fees and disclosures | 2.9% | 6.4% |
| Customer service | 2.4% | 4.7% |
| Fraud | 1.3% | 28.8% |
| Account access | 1.1% | 8.5% |

### Step 9: company ranking (`sql/09_company_ranking.sql`)

**Key decision: only rank companies with 100+ complaints** (`HAVING COUNT(*) >= 100`). Half of the 476 companies have 2 complaints or fewer, so one late reply out of 2 would rank as "50% late", which is noise. The 31 companies with 100+ complaints still cover 90% of all complaints.

**Techniques:**
- `RANK() OVER (ORDER BY % late DESC)`: ties share a rank (all the 0%-late companies tie at 12th).
- `ROW_NUMBER() OVER (PARTITION BY company ...)`: each company's main root cause.
- A **bug fixed:** "share of all late replies" first divided by the late replies of the *ranked* companies only (432), not *all* companies (791). That made TClub look like 56.9% instead of 31.1%. The fix divides by a subquery over the whole table.

**Result (top 5):**

| Rank | Company | Complaints | Late | % late | Share of all late replies |
|---|---|---|---|---|---|
| 1 | TClub Inc | 286 | 246 | **86.0%** | **31.1%** |
| 2 | Robinhood Markets Inc. | 688 | 50 | 7.4% | 6.3% |
| 3 | Foris DAX, Inc. | 179 | 8 | 5.8% | 1.0% |
| 4 | TransferWise Ltd | 432 | 18 | 4.2% | 2.3% |
| 5 | Skrill USA, Inc. | 111 | 4 | 3.6% | 0.5% |

20 of the 31 companies, including PayPal, Chase, Wells Fargo and Chime, had **no** late replies.

**Concentration check:** TClub's complaints are mostly transaction failures, so the step-8 result was re-checked without TClub:

| Root cause | % late, all companies | % late, without TClub |
|---|---|---|
| Transaction failure | 4.4% | 2.5% |
| Fees and disclosures | 2.9% | 2.5% |
| Customer service | 2.4% | 2.1% |
| Fraud | 1.3% | 1.0% |
| Account access | 1.1% | 1.1% |

TClub accounts for 186 of the 408 late transaction-failure replies. Without it, transaction failures are no slower than fees and disclosures, though still about twice as slow as fraud. **The late-reply problem is mostly one company, not one team.**

### Step 10: star schema for Power BI (`sql/10_powerbi_model.sql`)

**What:** the data is reshaped into a **star schema**: one central fact table surrounded by small dimension tables.

```
                     dim_date (363 days)
                          │ date
dim_company ──────── fact_complaints ──────── dim_root_cause
(476 companies) company  (37,218 rows)  root_cause  (5 root causes)
```

| Table | Contents | Built for |
|---|---|---|
| `fact_complaints` | one row per complaint: keys, details, flags `is_decided` and `is_untimely` | the measures |
| `dim_date` | one row per day with no gaps (`generate_series`), plus `month_name`, `month_sort`, `weekday_*` and `is_partial_month` | time charts; "Mark as date table" |
| `dim_company` | one row per company, plus `is_ranked`, `rank_slowest` and `main_root_cause` | company filters and ranking |
| `dim_root_cause` | one row per root cause, plus `owner_team`, a short label and `sort_order` | chart labels and order |

**Why a star schema:** each company or root-cause detail is stored once instead of 37,218 times. Filters flow one way (dimension → fact), which keeps the DAX simple. Power BI's date features also need a separate, gap-free calendar.

**Sort helper columns:** text sorts alphabetically ("Apr 2026" before "Jan 2026"). `month_sort = year * 100 + month` (e.g. 202601) and `sort_order` give Power BI a correct order to use.

**Checks:** no **orphans** (fact rows whose key has no match in a dimension; found with `ANTI JOIN`), and every dimension key is unique. Text keys are compared with `lower(trim())`, because Power BI ignores case when matching keys.

**Result:** `PASS: star schema keys are complete and unique`.

### Step 11: export (`sql/11_export.sql`)

| Output | Format | In Git? |
|---|---|---|
| `exports/powerbi/*.parquet`: the 4 star-schema tables | Parquet (keeps column types, small, fast) | no (rebuilt by the pipeline) |
| `exports/complaints_mapped.csv` and `.parquet` | full clean data | no |
| `exports/summary_*.csv`: trend, timeliness, company ranking | CSV | **yes** (small, readable on GitHub) |

## 6. Publishing to SQL Server

To show the data can also live in a standard company database, the clean, mapped data is copied into **SQL Server 2022 Express**.

1. `sql_server/01_create_table.sql` (T-SQL) creates the database `PaymentsComplaints` if it's missing, then the table `dbo.complaints_mapped` with explicit types (`BIGINT` primary key, `DATETIME2`, `DATE`, `DECIMAL(8,2)`, `NVARCHAR`, `BIT`).
2. `load_sqlserver.py` connects with **pyodbc** (ODBC Driver 17, Windows login) and runs the T-SQL file. It splits the file on `GO` lines, because `GO` is a client command, not SQL. It then reads `complaints_mapped` from DuckDB and inserts all rows in **one transaction** with `fast_executemany`: either every row loads or none does.
3. `sql_server/02_checks.sql` repeats the key checks in T-SQL (row count, median with `PERCENTILE_CONT`, root-cause shares), so both databases can be compared.

Power BI can also read this database directly. `PaymentsComplaints.pbids` is a one-click connection file.

## 7. Step by step: the Power BI dashboard

### 7.1 Load and model

| Step | Action | Why |
|---|---|---|
| 1 | **Get data → Parquet**, once for each of the 4 files in `exports/powerbi/` | Parquet keeps the column types, so no type fixing is needed. |
| 2 | **Model view:** create 3 relationships, `fact[received_date] → dim_date[date]`, `fact[company] → dim_company[company]`, `fact[root_cause] → dim_root_cause[root_cause]`. All are **many-to-one (\*:1)**, filtering in a **single** direction. | One company has many complaints. Filters flow from the small tables into the big one. |
| 3 | **Mark as date table:** `dim_date` on `date` | Enables time-intelligence functions like `DATEADD`. |
| 4 | **Sort by column:** `month_name` by `month_sort`, `weekday_name` by `weekday_sort`, `root_cause_short` by `sort_order` | So months appear in calendar order, not alphabetical. |
| 5 | **Don't summarize** on ID, sort and rank columns | Stops Power BI from adding up numbers that aren't quantities. |

### 7.2 DAX measures (`powerbi/measures.dax`)

| Measure | Formula (short) | SQL equivalent |
|---|---|---|
| Complaints | `COUNTROWS(fact_complaints)` | `COUNT(*)` |
| % of Complaints | `DIVIDE([Complaints], CALCULATE([Complaints], ALLSELECTED()))` | grand-total trick |
| Complaints per Day | `DIVIDE([Complaints], COUNTROWS(dim_date))` | step 7 |
| MoM % (per day) | `VAR` + `DATEADD(..., -1, MONTH)` | `LAG()` |
| Decided Complaints | `CALCULATE([Complaints], is_decided = TRUE())` | `FILTER (WHERE ...)` |
| Late Replies | `COALESCE(CALCULATE([Complaints], is_untimely = TRUE()), 0)` | step 8 |
| % Late Replies | `DIVIDE([Late Replies], [Decided Complaints])` | step 8 |
| % Timely | `DIVIDE([Decided] - [Late], [Decided])` | step 8 |
| Share of All Late Replies | `DIVIDE([Late Replies], CALCULATE([Late Replies], REMOVEFILTERS()))` | step 9 subquery |

Percentages are formatted as **%** with 1 decimal, and counts with a thousands separator. All measures live in `fact_complaints`.

**Why `COALESCE` on Late Replies:** counting zero rows returns BLANK in DAX, so companies that were never late showed empty cells. "Never late" is a finding, so it should show **0**.

### 7.3 Page 1: Overview, "What are payment app users complaining about?"

| Visual | Set-up | Title (states the finding) |
|---|---|---|
| 3 cards | Complaints, % Timely, Late Replies | — |
| Line chart | `Complaints per Day` by `month_name`. Visual filter `is_partial_month = False`. Axis sorted by `month_name`, ascending. | "Complaints over time": average per day, full months only |
| Clustered bar chart | `Complaints` by `root_cause_short`, data labels on, `% of Complaints` as tooltip | "Fraud drives almost half of all complaints" |

### 7.4 Page 2: Teams and companies, "Which team should fix what, and who replies late?"

Pages 2 and 3 of the first draft were merged into one, so the LinkedIn post can use just two images.

| Visual | Set-up | Title |
|---|---|---|
| Stacked bar chart | `Complaints` by `issue`, legend `root_cause_short` | "Complaints by issue": the 16 types, grouped by root cause |
| Table | root cause, owner team, Complaints, % of Complaints, % Late Replies, Share of All Late Replies. Red gradient on the last column. | "Transaction failures are 1 in 4 complaints but half of all late replies" |
| Clustered bar chart | `% Late Replies` by company. **Visual** filters: `is_ranked = True` and **Top N = 10** by % Late Replies. | "Top 10 companies by % late" |
| Card | Share of All Late Replies, visual filter root cause = Transaction failure → 51.6% | — |
| Text box | "Where to act first": three findings in plain words | — |

**Why the company filter is on the visual, not the page:** a page filter would also cut the root-cause table down to the 31 ranked companies (37,218 → 33,569 complaints).

### 7.5 Design rules applied

- **Action titles:** say what the chart means, not what it plots.
- **One chart, one question.** A donut chart with 31 slices and a gauge that mixed three units were removed.
- **Emphasise one thing:** conditional formatting only on the number that matters (51.6%).
- **Layout:** KPIs top-left, then the trend, then the breakdown. Edges aligned, and the canvas filled.
- **Plain labels:** short root-cause names, no field names like `root_cause_short` on screen.

### 7.6 Export

The report was exported to PDF. Pages 1 and 2 were rendered to `images/01_overview.png` and `images/02_teams_companies.png` (2952 × 1692) with PyMuPDF, for the README and the LinkedIn post.

## 8. Checking the dashboard against the SQL

Every dashboard number was compared with the SQL output before it was trusted.

| Check | SQL | Power BI | |
|---|---|---|---|
| Complaints | 37,218 | 37,218 | ✅ |
| % Timely (decided) | 97.8% | 97.8% | ✅ |
| Late replies | 791 | 791 | ✅ |
| Fraud share of complaints | 48.0% | 48.0% | ✅ |
| Transaction failure share of late replies | 51.6% | 51.6% | ✅ |
| TClub % late / share of late replies | 86.0% / 31.1% | 86.0% / 31.1% | ✅ |
| Ranked companies: complaints / late / share | 33,569 / 432 / 54.6% | 33,569 / 432 / 54.6% | ✅ |
| Complaints per day, Nov 2025 → Sep 2026 | 86.8 → 114.8 | ≈ 87 → 115 | ✅ |

Two dashboard errors were caught this way and fixed: cards that had accidentally picked up the partial-month filter (35K / 756 instead of 37K / 791), and a line chart sorted by value instead of by date.

## 9. Findings

1. **Fraud is the biggest problem, but it's handled on time.** 48.0% of complaints (17,878), yet only 1.3% got a late reply. *Ops action: fraud needs prevention (fewer scams getting through), not faster replies.*
2. **Late replies come from a few companies, above all one.** TClub answered 86.0% of its complaints late (246 of 286): under 1% of complaints but 31.1% of all late replies. 20 of the 31 large companies were never late. *Ops action: treat lateness as a partner problem to escalate, not an industry-wide process gap.*
3. **Transaction failures are 1 in 4 complaints but half of all late replies** (51.6%). Much of it is TClub: without it, transaction failures are late 2.5% of the time, the same as fees and disclosures and about twice the rate for fraud. *Ops action: Payment operations should start with TClub.*
4. **Volume is growing:** +32% complaints per day in a year (86.8 → 114.8). *Ops action: plan capacity on the current rate, not last year's.*

## 10. Problems met and how they were fixed

| Problem | Cause | Fix | Lesson |
|---|---|---|---|
| `pip install duckdb` failed | no DuckDB package for Python 3.15 yet | use `py -3.13` | check that a library supports your Python version |
| `ModuleNotFoundError: duckdb` in VS Code | VS Code was using Python 3.15 | run with `py -3.13` or pick 3.13 as the interpreter | each Python version has its own packages |
| `winget` certificate error | Microsoft Store source | `winget install ... --source winget` | — |
| Parser error on alias `days` (and later `rows`, `first`, `last`) | reserved words in DuckDB | choose another alias, e.g. `days_covered` | avoid SQL keywords as names |
| `IndexError` in `data.py` | DuckDB's `PIVOT` statement isn't split correctly by `extract_statements` | pivot with `COUNT(*) FILTER (WHERE ...)` | conditional aggregation works in any SQL database |
| TClub's share of late replies showed 56.9% | divided by the ranked companies' total (432), not all (791) | divide by a subquery over the whole table | always ask "a share of *what*?" |
| Power BI made the company relationship **many-to-many** | a company spelled in two capitalisations; Power BI ignores case | merge spellings in the clean view; make the uniqueness check case-insensitive | test keys the way the tool that uses them does |
| Edit still failed after the fix | Power BI still held the old data | **Home → Refresh** | — |
| Months in the wrong order | `month_name` is text | Sort by column → `month_sort`, then sort the axis by month | sorting has two levels: column and visual |
| Cards showed 35K / 756 | the partial-month filter landed on the cards | remove it, keeping it on the line chart only | check numbers after every change |
| "Count of root_cause_short = 5" | a text column dropped into a value well | use the explicit measure; text goes on axes | implicit vs explicit measures |
| A 100% stacked bar with every bar full | wrong visual type | stacked bar chart | 100% charts compare shares *within* a bar |
| Blank cells for "never late" companies | DAX returns BLANK for zero rows | `COALESCE(..., 0)` | blank ≠ zero |
| `git commit -F -` failed in PowerShell 5.1 | PowerShell can't pipe a here-string to Git | write the message to a file, then `git commit -F file` | — |
| MSSQL extension flagged DuckDB SQL as errors | it checks against T-SQL rules | ignore it for DuckDB files | an editor warning isn't a database error |

## 11. Caveats

- **Complaints are self-selected:** they show who complained, not how often problems happen. Big companies get more complaints partly because they have more customers.
- **Rates, not counts:** companies are compared on % late with a minimum of 100 complaints. Raw counts mostly reflect company size.
- **"Timely" ≠ "resolved":** the CFPB only records whether the company replied within the deadline.
- **Root-cause mapping is a judgement:** 3 issues could fit more than one group. The choices are documented, and changing the seed CSV reruns everything.
- **One year of data:** the trend shows growth, but a single year can't separate growth from seasonality.

## 12. What's next

- [ ] Final polish of the dashboard text (titles, labels, the insight box wording), then regenerate the two images
- [ ] Reload SQL Server (`py -3.13 load_sqlserver.py`): it still holds the data from before the company-name fix
- [ ] `BRIEF.md`: a one-page brief for an ops manager
- [ ] LinkedIn post and CV line
- [ ] Sprints 2 and 3 of the portfolio plan

## 13. Concepts used

| Area | Concepts |
|---|---|
| **SQL** | views, CTEs (`WITH`), `LEFT JOIN`, `ANTI JOIN`, `GROUP BY` / `HAVING`, `COUNT(*) FILTER (WHERE ...)`, window functions (`SUM() OVER ()`, `LAG`, `RANK`, `ROW_NUMBER ... PARTITION BY`), `arg_max`, `generate_series`, `strptime`, `COPY ... TO`, pipeline guards with `error()` |
| **Data modelling** | seed/mapping tables, star schema, fact vs dimension, primary keys, referential integrity (orphans), sort helper columns, date table |
| **Data quality** | uniqueness, validity, consistency, NULL handling, "checks that pass are still evidence" |
| **Analysis** | shares and cumulative shares (Pareto), per-day normalisation, partial periods, minimum-volume thresholds, rates vs counts, concentration checks |
| **Python** | running SQL files from a script, pyodbc, bulk insert in one transaction |
| **Power BI** | Desktop vs Service, Parquet import, relationships (\*:1, single direction), Mark as date table, Sort by column, explicit DAX measures (`CALCULATE`, `DIVIDE`, `ALLSELECTED`, `REMOVEFILTERS`, `DATEADD`, `VAR`, `COALESCE`), filter levels (visual / page / report), Top N filter, conditional formatting, action titles |
| **Git** | branches, fast-forward merge, commit messages, `.gitignore` for data and secrets |
