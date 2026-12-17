-- 07_kpis.sql
-- KPI tables for the notebook and the Tableau dashboard.
-- Monetary values are NT$ (New Taiwan dollars) per 30 days.

-- Headline numbers
CREATE OR REPLACE TABLE kpi_summary AS
SELECT
    COUNT(*)                                                  AS subscribers,
    SUM(is_churn)                                             AS churners,
    ROUND(AVG(is_churn), 4)                                   AS churn_rate,
    ROUND(AVG(auto_renew), 4)                                 AS auto_renew_share,
    ROUND(AVG(weekly_listen_hours), 2)                        AS avg_weekly_listen_hours,
    ROUND(AVG(active_day_share), 4)                           AS avg_active_day_share,
    ROUND(AVG(monthly_value), 2)                              AS avg_monthly_value_ntd,
    ROUND(SUM(monthly_value) FILTER (WHERE is_churn = 1), 0)  AS monthly_revenue_at_risk_ntd
FROM subscribers;

-- Churn by segment. GROUPING SETS gives one block of rows per dimension;
-- window functions add each segment's share and rank within its dimension.
CREATE OR REPLACE TABLE segment_kpis AS
WITH grouped AS (
    SELECT
        CASE
            WHEN GROUPING(renewal_type) = 0     THEN 'Renewal type'
            WHEN GROUPING(plan_type) = 0        THEN 'Plan length'
            WHEN GROUPING(channel_label) = 0    THEN 'Registration channel'
            WHEN GROUPING(city_label) = 0       THEN 'City'
            WHEN GROUPING(tenure_band) = 0      THEN 'Tenure'
            WHEN GROUPING(age_band) = 0         THEN 'Age'
            WHEN GROUPING(engagement_label) = 0 THEN 'Engagement quartile'
        END                                                     AS dimension,
        COALESCE(renewal_type, plan_type, channel_label, city_label,
                 tenure_band, age_band, engagement_label)       AS segment,
        COUNT(*)                                                AS subscribers,
        SUM(is_churn)                                           AS churners,
        AVG(is_churn)                                           AS churn_rate,
        AVG(weekly_listen_hours)                                AS avg_weekly_listen_hours,
        SUM(monthly_value) FILTER (WHERE is_churn = 1)          AS revenue_at_risk_ntd
    FROM subscribers
    GROUP BY GROUPING SETS (
        (renewal_type), (plan_type), (channel_label), (city_label),
        (tenure_band), (age_band), (engagement_label)
    )
),
overall AS (
    SELECT AVG(is_churn) AS overall_churn_rate FROM subscribers
)
SELECT
    g.dimension,
    g.segment,
    g.subscribers,
    g.churners,
    ROUND(g.churn_rate, 4)                                               AS churn_rate,
    ROUND(100 * g.churn_rate / NULLIF(o.overall_churn_rate, 0))          AS churn_index,  -- 100 = average
    ROUND(g.subscribers / SUM(g.subscribers) OVER (PARTITION BY g.dimension), 4)
                                                                         AS share_of_subscribers,
    ROUND(g.churners / NULLIF(SUM(g.churners) OVER (PARTITION BY g.dimension), 0), 4)
                                                                         AS share_of_churners,
    ROUND(g.revenue_at_risk_ntd, 0)                                      AS revenue_at_risk_ntd,
    RANK() OVER (PARTITION BY g.dimension ORDER BY g.churn_rate DESC)    AS churn_rank,
    ROUND(g.avg_weekly_listen_hours, 2)                                  AS avg_weekly_listen_hours
FROM grouped AS g
CROSS JOIN overall AS o
ORDER BY g.dimension, g.churn_rate DESC;

-- Churn by weekly listening band
CREATE OR REPLACE TABLE engagement_bands AS
SELECT
    hours_band_order,
    hours_band,
    COUNT(*)                                    AS subscribers,
    SUM(is_churn)                               AS churners,
    ROUND(AVG(is_churn), 4)                     AS churn_rate,
    ROUND(COUNT(*) / SUM(COUNT(*)) OVER (), 4)  AS share_of_subscribers
FROM subscribers
GROUP BY hours_band_order, hours_band
ORDER BY hours_band_order;

-- Does engagement matter more for manual renewers? (hypothesis H4)
CREATE OR REPLACE TABLE churn_by_renewal_engagement AS
SELECT
    renewal_type,
    engagement_quartile,
    engagement_label,
    COUNT(*)                                                 AS subscribers,
    SUM(is_churn)                                            AS churners,
    ROUND(AVG(is_churn), 4)                                  AS churn_rate,
    ROUND(AVG(weekly_listen_hours), 2)                       AS avg_weekly_listen_hours,
    ROUND(SUM(monthly_value) FILTER (WHERE is_churn = 1), 0) AS revenue_at_risk_ntd
FROM subscribers
GROUP BY renewal_type, engagement_quartile, engagement_label
ORDER BY renewal_type, engagement_quartile;

-- Daily listening in the days before expiry, renewed vs churned (hypothesis H2).
-- Totals are kept so the notebook and Tableau can re-aggregate across renewal types.
CREATE OR REPLACE TABLE engagement_curve AS
WITH s AS (
    SELECT msno, is_churn, renewal_type, ref_expire_date, window_days
    FROM subscribers
),
group_sizes AS (
    SELECT is_churn, renewal_type, COUNT(*) AS group_subscribers
    FROM s
    GROUP BY is_churn, renewal_type
),
days AS (
    SELECT
        s.is_churn,
        s.renewal_type,
        DATE_DIFF('day', s.ref_expire_date, l.log_date) AS days_to_expiry,
        l.listen_secs
    FROM s
    JOIN stg_user_logs AS l
        ON l.msno = s.msno
       AND l.log_date >= s.ref_expire_date - s.window_days
       AND l.log_date <  s.ref_expire_date
)
SELECT
    CASE WHEN d.is_churn = 1 THEN 'Churned' ELSE 'Renewed' END AS outcome,
    d.renewal_type,
    d.days_to_expiry,
    g.group_subscribers,
    COUNT(*)                                       AS active_subscribers,
    ROUND(SUM(d.listen_secs) / 3600.0, 2)          AS total_listen_hours,
    ROUND(SUM(d.listen_secs) / 3600.0 / g.group_subscribers, 4)
                                                   AS listen_hours_per_subscriber
FROM days AS d
JOIN group_sizes AS g
    ON g.is_churn = d.is_churn
   AND g.renewal_type = d.renewal_type
GROUP BY d.is_churn, d.renewal_type, d.days_to_expiry, g.group_subscribers
ORDER BY outcome, d.renewal_type, d.days_to_expiry;

-- A small cube for Tableau: sum the counts, then divide, for any filter combination.
-- Churn rate = SUM(churners) / SUM(subscribers).
CREATE OR REPLACE TABLE tableau_cube AS
SELECT
    renewal_type,
    plan_type,
    channel_label,
    city_label,
    tenure_band,
    engagement_quartile,
    engagement_label,
    COUNT(*)                                        AS subscribers,
    SUM(is_churn)                                   AS churners,
    ROUND(SUM(weekly_listen_hours), 2)              AS sum_weekly_listen_hours,
    ROUND(SUM(active_day_share), 4)                 AS sum_active_day_share,
    ROUND(SUM(monthly_value), 2)                    AS sum_monthly_value_ntd,
    ROUND(COALESCE(SUM(monthly_value) FILTER (WHERE is_churn = 1), 0), 2)
                                                    AS revenue_at_risk_ntd
FROM subscribers
GROUP BY ALL;
