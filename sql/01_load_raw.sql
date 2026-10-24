-- 01_load_raw.sql
-- Step 1: copy the CFPB complaints CSV into a table named `raw`, untouched.
--
-- Everything is loaded as text (all_varchar = true) so nothing is lost to a
-- wrong type guess, e.g. masked ZIP codes like "735XX". Types are applied in
-- the next step (02_clean_view.sql), which keeps "load" and "clean" separate.

-- CREATE OR REPLACE lets this script be re-run without "table exists" errors.
CREATE OR REPLACE TABLE raw AS
SELECT *
FROM read_csv(
  'data/complaints.csv', -- relative to the repo root (data.py runs from there)
  header      = true, -- first line holds the column names
  all_varchar = true  -- read every column as text
);
