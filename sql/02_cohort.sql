-- 02_cohort.sql
-- Who is analyzed, and the date each subscriber's renewal falls due.
--
-- Leakage rule: the renewal date comes from the latest paid transaction dated
-- BEFORE the snapshot (pipeline_params.snapshot_date). Anything on or after the
-- snapshot, such as a March cancellation or renewal, could reveal the answer.
--
-- A subscriber is in the analysis when:
--   1. they paid for a plan before the snapshot,
--   2. that plan expires in the label month (the month train_v2 labels),
--   3. the user logs cover the whole engagement window before expiry, and
--   4. their label does not contradict the transaction records.
--
-- Rule 4 is a check on the label, NOT a feature. In the real data about a third
-- of subscribers labeled churned paid for a renewal on or after the snapshot and
-- never cancelled it, so by the transactions they renewed. Their label cannot be
-- trusted, so they are left out; 06_data_quality.sql reports how many.

CREATE OR REPLACE TABLE cohort AS
WITH p AS (
    SELECT * FROM pipeline_params
),
log_coverage AS (
    SELECT MIN(log_date) AS logs_start, MAX(log_date) AS logs_end
    FROM stg_user_logs
),
last_payment AS (
    SELECT
        t.msno,
        t.expire_date,
        ROW_NUMBER() OVER (
            PARTITION BY t.msno
            ORDER BY t.transaction_date DESC, t.expire_date DESC
        ) AS rn
    FROM stg_transactions AS t
    CROSS JOIN p
    WHERE t.transaction_date < p.snapshot_date
      AND t.is_cancel = 0
),
-- Latest paid renewal past the reference expiry, and latest cancellation, on or
-- after the snapshot. A cancellation dated on or after the renewal undoes it.
label_check AS (
    SELECT
        t.msno,
        MAX(t.transaction_date) FILTER (
            WHERE t.is_cancel = 0
              AND t.amount_paid > 0
              AND t.expire_date > lp.expire_date
        )                                                  AS last_paid_renewal,
        MAX(t.transaction_date) FILTER (WHERE t.is_cancel = 1) AS last_cancel
    FROM stg_transactions AS t
    JOIN last_payment AS lp
        ON lp.msno = t.msno
       AND lp.rn = 1
    CROSS JOIN p
    WHERE t.transaction_date >= p.snapshot_date
    GROUP BY t.msno
),
flags AS (
    SELECT
        l.msno,
        l.is_churn,
        lp.expire_date                 AS ref_expire_date,
        lp.expire_date - p.window_days AS window_start,
        lp.expire_date - 1             AS window_end,
        p.window_days,
        lp.msno IS NOT NULL            AS has_history,
        COALESCE(lp.expire_date BETWEEN p.snapshot_date AND p.label_month_end, FALSE)
                                       AS expires_in_label_month,
        COALESCE(lp.expire_date - p.window_days >= lc.logs_start
                 AND lp.expire_date - 1 <= lc.logs_end, FALSE)
                                       AS window_in_logs,
        COALESCE(l.is_churn = 1
                 AND chk.last_paid_renewal IS NOT NULL
                 AND (chk.last_cancel IS NULL OR chk.last_cancel < chk.last_paid_renewal), FALSE)
                                       AS label_conflict
    FROM stg_labels AS l
    CROSS JOIN p
    CROSS JOIN log_coverage AS lc
    LEFT JOIN last_payment AS lp
        ON lp.msno = l.msno
       AND lp.rn = 1
    LEFT JOIN label_check AS chk
        ON chk.msno = l.msno
)
SELECT
    *,
    has_history AND expires_in_label_month AND window_in_logs AND NOT label_conflict
        AS in_analysis
FROM flags;
