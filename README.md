# Payments Complaint Intelligence

**What a digital payments operations team should fix first, from real U.S. consumer complaints.**

> Status: Sprint 1. SQL pipeline, analysis and 2-page Power BI dashboard are done; the one-page ops brief is next.

## Problem

Payments companies get thousands of complaints, but the volume alone doesn't tell an operations team where to act. This project uses the CFPB Consumer Complaint Database to find the main root causes of digital payments complaints, which companies respond worst, and what an ops team should fix first.

## Data

| | |
|---|---|
| Source | [CFPB Consumer Complaint Database](https://www.consumerfinance.gov/data-research/consumer-complaints/) |
| Filter | Product = "Money transfer, virtual currency, or money service" (includes the "Mobile or digital wallet" sub-product) |
| Date received | 19 Oct 2025 – 16 Oct 2026 |
| Rows | 37,218 complaints, 476 companies (one company spelled two ways in the raw data is merged) |
| Biggest sub-product | Mobile or digital wallet, 19,370 complaints (52%) |

The raw data isn't stored in this repo. [data/README.md](data/README.md) explains how to download it.

## Method

For every step in detail (what was done, why, the checks, and the problems fixed along the way), see the [build report](docs/BUILD_REPORT.md).

```
CSV → 01 load → 02 clean → 03 checks → 04 map root causes → 05 join → 06–09 analysis → 10 star schema → 11 export → Power BI
      (text)    (typed)    (sanity)    (seed CSV + checks)   (+teams)  (shares, trend,  (fact + dims)    (Parquet)
                                                                        timeliness,
                                                                        companies)
```

1. **Load** (`sql/01_load_raw.sql`): the CSV goes into a DuckDB table `raw`, with every column as text so no value is lost to a wrong type guess.
2. **Clean** (`sql/02_clean_view.sql`): a typed view `complaints_clean` parses the ISO 8601 UTC timestamps, turns the literal `"None"` into NULL, masks out `XXXXX` ZIP codes, splits Tags into two flags and adds `days_to_company`.
3. **Check** (`sql/03_checks.sql`): row counts match (37,218 in and out), no dates fail to parse, plus a summary of the date range and response times.
4. **Map root causes** (`sql/04_root_cause_mapping.sql`): loads `sql/seeds/issue_root_cause.csv`, which maps the 16 CFPB issues to 5 root causes and the team that owns each. The pipeline stops if any issue is unmapped, misspelled or listed twice.
5. **Join** (`sql/05_complaints_mapped.sql`): view `complaints_mapped` = every clean complaint plus `root_cause` and `owner_team`. Checks that the join keeps exactly 37,218 rows.
6. **Issue shares** (`sql/06_issue_shares.sql`): each issue's share of all complaints, using a grand-total window function.
7. **Monthly trend** (`sql/07_monthly_trend.sql`): complaints per day by month (fair across month lengths), with the partial first and last months flagged, plus a month × root cause table.
8. **Timely response** (`sql/08_timely_response.sql`): on-time reply rate, measured on decided complaints (the 969 still "In progress" are left out), overall and by root cause.
9. **Company ranking** (`sql/09_company_ranking.sql`): companies with 100+ complaints (31 companies, 90% of volume) ranked by share of late replies, with each company's main root cause.
10. **Power BI model** (`sql/10_powerbi_model.sql`): reshapes the data into a star schema (a `fact_complaints` table with `dim_date`, `dim_company` and `dim_root_cause`) and checks that every key matches and is unique.
11. **Export** (`sql/11_export.sql`): writes the star schema to `exports/powerbi/*.parquet`, `complaints_mapped` to CSV and Parquet, and small summary CSVs (`exports/summary_*.csv`) that are committed to the repo.
   - **SQL Server** (`load_sqlserver.py`): optionally also publishes it to a SQL Server Express database `PaymentsComplaints`, table `dbo.complaints_mapped`, with T-SQL scripts in `sql_server/` (create table, then checks that match the DuckDB results).
12. **Dashboard** (`powerbi/payments_complaints.pbix`): Power BI, 2 pages (overview; teams and companies). Setup guide and DAX measures in [`powerbi/`](powerbi/README.md). Every dashboard number was checked against the SQL output.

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

1. **Fraud is the biggest problem, but it's handled on time.** Fraud and unauthorized activity is 48.0% of complaints (17,878 of 37,218), yet only 1.3% of those got a late reply. *For ops: fraud needs prevention (fewer scams), not faster replies.*
2. **Late replies come from a few companies, above all one.** TClub answered 86.0% of its complaints late (246 of 286). It has under 1% of complaints but 31.1% of all late replies. 20 of the 31 companies with 100+ complaints, including PayPal, Chase and Wells Fargo, were never late. *For ops: lateness is a partner problem to escalate, not an industry-wide process gap.*
3. **Transaction failures are 1 in 4 complaints but half of all late replies** (51.6%, 408 of 791). Much of this is TClub: without it, transaction failures are answered late 2.5% of the time, the same as fees and disclosures and still about twice the rate for fraud (1.0%). *For ops: payment operations has the slowest replies, and TClub is the first place to look.*

Volume is also growing: complaints per day rose from 86.8 in Nov 2025 to 114.8 in Sep 2026 (+32%, full months only).

## Dashboard

![Overview page](images/01_overview.png)

![Teams and companies page](images/02_teams_companies.png)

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

`data.py` runs every file in `sql/` in numbered order and writes the four Power BI tables to `exports/powerbi/`. [`powerbi/README.md`](powerbi/README.md) explains how to load them.

## Repo layout

```
payments-complaints/
├── data.py            runs the SQL pipeline
├── sql/               01_load_raw → 11_export (+ seeds/ mapping CSV)
├── powerbi/           Power BI setup guide and DAX measures
├── sql_server/        T-SQL to publish the data to SQL Server
├── load_sqlserver.py  copies complaints_mapped into SQL Server
├── data/              raw CSV + DuckDB file (not in Git)
├── exports/           files for Power BI
├── images/            dashboard screenshots
├── docs/              step-by-step build report
├── linkedin/          carousel generator (Python → HTML → PDF) and the PDF
├── BRIEF.md           one-page ops brief
└── LEARNING_LOG.md    what I learned each session
```
