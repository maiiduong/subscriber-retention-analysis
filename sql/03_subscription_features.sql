-- 03_subscription_features.sql
-- Each subscriber's plan and payment history as of the snapshot date.
-- Only transactions dated before the snapshot are used (see 02_cohort.sql).

CREATE OR REPLACE TABLE subscription_features AS
WITH p AS (
    SELECT * FROM pipeline_params
),
history AS (
    SELECT t.*
    FROM stg_transactions AS t
    JOIN cohort AS c
        ON c.msno = t.msno
    CROSS JOIN p
    WHERE c.has_history
      AND t.transaction_date < p.snapshot_date
),
latest_payment AS (
    -- The plan the subscriber was on going into the snapshot
    SELECT *
    FROM history
    WHERE is_cancel = 0
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY msno
        ORDER BY transaction_date DESC, expire_date DESC
    ) = 1
),
totals AS (
    SELECT
        h.msno,
        COUNT(*) FILTER (WHERE h.is_cancel = 0)           AS n_payments,
        COUNT(*) FILTER (WHERE h.is_cancel = 1)           AS n_cancels,
        SUM(h.amount_paid) FILTER (WHERE h.is_cancel = 0) AS lifetime_paid,
        MIN(h.transaction_date)                           AS first_transaction_date,
        -- 1 if they cancelled after paying for the current plan, before the snapshot
        MAX(CASE WHEN h.is_cancel = 1
                  AND h.transaction_date >= lp.transaction_date
                 THEN 1 ELSE 0 END)                       AS cancelled_current_plan
    FROM history AS h
    JOIN latest_payment AS lp
        ON lp.msno = h.msno
    GROUP BY h.msno
)
SELECT
    lp.msno,
    lp.plan_days,
    lp.list_price,
    lp.amount_paid,
    lp.auto_renew,
    lp.payment_method_id,
    (lp.amount_paid < lp.list_price)::INTEGER                 AS discounted,
    (lp.amount_paid = 0)::INTEGER                             AS free_period,
    -- Price per 30 days, so plans of different lengths compare
    ROUND(lp.amount_paid * 30.0 / NULLIF(lp.plan_days, 0), 2) AS monthly_value,
    t.n_payments,
    t.n_cancels,
    t.lifetime_paid,
    t.first_transaction_date,
    t.cancelled_current_plan
FROM latest_payment AS lp
JOIN totals AS t
    ON t.msno = lp.msno;
