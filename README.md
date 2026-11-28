# Early Warning for Welfare Demand: New Zealand Main Benefit Trends (2013–2026)

**An end-to-end analytics project on public NZ government data:** requirements → data cleaning (Python) → SQL Server star schema → SQL analysis → forecasting with honest back-testing → Power BI dashboard → findings and recommendations.

**Python · pandas · statsmodels · SQL Server (T-SQL) · Power BI · DAX · data modelling · time-series forecasting**

![Power BI overview page](docs/figures/dashboard_overview.png)

## At a glance

**The question:** how is demand for main benefits in New Zealand changing, who is driving it, what will Jobseeker Support look like over the next year, and does unemployment give an early warning?

**Key findings (September 2026)**
- About **417,000 people** are on a main benefit, **+1.7%** on a year earlier. Jobseeker Support is at a **record level** (220,611) after 14 straight quarters of year-on-year growth, but growth has slowed to 1.3%.
- **18–24 year olds are growing fastest**: +31.8% on Jobseeker Support in three years.
- **45% of Jobseeker recipients** now have a health condition or disability, up 40% in numbers since 2022.
- **75.2%** of main benefit recipients have been on a benefit for more than a year, level with the highest share since 2016.
- **Forecast:** Jobseeker Support stays at about **216,000–223,000** to September 2027. The model beat both simple baselines in back-testing (3.3% average error vs 3.8% and 7.7%).
- **Unemployment is not an early warning.** It moves with Jobseeker numbers, not ahead of them.

Full write-up: [findings and recommendations](docs/findings_and_recommendations.md) · Business questions: [requirements brief](docs/requirements_brief.md) · Dashboard: [PDF export](powerbi/nz_benefit_trends.pdf)

## Dashboard

| Who is driving the growth? | Health condition vs Work Ready |
|---|---|
| ![Age groups](docs/figures/dashboard_age_groups.png) | ![Health vs Work Ready](docs/figures/dashboard_health_vs_work_ready.png) |

![Forecast page](docs/figures/dashboard_forecast.png)

## How it was built

### 1. Requirements
A short [requirements brief](docs/requirements_brief.md) sets out five business questions, the users, the KPIs and the scope before any analysis.

### 2. Data cleaning ([`src/clean_data.py`](src/clean_data.py))
- Combines **three MSD releases** (2016, 2021, 2026) into one 15-year quarterly series. Each release covers only five years.
- Handles **different layouts between releases** (dates as text or real dates; labels on separate or shared rows).
- Where releases overlap, keeps the newest figure and saves a side-by-side check (differences are MSD's small random rounding).
- Flags **pre-July 2013 figures as estimates** (Welfare Reform), leaves out ethnicity (method changed in 2021), and avoids the characteristic tables in the 2016 release, where some values are misaligned.
- Reads the Stats NZ labour market file **directly from the ZIP** (760 MB unzipped).
- **Fails loudly** if quarters are missing or benefit types don't add up to the total.

### 3. SQL Server star schema ([`sql/`](sql))

```
dim_quarter ──┬── fact_benefit_recipients ── dim_benefit_type
              ├── fact_recipient_group ───── dim_recipient_group
              └── fact_labour_market
```

Primary and foreign keys, check constraints and a surrogate-key lookup on load. [`03_analysis_queries.sql`](sql/03_analysis_queries.sql) answers the business questions with **12 queries** using CTEs, window functions (`LAG`, `RANK`, `ROW_NUMBER`, rolling averages), conditional aggregation, a **gaps-and-islands** query for growth streaks, and a **Pearson correlation written in SQL**.

### 4. Forecasting ([`src/forecast.py`](src/forecast.py))
- **Rolling-origin back-test:** forecasts made from 13 past quarters using only the data available at that time.
- Compares **Holt-Winters (damped trend, quarterly seasonality)** with two baselines a planner could use instead.

| Method | 1 qtr | 2 qtrs | 3 qtrs | 4 qtrs | Average |
|---|---|---|---|---|---|
| **Holt-Winters (damped)** | **1.3%** | **2.5%** | **4.0%** | **5.2%** | **3.3%** |
| Naive with drift | 2.3% | 3.2% | 4.4% | 5.3% | 3.8% |
| Seasonal naive | 8.4% | 7.7% | 7.4% | 7.4% | 7.7% |

*Mean absolute percentage error by forecast horizon.*

- 80% prediction interval by simulation. The early-warning check (unemployment vs Jobseeker growth at lags 0–4) gives the same results in Python and SQL.

### 5. Power BI ([`powerbi/`](powerbi))
- Imports the star schema from SQL Server, with **single-direction, many-to-one relationships**.
- **DAX measures** for the latest quarter, the same quarter last year, year-on-year growth, long-term share and health condition share.
- A custom report theme ([`nz_benefit_theme.json`](powerbi/nz_benefit_theme.json)) and four pages: Overview, Age groups, Health vs Work Ready, Forecast.

## Run it yourself

```
pip install -r requirements.txt
python src/clean_data.py        # raw files -> data/processed
python src/build_load_sql.py    # writes sql/02_load_data.sql
python src/forecast.py          # back-test, forecast, chart
```
Then run `sql/01_create_schema.sql`, `sql/02_load_data.sql` and `sql/03_analysis_queries.sql` in SQL Server (tested on SQL Server 2025 Express), and open `powerbi/nz_benefit_trends.pbix`.

**Raw data:** the three MSD Excel files are included in `data/raw`. The Stats NZ file is too large for GitHub: download *Labour market statistics: September 2026 quarter – CSV* from stats.govt.nz and place the ZIP in `data/raw`.

## Repository structure

```
├── data/raw/            MSD national data tables (2016, 2021, 2026 releases)
├── data/processed/      clean CSVs, back-test results, forecast
├── docs/                requirements brief, findings, figures
├── powerbi/             report (.pbix), PDF export, theme
├── sql/                 schema, load script, analysis queries
└── src/                 Python: cleaning, SQL load builder, forecast
```

## Data sources
- Ministry of Social Development, *Benefit Fact Sheets*, national level data tables (September 2016, 2021 and 2026 releases). msd.govt.nz
- Stats NZ, *Labour market statistics: September 2026 quarter*, Household Labour Force Survey (seasonally adjusted unemployment rate). stats.govt.nz

This is an independent portfolio project using public data. It does not represent the views of MSD or Stats NZ.

---
**Avinash M** · MSc Data Science, University of Auckland · [LinkedIn](https://www.linkedin.com/in/avinash-m-5a879531b) · [GitHub](https://github.com/avinashms2104)
