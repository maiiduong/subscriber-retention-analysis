-- 06_data_quality.sql
-- What was dropped or cleaned, and why. Read this before trusting any result.
-- pct is a share of the table named in the check (for the cohort steps, of all
-- labeled subscribers).

CREATE OR REPLACE TABLE data_quality AS
WITH p AS (
    SELECT * FROM pipeline_params
),
-- Left out for coverage reasons. Label conflicts are not counted here: they are
-- churners whose label is doubtful, and would inflate this group's churn rate.
excluded AS (
    SELECT c.is_churn
    FROM cohort AS c
    LEFT JOIN subscribers AS s
        ON s.msno = c.msno
    WHERE s.msno IS NULL
      AND NOT c.label_conflict
),
eligible AS (
    SELECT *
    FROM cohort
    WHERE has_history AND expires_in_label_month AND window_in_logs
),
label_dupes AS (
    SELECT msno, COUNT(DISTINCT is_churn) AS n_labels
    FROM raw_train
    GROUP BY msno
    HAVING COUNT(*) > 1
),
-- Sanity check on the labels, NOT a feature: renewed subscribers should mostly
-- have a paid transaction on or after the snapshot that extends their plan.
-- Needs transactions_v2.csv.
renewals AS (
    SELECT DISTINCT t.msno
    FROM stg_transactions AS t
    JOIN subscribers AS s
        ON s.msno = t.msno
    CROSS JOIN p
    WHERE t.transaction_date >= p.snapshot_date
      AND t.is_cancel = 0
      AND t.expire_date > s.ref_expire_date
),
renewal_check AS (
    SELECT
        s.is_churn,
        COUNT(*)                               AS n,
        AVG((r.msno IS NOT NULL)::INTEGER)     AS share_with_renewal
    FROM subscribers AS s
    LEFT JOIN renewals AS r
        ON r.msno = s.msno
    GROUP BY s.is_churn
)
SELECT * FROM (
    SELECT 1 AS step, 'Cohort' AS area, 'Labeled subscribers (train_v2)' AS check_name,
           COUNT(*)::BIGINT AS n, NULL::DOUBLE AS pct, 'Starting population' AS note
    FROM cohort
    UNION ALL
    SELECT 2, 'Cohort', 'Paid for a plan before the snapshot date',
           COUNT(*) FILTER (WHERE has_history), AVG(has_history::INTEGER),
           'Needs transactions.csv'
    FROM cohort
    UNION ALL
    SELECT 3, 'Cohort', '...and that plan expires in the label month',
           COUNT(*) FILTER (WHERE has_history AND expires_in_label_month),
           AVG((has_history AND expires_in_label_month)::INTEGER),
           'Expiry from the snapshot date to the end of that month'
    FROM cohort
    UNION ALL
    SELECT 4, 'Cohort', '...and the logs cover the whole engagement window',
           COUNT(*) FILTER (WHERE has_history AND expires_in_label_month AND window_in_logs),
           AVG((has_history AND expires_in_label_month AND window_in_logs)::INTEGER),
           'The window_days days before expiry must be inside the log dates'
    FROM cohort
    UNION ALL
    SELECT 5, 'Cohort', '...and the label agrees with the transactions',
           COUNT(*) FILTER (WHERE in_analysis), AVG(in_analysis::INTEGER),
           'Drops subscribers labeled churned who paid for a renewal on or after the snapshot and did not cancel it'
    FROM cohort
    UNION ALL
    SELECT 6, 'Cohort', 'Final analysis sample', COUNT(*), NULL,
           'One row per subscriber in the subscribers table'
    FROM subscribers
    UNION ALL
    SELECT 7, 'Bias check', 'Churn rate of subscribers analyzed', COUNT(*), AVG(is_churn),
           'Compare with the next row'
    FROM subscribers
    UNION ALL
    SELECT 8, 'Bias check', 'Churn rate of subscribers excluded', COUNT(*), AVG(is_churn),
           'Left out for coverage (label conflicts not counted); a large gap means the sample does not represent everyone labeled'
    FROM excluded
    UNION ALL
    SELECT 9, 'Labels', 'Subscribers with duplicate label rows', COUNT(*), NULL,
           'Kept once'
    FROM label_dupes
    UNION ALL
    SELECT 10, 'Labels', 'Subscribers with conflicting labels',
           COUNT(*) FILTER (WHERE n_labels > 1), NULL, 'Treated as churned'
    FROM label_dupes
    UNION ALL
    SELECT 11, 'Labels', 'Labeled churned, but a paid renewal is on file and not cancelled',
           COUNT(*) FILTER (WHERE label_conflict),
           COUNT(*) FILTER (WHERE label_conflict) / NULLIF(COUNT(*) FILTER (WHERE is_churn = 1), 0),
           'Share of labeled churners who otherwise qualify; left out because the label contradicts the transactions'
    FROM eligible
    UNION ALL
    SELECT 12, 'Labels', 'Renewed subscribers with a renewal on file', n, share_with_renewal,
           'Should be high; needs transactions_v2.csv'
    FROM renewal_check WHERE is_churn = 0
    UNION ALL
    SELECT 13, 'Labels', 'Churned subscribers with a renewal on file', n, share_with_renewal,
           'Should be low; only free renewals or ones cancelled later remain'
    FROM renewal_check WHERE is_churn = 1
    UNION ALL
    SELECT 14, 'Members', 'Duplicate member rows dropped',
           (SELECT COUNT(*) FROM raw_members) - (SELECT COUNT(*) FROM stg_members), NULL,
           'Kept the earliest registration'
    UNION ALL
    SELECT 15, 'Members', 'Analyzed subscribers with no member profile',
           COUNT(*) FILTER (WHERE city IS NULL), AVG((city IS NULL)::INTEGER),
           'Shown as "No profile" in segments'
    FROM subscribers
    UNION ALL
    SELECT 16, 'Members', 'Unusable age (bd outside 10-80)',
           COUNT(*) FILTER (WHERE city IS NOT NULL AND age IS NULL),
           AVG((city IS NOT NULL AND age IS NULL)::INTEGER),
           'Placeholders such as 0 or 1000+; shown as Unknown'
    FROM subscribers
    UNION ALL
    SELECT 17, 'Members', 'Gender missing',
           COUNT(*) FILTER (WHERE gender IS NULL), AVG((gender IS NULL)::INTEGER),
           'Gender is not used in the analysis'
    FROM subscribers
    UNION ALL
    SELECT 18, 'Transactions', 'Exact duplicate rows dropped',
           (SELECT COUNT(*) FROM raw_transactions) - (SELECT COUNT(*) FROM stg_transactions), NULL,
           'transactions.csv and transactions_v2.csv can overlap'
    UNION ALL
    SELECT 19, 'Transactions', 'Unreadable transaction or expiry date',
           COUNT(*) FILTER (WHERE transaction_date IS NULL OR expire_date IS NULL),
           AVG((transaction_date IS NULL OR expire_date IS NULL)::INTEGER),
           'Ignored wherever a date is needed'
    FROM stg_transactions
    UNION ALL
    SELECT 20, 'Transactions', 'Expiry date before transaction date',
           COUNT(*) FILTER (WHERE expire_date < transaction_date),
           AVG((expire_date < transaction_date)::INTEGER),
           'Kept; flagged for review'
    FROM stg_transactions
    UNION ALL
    SELECT 21, 'Transactions', 'Paid more than list price',
           COUNT(*) FILTER (WHERE amount_paid > list_price),
           AVG((amount_paid > list_price)::INTEGER),
           'Kept; flagged for review'
    FROM stg_transactions
    UNION ALL
    SELECT 22, 'Transactions', 'Transaction date range', COUNT(*), NULL,
           strftime(MIN(transaction_date), '%Y-%m-%d') || ' to '
           || strftime(MAX(transaction_date), '%Y-%m-%d')
    FROM stg_transactions
    UNION ALL
    SELECT 23, 'User logs', 'Log date range (subscriber-days)', COUNT(*), NULL,
           strftime(MIN(log_date), '%Y-%m-%d') || ' to ' || strftime(MAX(log_date), '%Y-%m-%d')
    FROM stg_user_logs
    UNION ALL
    SELECT 24, 'User logs', 'Raw rows with negative listening time',
           COUNT(*) FILTER (WHERE total_secs < 0), AVG((total_secs < 0)::INTEGER),
           'Clipped to 0'
    FROM raw_user_logs
    UNION ALL
    SELECT 25, 'User logs', 'Raw rows with more than 24 hours of listening',
           COUNT(*) FILTER (WHERE total_secs > 86400), AVG((total_secs > 86400)::INTEGER),
           'Clipped to 24 hours'
    FROM raw_user_logs
)
ORDER BY step;
