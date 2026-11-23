-- 01_create_table.sql  (T-SQL, for SQL Server)
-- Creates the PaymentsComplaints database and an empty, typed table for the
-- mapped complaints. load_sqlserver.py runs this, then fills the table with
-- the rows from DuckDB's `complaints_mapped` view (clean data + root cause).
--
-- "GO" is not SQL: it is a batch separator. SQL Server needs CREATE DATABASE
-- to finish before the next batch can USE it, so the file is split there.

-- Create the database only if it does not exist yet, so re-runs are safe.
IF DB_ID('PaymentsComplaints') IS NULL
  CREATE DATABASE PaymentsComplaints;
GO

-- Run everything below inside the new database (not the default `master`).
USE PaymentsComplaints;
GO

-- Start from an empty table on every run, so the data always matches DuckDB.
-- complaints_clean is the earlier version of this table (before the root
-- cause columns existed); it is dropped so only the current table remains.
DROP TABLE IF EXISTS dbo.complaints_clean;
DROP TABLE IF EXISTS dbo.complaints_mapped;
GO

-- Column types mirror the DuckDB view. Text widths leave headroom above the
-- longest value measured in the data (e.g. company names are at most 67 chars).
CREATE TABLE dbo.complaints_mapped (
  -- PRIMARY KEY: each complaint appears once, and lookups by ID are fast.
  complaint_id            BIGINT        NOT NULL PRIMARY KEY,

  -- DATETIME2(0) = date and time to the second. Times are UTC.
  date_received           DATETIME2(0)  NOT NULL,
  date_sent_to_company    DATETIME2(0)  NOT NULL,

  -- Date-only and first-of-month versions, for daily / monthly grouping.
  received_date           DATE          NOT NULL,
  sent_date               DATE          NOT NULL,
  received_month          DATE          NOT NULL,
  sent_month              DATE          NOT NULL,

  -- Days from CFPB receipt to the company; DECIMAL keeps exactly 2 decimals.
  days_to_company         DECIMAL(8, 2) NOT NULL,

  -- What the complaint is about. NVARCHAR stores any characters (Unicode).
  product                 NVARCHAR(100) NOT NULL,
  sub_product             NVARCHAR(100) NOT NULL,
  issue                   NVARCHAR(100) NOT NULL,

  -- The company and its replies; public response is often blank (NULL).
  company                 NVARCHAR(200) NOT NULL,
  company_public_response NVARCHAR(200) NULL,
  company_response        NVARCHAR(50)  NOT NULL,

  -- BIT is SQL Server's true/false type: 1 = true, 0 = false.
  timely_response         BIT           NOT NULL,

  -- Consumer location; NULL where the CFPB had none or masked it fully.
  state                   NVARCHAR(50)  NULL,
  zip_code                VARCHAR(10)   NULL,
  submitted_via           NVARCHAR(20)  NOT NULL,

  -- Tag flags split out of the original Tags text.
  is_older_american       BIT           NOT NULL,
  is_servicemember        BIT           NOT NULL,

  -- From the root cause mapping (sql/seeds/issue_root_cause.csv).
  -- NOT NULL: the DuckDB pipeline already guarantees every issue is mapped.
  root_cause              NVARCHAR(100) NOT NULL,
  owner_team              NVARCHAR(100) NOT NULL
);
GO
