/* =====================================================================================
   03_analysis_queries.sql
   Answers the business questions in docs/requirements_brief.md.

   Run each query on its own in SSMS: highlight it and press F5.
   Techniques used: CTEs, window functions (LAG, RANK, ROW_NUMBER, rolling AVG),
   gaps-and-islands, conditional aggregation and a Pearson correlation written in SQL.

   Note: benefit numbers are seasonal (December is always higher), so changes are
   compared with the same quarter one year earlier, never with the previous quarter.
   ===================================================================================== */

USE NZBenefitTrends;
GO

/* -------------------------------------------------------------------------------------
   Q1.1  Latest quarter snapshot: recipients by benefit type, share of total and
         change from the same quarter last year
   ------------------------------------------------------------------------------------- */
WITH latest AS (
    SELECT MAX(quarter_key) AS quarter_key FROM dbo.fact_benefit_recipients
),
now_and_last_year AS (
    SELECT b.benefit_type_name,
           b.sort_order,
           SUM(CASE WHEN f.quarter_key = l.quarter_key      THEN f.recipients END) AS recipients_now,
           SUM(CASE WHEN f.quarter_key = l.quarter_key - 10 THEN f.recipients END) AS recipients_last_year
    FROM dbo.fact_benefit_recipients AS f
    JOIN dbo.dim_benefit_type        AS b ON b.benefit_type_key = f.benefit_type_key
    CROSS JOIN latest AS l
    GROUP BY b.benefit_type_name, b.sort_order
)
SELECT benefit_type_name,
       recipients_now,
       CAST(100.0 * recipients_now / SUM(recipients_now) OVER () AS DECIMAL(10,1))          AS share_of_total_pct,
       recipients_now - recipients_last_year                                  AS change_from_last_year,
       CAST(100.0 * (recipients_now - recipients_last_year) / recipients_last_year AS DECIMAL(10,1)) AS change_pct
FROM now_and_last_year
ORDER BY sort_order;
GO


/* -------------------------------------------------------------------------------------
   Q1.2  Long-run trend: September quarter each year since the Welfare Reform, with
         year-on-year change for every benefit type
   ------------------------------------------------------------------------------------- */
WITH september AS (
    SELECT q.calendar_year,
           b.benefit_type_name,
           b.sort_order,
           f.recipients
    FROM dbo.fact_benefit_recipients AS f
    JOIN dbo.dim_quarter             AS q ON q.quarter_key      = f.quarter_key
    JOIN dbo.dim_benefit_type        AS b ON b.benefit_type_key = f.benefit_type_key
    WHERE q.quarter_of_year = 3
      AND q.is_estimate = 0
)
SELECT calendar_year,
       benefit_type_name,
       recipients,
       recipients - LAG(recipients) OVER (PARTITION BY benefit_type_name ORDER BY calendar_year) AS yoy_change,
       CAST(100.0 * (recipients - LAG(recipients) OVER (PARTITION BY benefit_type_name ORDER BY calendar_year))
             / LAG(recipients) OVER (PARTITION BY benefit_type_name ORDER BY calendar_year) AS DECIMAL(10,1))   AS yoy_change_pct
FROM september
ORDER BY sort_order, calendar_year;
GO


/* -------------------------------------------------------------------------------------
   Q1.3  The five highest Jobseeker Support quarters on record (since September 2013)
   ------------------------------------------------------------------------------------- */
WITH ranked AS (
    SELECT q.quarter_label,
           q.period,
           f.recipients,
           RANK() OVER (ORDER BY f.recipients DESC) AS rank_highest
    FROM dbo.fact_benefit_recipients AS f
    JOIN dbo.dim_quarter             AS q ON q.quarter_key      = f.quarter_key
    JOIN dbo.dim_benefit_type        AS b ON b.benefit_type_key = f.benefit_type_key
    WHERE b.benefit_type_name = 'Jobseeker Support'
      AND q.is_estimate = 0
)
SELECT rank_highest, quarter_label, period, recipients
FROM ranked
WHERE rank_highest <= 5
ORDER BY rank_highest;
GO


/* -------------------------------------------------------------------------------------
   Q1.4  Average recipients per NZ government fiscal year (July to June),
         complete fiscal years only
   ------------------------------------------------------------------------------------- */
WITH fiscal AS (
    SELECT q.fiscal_year,
           b.benefit_type_name,
           b.sort_order,
           AVG(CAST(f.recipients AS DECIMAL(12,2))) AS avg_recipients,
           COUNT(*)                                 AS quarters_in_year
    FROM dbo.fact_benefit_recipients AS f
    JOIN dbo.dim_quarter             AS q ON q.quarter_key      = f.quarter_key
    JOIN dbo.dim_benefit_type        AS b ON b.benefit_type_key = f.benefit_type_key
    WHERE q.is_estimate = 0
    GROUP BY q.fiscal_year, b.benefit_type_name, b.sort_order
)
SELECT fiscal_year,
       benefit_type_name,
       CAST(avg_recipients AS DECIMAL(12,0)) AS avg_recipients
FROM fiscal
WHERE quarters_in_year = 4
ORDER BY sort_order, fiscal_year;
GO


/* -------------------------------------------------------------------------------------
   Q1.5  Before, during and after COVID-19: average quarterly Jobseeker Support
         and all main benefits
   ------------------------------------------------------------------------------------- */
WITH quarterly AS (
    SELECT q.quarter_key,
           q.period,
           SUM(f.recipients)                                                    AS all_main_benefits,
           SUM(CASE WHEN b.benefit_type_name = 'Jobseeker Support' THEN f.recipients END) AS jobseeker
    FROM dbo.fact_benefit_recipients AS f
    JOIN dbo.dim_quarter             AS q ON q.quarter_key      = f.quarter_key
    JOIN dbo.dim_benefit_type        AS b ON b.benefit_type_key = f.benefit_type_key
    WHERE q.is_estimate = 0
    GROUP BY q.quarter_key, q.period
)
SELECT period,
       MIN(quarter_key)                                  AS first_quarter,
       MAX(quarter_key)                                  AS last_quarter,
       COUNT(*)                                          AS quarters,
       CAST(AVG(CAST(jobseeker AS DECIMAL(12,2))) AS DECIMAL(12,0))          AS avg_jobseeker,
       CAST(AVG(CAST(all_main_benefits AS DECIMAL(12,2))) AS DECIMAL(12,0))  AS avg_all_main_benefits,
       CAST(100.0 * SUM(jobseeker) / SUM(all_main_benefits) AS DECIMAL(10,1)) AS jobseeker_share_pct
FROM quarterly
GROUP BY period
ORDER BY MIN(quarter_key);
GO


/* -------------------------------------------------------------------------------------
   Q2.1  Who is driving the growth? Change in Jobseeker Support by age group over the
         last three years, and each group's share of the total change
   ------------------------------------------------------------------------------------- */
WITH latest AS (
    SELECT MAX(quarter_key) AS quarter_key FROM dbo.fact_recipient_group
),
by_age AS (
    SELECT g.category    AS age_group,
           g.sort_order,
           SUM(CASE WHEN f.quarter_key = l.quarter_key      THEN f.recipients END) AS recipients_now,
           SUM(CASE WHEN f.quarter_key = l.quarter_key - 30 THEN f.recipients END) AS recipients_3y_ago
    FROM dbo.fact_recipient_group AS f
    JOIN dbo.dim_recipient_group  AS g ON g.group_key = f.group_key
    CROSS JOIN latest AS l
    WHERE g.benefit_scope  = 'Jobseeker Support'
      AND g.characteristic = 'Age group'
    GROUP BY g.category, g.sort_order
)
SELECT age_group,
       recipients_3y_ago,
       recipients_now,
       recipients_now - recipients_3y_ago                                              AS change,
       CAST(100.0 * (recipients_now - recipients_3y_ago) / recipients_3y_ago AS DECIMAL(10,1))      AS change_pct,
       CAST(100.0 * (recipients_now - recipients_3y_ago)
             / SUM(recipients_now - recipients_3y_ago) OVER () AS DECIMAL(10,1))                    AS share_of_total_change_pct
FROM by_age
ORDER BY sort_order;
GO


/* -------------------------------------------------------------------------------------
   Q2.2  Work Ready vs Health Condition or Disability: share of Jobseeker Support,
         September each year
   ------------------------------------------------------------------------------------- */
SELECT q.calendar_year,
       SUM(CASE WHEN g.category LIKE '%Work Ready'       THEN f.recipients END) AS work_ready,
       SUM(CASE WHEN g.category LIKE '%Health Condition%' THEN f.recipients END) AS health_condition,
       CAST(100.0 * SUM(CASE WHEN g.category LIKE '%Health Condition%' THEN f.recipients END)
             / SUM(f.recipients) AS DECIMAL(10,1))                                              AS health_condition_share_pct
FROM dbo.fact_recipient_group AS f
JOIN dbo.dim_recipient_group  AS g ON g.group_key   = f.group_key
JOIN dbo.dim_quarter          AS q ON q.quarter_key = f.quarter_key
WHERE g.benefit_scope  = 'Jobseeker Support'
  AND g.characteristic = 'Benefit subgroup'
  AND q.quarter_of_year = 3
GROUP BY q.calendar_year
ORDER BY q.calendar_year;
GO


/* -------------------------------------------------------------------------------------
   Q2.3  Gender mix of all main benefits: latest quarter compared with five years earlier
   ------------------------------------------------------------------------------------- */
WITH latest AS (
    SELECT MAX(quarter_key) AS quarter_key FROM dbo.fact_recipient_group
),
by_gender AS (
    SELECT g.category AS gender,
           g.sort_order,
           SUM(CASE WHEN f.quarter_key = l.quarter_key      THEN f.recipients END) AS recipients_now,
           SUM(CASE WHEN f.quarter_key = l.quarter_key - 50 THEN f.recipients END) AS recipients_5y_ago
    FROM dbo.fact_recipient_group AS f
    JOIN dbo.dim_recipient_group  AS g ON g.group_key = f.group_key
    CROSS JOIN latest AS l
    WHERE g.benefit_scope  = 'Main benefits'
      AND g.characteristic = 'Gender'
    GROUP BY g.category, g.sort_order
)
SELECT gender,
       recipients_5y_ago,
       recipients_now,
       CAST(100.0 * recipients_5y_ago / SUM(recipients_5y_ago) OVER () AS DECIMAL(10,1)) AS share_5y_ago_pct,
       CAST(100.0 * recipients_now    / SUM(recipients_now)    OVER () AS DECIMAL(10,1)) AS share_now_pct
FROM by_gender
ORDER BY sort_order;
GO


/* -------------------------------------------------------------------------------------
   Q3.1  Long-term receipt: share of main benefit recipients continuously on a benefit
         for more than one year, with change from the same quarter last year
   ------------------------------------------------------------------------------------- */
WITH duration AS (
    SELECT q.quarter_key,
           q.quarter_label,
           SUM(CASE WHEN g.category = 'More than one year' THEN f.recipients END) AS long_term,
           SUM(f.recipients)                                                     AS total
    FROM dbo.fact_recipient_group AS f
    JOIN dbo.dim_recipient_group  AS g ON g.group_key   = f.group_key
    JOIN dbo.dim_quarter          AS q ON q.quarter_key = f.quarter_key
    WHERE g.benefit_scope  = 'Main benefits'
      AND g.characteristic = 'Continuous duration'
    GROUP BY q.quarter_key, q.quarter_label
),
shares AS (
    SELECT quarter_key,
           quarter_label,
           long_term,
           total,
           100.0 * long_term / total AS long_term_share_pct
    FROM duration
)
SELECT quarter_label,
       long_term,
       total,
       CAST(long_term_share_pct AS DECIMAL(10,1))                                                     AS long_term_share_pct,
       CAST(long_term_share_pct - LAG(long_term_share_pct, 4) OVER (ORDER BY quarter_key) AS DECIMAL(10,1)) AS change_pp_vs_last_year
FROM shares
ORDER BY quarter_key;
GO


/* -------------------------------------------------------------------------------------
   Q4.1  Jobseeker Support with a rolling four-quarter average (smooths the seasonal
         December rise) and year-on-year growth
   ------------------------------------------------------------------------------------- */
SELECT q.quarter_label,
       f.recipients,
       CAST(AVG(CAST(f.recipients AS DECIMAL(12,2)))
             OVER (ORDER BY q.quarter_key ROWS BETWEEN 3 PRECEDING AND CURRENT ROW) AS DECIMAL(12,0)) AS rolling_4q_avg,
       CAST(100.0 * (f.recipients - LAG(f.recipients, 4) OVER (ORDER BY q.quarter_key))
             / LAG(f.recipients, 4) OVER (ORDER BY q.quarter_key) AS DECIMAL(10,1))                 AS yoy_growth_pct
FROM dbo.fact_benefit_recipients AS f
JOIN dbo.dim_quarter             AS q ON q.quarter_key      = f.quarter_key
JOIN dbo.dim_benefit_type        AS b ON b.benefit_type_key = f.benefit_type_key
WHERE b.benefit_type_name = 'Jobseeker Support'
  AND q.is_estimate = 0
ORDER BY q.quarter_key;
GO


/* -------------------------------------------------------------------------------------
   Q4.2  Gaps and islands: runs of consecutive quarters in which Jobseeker Support was
         higher than a year earlier. The last row shows the current run.
   ------------------------------------------------------------------------------------- */
WITH yoy AS (
    SELECT q.quarter_key,
           q.quarter_label,
           ROW_NUMBER() OVER (ORDER BY q.quarter_key) AS rn,
           CASE WHEN f.recipients > LAG(f.recipients, 4) OVER (ORDER BY q.quarter_key)
                THEN 1 ELSE 0 END                     AS is_growing,
           LAG(f.recipients, 4) OVER (ORDER BY q.quarter_key) AS recipients_last_year
    FROM dbo.fact_benefit_recipients AS f
    JOIN dbo.dim_quarter             AS q ON q.quarter_key      = f.quarter_key
    JOIN dbo.dim_benefit_type        AS b ON b.benefit_type_key = f.benefit_type_key
    WHERE b.benefit_type_name = 'Jobseeker Support'
      AND q.is_estimate = 0
),
islands AS (
    SELECT quarter_key,
           -- consecutive growing quarters share the same (rn - running count) value
           rn - ROW_NUMBER() OVER (ORDER BY quarter_key) AS island_id
    FROM yoy
    WHERE is_growing = 1
      AND recipients_last_year IS NOT NULL
)
SELECT fq.quarter_label                  AS run_starts,
       lq.quarter_label                  AS run_ends,
       runs.consecutive_quarters_of_growth
FROM (
    SELECT MIN(quarter_key) AS first_key,
           MAX(quarter_key) AS last_key,
           COUNT(*)         AS consecutive_quarters_of_growth
    FROM islands
    GROUP BY island_id
) AS runs
JOIN dbo.dim_quarter AS fq ON fq.quarter_key = runs.first_key
JOIN dbo.dim_quarter AS lq ON lq.quarter_key = runs.last_key
ORDER BY runs.first_key;
GO


/* -------------------------------------------------------------------------------------
   Q5.1  Early warning test: does a rise in unemployment come BEFORE a rise in
         Jobseeker Support? Pearson correlation between year-on-year change in the
         unemployment rate and year-on-year growth in Jobseeker Support, with
         unemployment shifted 0 to 4 quarters earlier.
         A true early warning would show the strongest correlation at lag 1 or more.
   ------------------------------------------------------------------------------------- */
WITH base AS (
    SELECT q.quarter_key,
           ROW_NUMBER() OVER (ORDER BY q.quarter_key)          AS rn,
           CAST(f.recipients AS FLOAT)                         AS jobseeker,
           CAST(lm.unemployment_rate_pct AS FLOAT)             AS unemployment_rate
    FROM dbo.fact_benefit_recipients AS f
    JOIN dbo.dim_quarter             AS q  ON q.quarter_key      = f.quarter_key
    JOIN dbo.dim_benefit_type        AS b  ON b.benefit_type_key = f.benefit_type_key
    JOIN dbo.fact_labour_market      AS lm ON lm.quarter_key     = f.quarter_key
    WHERE b.benefit_type_name = 'Jobseeker Support'
      AND q.is_estimate = 0
),
yoy AS (
    SELECT rn,
           jobseeker / LAG(jobseeker, 4) OVER (ORDER BY rn) - 1                AS js_growth,
           unemployment_rate - LAG(unemployment_rate, 4) OVER (ORDER BY rn)    AS ue_change
    FROM base
),
lags AS (
    SELECT 0 AS lag_quarters UNION ALL SELECT 1 UNION ALL SELECT 2
    UNION ALL SELECT 3 UNION ALL SELECT 4
),
pairs AS (
    SELECT l.lag_quarters,
           u.ue_change AS x,      -- unemployment change, lag_quarters earlier
           j.js_growth AS y       -- Jobseeker growth, this quarter
    FROM lags AS l
    CROSS JOIN yoy AS j
    JOIN yoy AS u ON u.rn = j.rn - l.lag_quarters
    WHERE j.js_growth IS NOT NULL
      AND u.ue_change IS NOT NULL
),
sums AS (
    SELECT lag_quarters,
           COUNT(*)   AS n,
           SUM(x)     AS sx,
           SUM(y)     AS sy,
           SUM(x * y) AS sxy,
           SUM(x * x) AS sxx,
           SUM(y * y) AS syy
    FROM pairs
    GROUP BY lag_quarters
)
SELECT lag_quarters,
       n AS quarters_compared,
       ROUND((n * sxy - sx * sy)
             / SQRT((n * sxx - sx * sx) * (n * syy - sy * sy)), 3) AS correlation
FROM sums
ORDER BY lag_quarters;
GO


/* -------------------------------------------------------------------------------------
   View for Power BI: one row per quarter and benefit type, with year-on-year change
   ------------------------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.vw_benefit_quarter AS
SELECT q.quarter_key,
       q.quarter_end,
       q.quarter_label,
       q.calendar_year,
       q.fiscal_year,
       q.period,
       b.benefit_type_name,
       b.sort_order,
       f.recipients,
       f.recipients - LAG(f.recipients, 4) OVER (PARTITION BY b.benefit_type_name
                                                 ORDER BY q.quarter_key) AS yoy_change,
       lm.unemployment_rate_pct
FROM dbo.fact_benefit_recipients AS f
JOIN dbo.dim_quarter             AS q  ON q.quarter_key      = f.quarter_key
JOIN dbo.dim_benefit_type        AS b  ON b.benefit_type_key = f.benefit_type_key
LEFT JOIN dbo.fact_labour_market AS lm ON lm.quarter_key     = f.quarter_key
WHERE q.is_estimate = 0;
GO

SELECT TOP (8) * FROM dbo.vw_benefit_quarter ORDER BY quarter_key DESC, sort_order;
GO
