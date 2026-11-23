# Payments Complaint Intelligence

**What a digital payments operations team should fix first, from real U.S. consumer complaints.**

> Status: Sprint 1 in progress (19 Oct – 1 Nov 2026). Load, clean, quality checks and export are done; analysis, dashboard and brief are next.

## Problem

Payments companies get thousands of complaints, but the volume alone doesn't tell an operations team where to act. This project uses the CFPB Consumer Complaint Database to find the main root causes of digital payments complaints, which companies respond worst, and what an ops team should fix first.

## Data

| | |
|---|---|
| Source | [CFPB Consumer Complaint Database](https://www.consumerfinance.gov/data-research/consumer-complaints/) |
| Filter | Product = "Money transfer, virtual currency, or money service" (includes the "Mobile or digital wallet" sub-product) |
| Date received | 19 Oct 2025 – 16 Oct 2026 |
| Rows | 37,218 complaints, 477 companies |
| Biggest sub-product | Mobile or digital wallet, 19,370 complaints (52%) |

The raw data isn't stored in this repo. [data/README.md](data/README.md) explains how to download it.

## Method

```
CSV → 01_load_raw → 02_clean_view → 03_checks → 04_root_cause_mapping → 05_complaints_mapped → 06_issue_shares → 07_export → Power BI
      (all text)    (typed view)    (sanity)    (seed CSV + checks)     (join)                 (analysis)        (CSV + Parquet)
```

1. **Load** (`sql/01_load_raw.sql`): the CSV goes into a DuckDB table `raw`, with every column as text so no value is lost to a wrong type guess.
2. **Clean** (`sql/02_clean_view.sql`): a typed view `complaints_clean` parses the ISO 8601 UTC timestamps, turns the literal `"None"` into NULL, masks out `XXXXX` ZIP codes, splits Tags into two flags and adds `days_to_company`.
3. **Check** (`sql/03_checks.sql`): row counts match (37,218 in and out), no dates fail to parse, plus a summary of the date range and response times.
4. **Map root causes** (`sql/04_root_cause_mapping.sql`): loads `sql/seeds/issue_root_cause.csv`, which maps the 16 CFPB issues to 5 root causes and the team that owns each. The pipeline stops if any issue is unmapped, misspelled or listed twice.
5. **Join** (`sql/05_complaints_mapped.sql`): view `complaints_mapped` = every clean complaint plus `root_cause` and `owner_team`. Checks that the join keeps exactly 37,218 rows.
6. **Issue shares** (`sql/06_issue_shares.sql`): each issue's share of all complaints, using a grand-total window function.
7. **Export** (`sql/07_export.sql`): writes `complaints_mapped` to CSV and Parquet for Power BI.
   - **SQL Server** (`load_sqlserver.py`): optionally also publishes it to a SQL Server Express database `PaymentsComplaints`, table `dbo.complaints_mapped`, with T-SQL scripts in `sql_server/` (create table, then checks that match the DuckDB results).
8. **Analyse**: TODO (Sessions 1.3–1.4): monthly trend, company timely-response ranking with a minimum-volume threshold.
9. **Dashboard**: TODO (Sessions 1.5–1.6): Power BI, 3 pages (overview, issues, companies).

### Root cause mapping

| Root cause | Owner team | Complaints | Share |
|---|---|---|---|
| Fraud and unauthorized activity | Fraud and risk operations | 17,878 | 48.0% |
| Transaction failure or delay | Payment operations | 9,487 | 25.5% |
| Account access and management | Account operations | 6,439 | 17.3% |
| Fees and disclosures | Product and compliance | 1,807 | 4.9% |
| Customer service | Customer service | 1,607 | 4.3% |

Judgement calls: "Lost or stolen money order" counts as a transaction failure, and "Incorrect exchange rate" and "Overdraft, savings, or rewards features" count as fees and disclosures.

## Data quality

| Rule | Result | Decision |
|---|---|---|
| Uniqueness: duplicate Complaint ID | 0 | Nothing to fix |
| Validity: date did not parse | 0 of 37,218 | Nothing to fix |
| Consistency: sent to company before received | 0 | Nothing to fix |
| Missing values stored as the text `"None"` | Several columns | Converted to NULL |
| Sub-issue | `"None"` on every row | Column dropped |
| ZIP code fully masked (`XXXXX`) | Some rows | Converted to NULL |

## Key findings

TODO: three findings, each with a number and why it matters for an ops team.

1. …
2. …
3. …

## Dashboard

TODO: screenshots in `images/`.

## Caveats

- Complaints are self-selected: they show who complained, not how often problems happen.
- Raw counts mostly reflect company size, so companies are compared on rates with a minimum volume.
- "Timely response" means the company replied within the CFPB's time window. It doesn't mean the problem was solved.

## How to reproduce

Requires Python 3.13.

```powershell
git clone https://github.com/<your-username>/payments-complaints.git
cd payments-complaints
py -3.13 -m pip install -r requirements.txt
# download the CSV to data\complaints.csv (see data/README.md), then:
py -3.13 data.py
# optional: copy the clean data into SQL Server Express (needs ODBC Driver 17)
py -3.13 load_sqlserver.py
```

`data.py` runs every file in `sql/` in numbered order and writes `exports/complaints_mapped.parquet`, which the Power BI report loads.

## Repo layout

```
payments-complaints/
├── data.py            runs the SQL pipeline
├── sql/               01_load_raw → 07_export (+ seeds/ mapping CSV)
├── sql_server/        T-SQL to publish the data to SQL Server
├── load_sqlserver.py  copies complaints_mapped into SQL Server
├── data/              raw CSV + DuckDB file (not in Git)
├── exports/           files for Power BI
├── images/            dashboard screenshots
├── BRIEF.md           one-page ops brief
└── LEARNING_LOG.md    what I learned each session
```
