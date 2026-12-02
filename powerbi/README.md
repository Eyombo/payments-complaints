# Power BI setup

How to build the dashboard from the files in `exports/powerbi/`. About 30 minutes for the setup (steps 1–6), then the pages.

## The model (star schema)

```
                     dim_date
                  (1 row per day)
                        │ date
                        │
dim_company ──────── fact_complaints ──────── dim_root_cause
(1 row per    company  (1 row per     root_cause  (1 row per
 company)              complaint)                  root cause)
```

Each line is a **one-to-many relationship**: one company has many complaints. Filters flow from the small tables into the fact table, so clicking a company filters its complaints.

| Table | Rows | Key | Use it for |
|---|---|---|---|
| `fact_complaints` | 37,218 | `complaint_id` | the measures (counts, rates) |
| `dim_date` | 363 | `date` | months, weekdays, trend lines |
| `dim_company` | 476 | `company` | company names, `is_ranked`, `rank_slowest` |
| `dim_root_cause` | 5 | `root_cause` | root cause, owner team, short labels |

## 1. Build the files

```powershell
py -3.13 data.py
```

This writes the four `.parquet` files to `exports/powerbi/`.

## 2. Load the four tables

For each file: **Home › Get data › More… › search "Parquet" › Connect**, paste the file's full path, for example:

```
C:\Users\USER\Desktop\Basil\Basil Documents\LinkedIn\portfolio\payments-complaints\exports\powerbi\fact_complaints.parquet
```

Then **OK › Load**. Rename each query in the Data pane to match the table names above if Power BI named it differently. The measures refer to these names.

Parquet keeps the column types, so no type fixing is needed.

## 3. Link the tables

Open **Model view** (third icon on the left). Power BI may have linked `company` and `root_cause` itself, because the column names match. Drag to create any missing ones:

| From (many side) | To (one side) |
|---|---|
| `fact_complaints[received_date]` | `dim_date[date]` |
| `fact_complaints[company]` | `dim_company[company]` |
| `fact_complaints[root_cause]` | `dim_root_cause[root_cause]` |

Double-click each line and check: **Many to one (\*:1)** and cross-filter direction **Single**.

## 4. Mark the date table

Select `dim_date` › **Table tools › Mark as date table** › choose `date`. This is what makes the month-over-month measure work.

## 5. Fix the sort orders

Text sorts alphabetically by default (Apr, Aug, Dec…). For each row below, select the column in the Data pane, then **Column tools › Sort by column**:

| Column | Sort by |
|---|---|
| `dim_date[month_name]` | `month_sort` |
| `dim_date[weekday_name]` | `weekday_sort` |
| `dim_root_cause[root_cause_short]` | `sort_order` |

## 6. Add the measures and tidy up

1. Add each measure from [`measures.dax`](measures.dax) (**Home › New measure**, paste, Enter). Set the `%` ones to **Percentage** format in Measure tools.
2. In `fact_complaints`, right-click `received_date`, `company` and `root_cause` › **Hide in report view**. You'll use the dimension columns instead, which keeps filters going the right way.

## 7. Pages

Titles state the finding ("Almost half of all complaints are about fraud"), not the fields.

**Page 1: Overview.** *What is the problem?*
- Cards: `Complaints`, `% Timely`, `Late Replies`
- Line chart: `Complaints per Day` by `dim_date[month_name]` (axis sorted by `month_name`, ascending), with a visual filter `dim_date[is_partial_month]` = False
- Clustered bar chart: `Complaints` by `dim_root_cause[root_cause_short]`, data labels on, `% of Complaints` as a tooltip

**Page 2: Teams and companies.** *Who should fix what, and who replies late?*
- Two headline cards: `Share of All Late Replies` with a visual filter `root_cause_short` = Transaction failure (51.6%), and with `company` = TClub Inc (31.1%)
- Stacked bar chart: `Complaints` by `fact_complaints[issue]`, legend `root_cause_short`
- Table: `root_cause_short`, `owner_team`, `Complaints`, `% of Complaints`, `% Late Replies`, `Share of All Late Replies` (background colour gradient on the last column)
- Clustered bar chart: `% Late Replies` by `dim_company[company]`, visual filters `is_ranked` = True and Top N 10 by `% Late Replies`
- Text box: "Where to act first", the three findings in plain words

The companies filter is on the **visual**, not the page: a page filter would also cut the root cause table down to the 31 ranked companies.

## 8. Check against SQL

The dashboard should show the same numbers as the SQL output:

| Check | Expected |
|---|---|
| `Complaints`, no filters | 37,218 |
| `% Timely`, no filters | 97.8% |
| Fraud `% of Complaints` | 48.0% |
| TClub `% Late Replies` | 86.0% |
| TClub `Share of All Late Replies` | 31.1% |

## 9. Save

Save as `powerbi/payments_complaints.pbix`. Save screenshots of the two pages as `images/01_overview.png` and `images/02_teams_companies.png` for the main README.

If the project folder moves, update the file paths in **Transform data › Data source settings › Change source**.
