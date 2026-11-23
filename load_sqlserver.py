# Copy the mapped complaints from DuckDB into SQL Server Express.
# Run after data.py, with Python 3.13: `py -3.13 load_sqlserver.py`
#
# DuckDB stays the place where the data is loaded and cleaned (sql/ folder).
# This script publishes the finished `complaints_mapped` view (clean data +
# root cause and owner team) to a SQL Server database, so Power BI, SSMS or
# any other tool can query it on the server.
#
# Steps:
#   1. run sql_server/01_create_table.sql  (create database + empty table)
#   2. copy every row from DuckDB into that table
#   3. run sql_server/02_checks.sql        (row count + summary)

import os
import re
from pathlib import Path

import duckdb
import pyodbc

# Work from the repo root, so relative paths resolve wherever you start from.
os.chdir(Path(__file__).resolve().parent)

# How to reach the server:
# - ".\SQLEXPRESS" is the SQL Server Express instance on this computer.
# - Trusted_Connection=yes signs in with your Windows account (no password).
SERVER_CONNECTION = (
    "DRIVER={ODBC Driver 17 for SQL Server};"
    r"SERVER=.\SQLEXPRESS;"
    "Trusted_Connection=yes;"
)

# Columns in the order they are copied; must match the SQL Server table.
COLUMNS = [
    "complaint_id", "date_received", "date_sent_to_company",
    "received_date", "sent_date", "received_month", "sent_month",
    "days_to_company", "product", "sub_product", "issue",
    "company", "company_public_response", "company_response",
    "timely_response", "state", "zip_code", "submitted_via",
    "is_older_american", "is_servicemember",
    "root_cause", "owner_team",
]


def run_sql_file(cursor, path):
    """Run a T-SQL file batch by batch and print any query results."""
    print(f"\n=== {path.name} ===")

    # Split on lines that contain only "GO" (the T-SQL batch separator).
    batches = re.split(r"^\s*GO\s*$", path.read_text(), flags=re.MULTILINE | re.IGNORECASE)

    for batch in batches:
        if not batch.strip():
            continue
        cursor.execute(batch)

        # A batch can hold several queries; step through each result set.
        while True:
            # description is None for statements that return no rows (CREATE...).
            if cursor.description:
                headers = [col[0] for col in cursor.description]
                print(" | ".join(headers))
                for row in cursor.fetchall():
                    print(" | ".join(str(value) for value in row))
                print()
            if not cursor.nextset():
                break


# autocommit=True: each statement is saved immediately. CREATE DATABASE is
# not allowed inside a transaction, so it needs this.
server = pyodbc.connect(SERVER_CONNECTION, autocommit=True)
cursor = server.cursor()

# Step 1: create the database and an empty table.
run_sql_file(cursor, Path("sql_server/01_create_table.sql"))

# Step 2: read every clean row from DuckDB (read_only, so nothing changes there).
duck = duckdb.connect("data/complaints.duckdb", read_only=True)
rows = duck.sql(f"SELECT {', '.join(COLUMNS)} FROM complaints_mapped").fetchall()
duck.close()

# Build "INSERT INTO ... VALUES (?, ?, ...)"; each ? is filled from one row.
insert_sql = (
    f"INSERT INTO PaymentsComplaints.dbo.complaints_mapped ({', '.join(COLUMNS)}) "
    f"VALUES ({', '.join('?' for _ in COLUMNS)})"
)

# fast_executemany sends rows to the server in large batches instead of one
# round trip per row, which turns minutes into seconds.
cursor.fast_executemany = True

# Insert inside one transaction: either every row lands, or none do.
server.autocommit = False
cursor.executemany(insert_sql, rows)
server.commit()
server.autocommit = True
print(f"Copied {len(rows):,} rows from DuckDB to SQL Server.")

# Step 3: check the result.
run_sql_file(cursor, Path("sql_server/02_checks.sql"))

server.close()
