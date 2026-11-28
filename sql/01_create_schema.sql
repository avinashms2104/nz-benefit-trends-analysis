/* =====================================================================================
   01_create_schema.sql
   Creates the NZBenefitTrends database and its star schema.

   Star schema
     Dimensions : dim_quarter, dim_benefit_type, dim_recipient_group
     Facts      : fact_benefit_recipients   (quarter x benefit type)
                  fact_recipient_group      (quarter x recipient group)
                  fact_labour_market        (quarter, unemployment)

   Run in SSMS connected to localhost\SQLEXPRESS. Safe to re-run: it drops and rebuilds
   the tables.
   ===================================================================================== */

IF DB_ID('NZBenefitTrends') IS NULL
    CREATE DATABASE NZBenefitTrends;
GO

USE NZBenefitTrends;
GO

-- Drop facts first (they reference the dimensions), then dimensions
DROP VIEW  IF EXISTS dbo.vw_benefit_quarter;
DROP TABLE IF EXISTS dbo.fact_labour_market;
DROP TABLE IF EXISTS dbo.fact_recipient_group;
DROP TABLE IF EXISTS dbo.fact_benefit_recipients;
DROP TABLE IF EXISTS dbo.dim_recipient_group;
DROP TABLE IF EXISTS dbo.dim_benefit_type;
DROP TABLE IF EXISTS dbo.dim_quarter;
GO

/* ---------------------------------------------------------------- dimensions */

CREATE TABLE dbo.dim_quarter (
    quarter_key      INT          NOT NULL PRIMARY KEY,   -- e.g. 20263 = 2026 Q3
    quarter_end      DATE         NOT NULL UNIQUE,        -- last day of the quarter
    calendar_year    SMALLINT     NOT NULL,
    quarter_of_year  TINYINT      NOT NULL CHECK (quarter_of_year BETWEEN 1 AND 4),
    quarter_label    VARCHAR(8)   NOT NULL,               -- e.g. 'Sep 2026'
    fiscal_year      SMALLINT     NOT NULL,               -- NZ government year ends 30 June
    period           VARCHAR(20)  NOT NULL,               -- Pre-COVID / COVID / Post-COVID
    is_estimate      BIT          NOT NULL                -- MSD estimate before Welfare Reform
);

CREATE TABLE dbo.dim_benefit_type (
    benefit_type_key  INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    benefit_type_name VARCHAR(50)  NOT NULL UNIQUE,
    sort_order        TINYINT      NOT NULL
);

CREATE TABLE dbo.dim_recipient_group (
    group_key       INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    benefit_scope   VARCHAR(30)  NOT NULL,   -- 'Main benefits' or 'Jobseeker Support'
    characteristic  VARCHAR(40)  NOT NULL,   -- e.g. 'Age group'
    category        VARCHAR(80)  NOT NULL,   -- e.g. '18-24 years'
    sort_order      TINYINT      NOT NULL,
    CONSTRAINT uq_recipient_group UNIQUE (benefit_scope, characteristic, category)
);

/* --------------------------------------------------------------------- facts */

CREATE TABLE dbo.fact_benefit_recipients (
    quarter_key       INT     NOT NULL REFERENCES dbo.dim_quarter (quarter_key),
    benefit_type_key  INT     NOT NULL REFERENCES dbo.dim_benefit_type (benefit_type_key),
    recipients        INT     NOT NULL CHECK (recipients >= 0),
    source_release    CHAR(7) NOT NULL,       -- MSD release the figure came from, e.g. '2026-09'
    CONSTRAINT pk_fact_benefit_recipients PRIMARY KEY (quarter_key, benefit_type_key)
);

CREATE TABLE dbo.fact_recipient_group (
    quarter_key     INT     NOT NULL REFERENCES dbo.dim_quarter (quarter_key),
    group_key       INT     NOT NULL REFERENCES dbo.dim_recipient_group (group_key),
    recipients      INT     NOT NULL CHECK (recipients >= 0),
    source_release  CHAR(7) NOT NULL,
    CONSTRAINT pk_fact_recipient_group PRIMARY KEY (quarter_key, group_key)
);

CREATE TABLE dbo.fact_labour_market (
    quarter_key            INT          NOT NULL PRIMARY KEY REFERENCES dbo.dim_quarter (quarter_key),
    unemployment_rate_pct  DECIMAL(4,1) NOT NULL,   -- seasonally adjusted, Stats NZ HLFS
    unemployed_thousands   DECIMAL(6,1) NOT NULL
);
GO

PRINT 'NZBenefitTrends schema created.';
