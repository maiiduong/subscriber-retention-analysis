-- 04_engagement_features.sql
-- Listening behavior in each subscriber's engagement window: the window_days
-- days before their plan expires (cohort.window_start to window_end).
-- Days with no log row count as inactive days.

CREATE OR REPLACE TABLE engagement_features AS
WITH w AS (
    SELECT msno, window_start, window_end, window_days, ref_expire_date
    FROM cohort
    WHERE in_analysis
),
daily AS (
    SELECT
        w.msno,
        l.log_date,
        l.plays,
        l.num_25,
        l.num_985 + l.num_100                               AS full_plays,
        l.num_unq,
        l.listen_secs,
        l.log_date >= w.window_start + (w.window_days // 2) AS in_second_half
    FROM w
    JOIN stg_user_logs AS l
        ON l.msno = w.msno
       AND l.log_date BETWEEN w.window_start AND w.window_end
)
SELECT
    w.msno,
    COUNT(d.log_date)                           AS active_days,
    COUNT(d.log_date) / w.window_days           AS active_day_share,
    COALESCE(SUM(d.listen_secs), 0) / 3600.0    AS listen_hours,
    COALESCE(SUM(d.plays), 0)                   AS plays,
    SUM(d.full_plays) / NULLIF(SUM(d.plays), 0) AS completion_rate,
    SUM(d.num_25)     / NULLIF(SUM(d.plays), 0) AS skip_rate,
    SUM(d.num_unq)    / NULLIF(SUM(d.plays), 0) AS variety_rate,
    COALESCE(SUM(d.listen_secs) FILTER (WHERE NOT d.in_second_half), 0) / 3600.0
                                                AS hours_first_half,
    COALESCE(SUM(d.listen_secs) FILTER (WHERE d.in_second_half), 0) / 3600.0
                                                AS hours_second_half,
    -- NULL when the subscriber never listened in the window
    DATE_DIFF('day', MAX(d.log_date), w.ref_expire_date)
                                                AS days_since_last_listen
FROM w
LEFT JOIN daily AS d
    ON d.msno = w.msno
GROUP BY w.msno, w.window_days, w.ref_expire_date;
