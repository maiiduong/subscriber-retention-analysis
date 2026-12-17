-- 05_subscriber_table.sql
-- One row per subscriber in the analysis: outcome, plan, engagement and the
-- segment labels used for KPIs. This is the table the notebook reads.

CREATE OR REPLACE TABLE subscribers AS
WITH p AS (
    SELECT * FROM pipeline_params
),
joined AS (
    SELECT
        c.msno,
        c.is_churn,
        c.ref_expire_date,
        c.window_days,
        -- Profile (NULL when the subscriber has no row in members_v3)
        m.city,
        m.registered_via,
        m.age,
        m.gender,
        DATE_DIFF('day', m.registration_date, p.snapshot_date) AS tenure_days,
        -- Plan as of the snapshot
        s.plan_days,
        s.list_price,
        s.amount_paid,
        s.monthly_value,
        s.auto_renew,
        s.payment_method_id,
        s.discounted,
        s.free_period,
        s.cancelled_current_plan,
        s.n_payments,
        s.n_cancels,
        -- Engagement in the window before expiry
        e.active_days,
        e.active_day_share,
        e.listen_hours,
        e.listen_hours * 7.0 / c.window_days AS weekly_listen_hours,
        e.plays,
        e.completion_rate,
        e.skip_rate,
        e.variety_rate,
        CASE WHEN e.listen_hours > 0
             THEN (e.hours_second_half - e.hours_first_half)
                  / (e.hours_second_half + e.hours_first_half)
             ELSE 0 END                                        AS listening_trend,
        COALESCE(e.days_since_last_listen, c.window_days + 1)  AS days_since_last_listen,
        (e.active_days = 0)::INTEGER                           AS no_listening
    FROM cohort AS c
    CROSS JOIN p
    JOIN subscription_features AS s
        ON s.msno = c.msno
    JOIN engagement_features AS e
        ON e.msno = c.msno
    LEFT JOIN stg_members AS m
        ON m.msno = c.msno
    WHERE c.in_analysis
),
labeled AS (
    SELECT
        *,
        CASE WHEN auto_renew = 1 THEN 'Auto-renew' ELSE 'Manual renewal' END AS renewal_type,
        CASE WHEN plan_days < 30  THEN 'Under 30 days'
             WHEN plan_days <= 31 THEN '30-day'
             ELSE 'Over 31 days' END                                     AS plan_type,
        COALESCE('City ' || CAST(city AS VARCHAR), 'No profile')        AS city_label,
        COALESCE('Channel ' || CAST(registered_via AS VARCHAR), 'No profile')
                                                                         AS channel_label,
        CASE WHEN tenure_days IS NULL    THEN 'Unknown'
             WHEN tenure_days < 365      THEN 'Under 1 year'
             WHEN tenure_days < 3 * 365  THEN '1-3 years'
             WHEN tenure_days < 6 * 365  THEN '3-6 years'
             ELSE '6+ years' END                                         AS tenure_band,
        CASE WHEN age IS NULL THEN 'Unknown'
             WHEN age < 25    THEN 'Under 25'
             WHEN age < 35    THEN '25-34'
             WHEN age < 45    THEN '35-44'
             ELSE '45+' END                                              AS age_band,
        CASE WHEN weekly_listen_hours = 0  THEN 1
             WHEN weekly_listen_hours < 1  THEN 2
             WHEN weekly_listen_hours < 3  THEN 3
             WHEN weekly_listen_hours < 7  THEN 4
             WHEN weekly_listen_hours < 14 THEN 5
             ELSE 6 END                                                  AS hours_band_order,
        -- 1 = least engaged quarter of subscribers, 4 = most engaged
        NTILE(4) OVER (ORDER BY weekly_listen_hours, active_day_share, msno)
                                                                         AS engagement_quartile
    FROM joined
)
SELECT
    *,
    CASE hours_band_order
        WHEN 1 THEN '0 hours'
        WHEN 2 THEN 'Under 1 hour'
        WHEN 3 THEN '1-3 hours'
        WHEN 4 THEN '3-7 hours'
        WHEN 5 THEN '7-14 hours'
        ELSE '14+ hours' END                  AS hours_band,
    CASE engagement_quartile
        WHEN 1 THEN 'Q1 (least engaged)'
        WHEN 2 THEN 'Q2'
        WHEN 3 THEN 'Q3'
        ELSE 'Q4 (most engaged)' END          AS engagement_label
FROM labeled;
