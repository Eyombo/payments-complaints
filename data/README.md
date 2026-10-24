# Getting the data

The raw files in this folder aren't in Git: they're large and can be downloaded again at any time.

1. Open the [CFPB Consumer Complaint Database](https://www.consumerfinance.gov/data-research/consumer-complaints/search/).
2. Filter **Product** to "Money transfer, virtual currency, or money service".
3. Set **Date received** to the period you want to analyse.
4. Export as CSV and save it here as `data/complaints.csv`.
5. From the repo root, run `py -3.13 data.py`. This builds `data/complaints.duckdb` and the files in `exports/`.

The current analysis uses complaints received from 19 Oct 2025 to 16 Oct 2026 (37,218 rows).
