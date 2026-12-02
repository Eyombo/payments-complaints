# Run the SQL pipeline in the sql/ folder against the DuckDB database.
# Run with Python 3.13 (`py -3.13 data.py`) - DuckDB has no build for 3.15 yet.
#
# All the data logic lives in the .sql files; this script only runs them, in
# filename order (01_, 02_, 03_ ...), and prints each query's result.

import os
from pathlib import Path

import duckdb

# Work from the folder this script lives in (the repo root), so the relative
# paths in the .sql files (data/..., exports/...) resolve the same way no
# matter which folder you start the script from.
os.chdir(Path(__file__).resolve().parent)

# Open (or create) the database file. It lives in data/, which is kept out of
# GitHub by .gitignore, because it can be rebuilt from the CSV at any time.
con = duckdb.connect("data/complaints.duckdb")

# The export step (11_export.sql) writes files here; DuckDB's COPY cannot
# create folders itself, so make sure they exist first.
# parents=True also creates exports/ if it is missing.
Path("exports/powerbi").mkdir(parents=True, exist_ok=True)

# sorted() runs the files in numbered order, so each step can rely on the last.
for sql_file in sorted(Path("sql").glob("*.sql")):
    print(f"\n=== {sql_file.name} ===")

    # extract_statements() splits a file into its separate SQL statements, so
    # the result of every query can be shown, not just the last one.
    for statement in con.extract_statements(sql_file.read_text()):
        result = con.sql(statement.query)

        # Only queries that return rows (SELECT, DESCRIBE) have something to show;
        # CREATE / DROP statements return None.
        if result is not None:
            result.show()
