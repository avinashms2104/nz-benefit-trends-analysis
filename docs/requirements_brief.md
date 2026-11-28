# Requirements Brief: Early Warning for Welfare Demand

**Project:** NZ Benefit Trends Analysis
**Prepared by:** Avinash M
**Date:** November 2026
**Status:** Portfolio project using public data. Not commissioned by MSD.

---

## 1. Background

The Ministry of Social Development (MSD) supports about 417,000 working-age people on main benefits (September 2026). Jobseeker Support is the largest and most volatile benefit. It rose sharply during COVID-19, fell in 2021–22, and has risen every year since, reaching about 220,600 people in September 2026, the highest level in the published series.

Demand for Jobseeker Support drives the need for case managers, service-centre capacity and employment programmes. Staffing and budgets take time to change, so knowing **where demand is heading a few quarters ahead** is more useful than knowing where it is today.

## 2. Business questions

| # | Question | Why it matters |
|---|---|---|
| Q1 | How have main benefit numbers changed since 2013, by benefit type? | Baseline picture of demand |
| Q2 | Which groups (age, gender, duration, Jobseeker subgroup) are driving the recent growth? | Targets employment and health support |
| Q3 | Is long-term benefit receipt (more than one year) growing faster than new receipt? | Long durations are costly and harder to reverse |
| Q4 | How many people are likely to be on Jobseeker Support over the next 4 quarters? | Capacity and budget planning |
| Q5 | Does the national unemployment rate give an **early warning** of Jobseeker demand, and by how many quarters? | Earlier, better-informed planning |

## 3. Intended users

- **Service delivery managers:** need the expected demand to plan staffing
- **Policy and insights analysts:** need the drivers of change by group
- **Senior leaders:** need a one-page view of the trend and outlook

## 4. Key measures (KPIs)

| KPI | Definition |
|---|---|
| Recipients | People receiving a main benefit at the end of the quarter |
| Year-on-year change | Recipients this quarter vs the same quarter last year (number and %) |
| Share of total | A group's recipients as a % of all main benefit recipients |
| Long-term share | % of recipients continuously on a benefit for more than one year |
| Health condition share | % of Jobseeker recipients in the Health Condition or Disability subgroup |
| Forecast error | Mean absolute percentage error (MAPE) of the forecast on held-out quarters, compared with a naive "same as last year" baseline |

## 5. Scope

**In scope**
- National working-age main benefits, quarterly
- Benefit type: September 2013 to September 2026 (earlier quarters are MSD estimates and are shown only for context)
- Recipient characteristics: age group, gender, continuous duration and Jobseeker subgroup, September 2016 to September 2026
- National unemployment rate (Stats NZ Household Labour Force Survey) as the early-warning signal

**Out of scope**
- Regional analysis (possible next phase)
- Ethnicity: MSD changed its method to "total response" in December 2021, so earlier and later figures are not comparable
- Individual-level data or any personal information
- Benefit payment amounts and cost forecasts

## 6. Data sources

| Source | Content | Notes |
|---|---|---|
| MSD Benefit Fact Sheets, national level data tables (September 2016, 2021 and 2026 releases) | Quarterly recipients by benefit type and characteristic | Public, released quarterly. Small counts are randomly rounded by MSD for confidentiality |
| Stats NZ Household Labour Force Survey | Quarterly unemployment rate | Public. Seasonally adjusted series used |

## 7. Deliverables

1. Clean, documented datasets (Python)
2. SQL Server database (star schema) and analysis queries
3. Four-quarter Jobseeker Support forecast, tested against a naive baseline
4. Early-warning analysis: unemployment rate vs Jobseeker Support
5. Power BI report: Overview, Who is driving the change, Outlook
6. One-page findings and recommendations for a non-technical reader

## 8. Assumptions and limitations

- Counts are point-in-time (end of quarter), not flows over the quarter.
- Benefit numbers are seasonal (for example, students moving onto hardship assistance in December), so year-on-year comparisons are used rather than quarter-on-quarter.
- COVID-19 (2020–21) is an unusual shock. Forecasts are tested with and without it.
- Policy changes (such as eligibility rules) can shift numbers without any change in need. They are noted where known.
- This is an independent analysis of public data and does not represent MSD's views.
