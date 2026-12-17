-- 01_staging.sql
-- Typed, de-duplicated copies of the raw KKBox tables.
-- Dates arrive as YYYYMMDD integers; ymd() turns them into DATEs (NULL if unreadable).

CREATE OR REPLACE MACRO ymd(x) AS TRY_STRPTIME(CAST(x AS VARCHAR), '%Y%m%d')::DATE;

-- One label per subscriber. 06_data_quality.sql counts duplicates and conflicts.
CREATE OR REPLACE TABLE stg_labels AS
SELECT
    msno,
    MAX(is_churn) AS is_churn
FROM raw_train
GROUP BY msno;

-- One profile per subscriber. bd (age) holds placeholders such as 0, negative
-- numbers and 1000+: keep ages 10 to 80 and treat the rest as unknown.
CREATE OR REPLACE TABLE stg_members AS
SELECT
    msno,
    city,
    CASE WHEN bd BETWEEN 10 AND 80 THEN bd END AS age,
    NULLIF(TRIM(gender), '')                   AS gender,
    registered_via,
    ymd(registration_init_time)                AS registration_date
FROM raw_members
QUALIFY ROW_NUMBER() OVER (PARTITION BY msno ORDER BY registration_init_time) = 1;

-- transactions.csv and transactions_v2.csv can overlap, so drop exact duplicates.
CREATE OR REPLACE TABLE stg_transactions AS
SELECT DISTINCT
    msno,
    payment_method_id,
    payment_plan_days           AS plan_days,
    plan_list_price             AS list_price,
    actual_amount_paid          AS amount_paid,
    is_auto_renew               AS auto_renew,
    ymd(transaction_date)       AS transaction_date,
    ymd(membership_expire_date) AS expire_date,
    is_cancel
FROM raw_transactions;

-- One row per subscriber per day. total_secs has impossible values (negative,
-- or more than a day), so listening time is clipped to 0 to 86,400 seconds.
CREATE OR REPLACE TABLE stg_user_logs AS
SELECT
    msno,
    ymd("date")                                       AS log_date,
    SUM(num_25)                                       AS num_25,
    SUM(num_50)                                       AS num_50,
    SUM(num_75)                                       AS num_75,
    SUM(num_985)                                      AS num_985,
    SUM(num_100)                                      AS num_100,
    SUM(num_unq)                                      AS num_unq,
    SUM(num_25 + num_50 + num_75 + num_985 + num_100) AS plays,
    LEAST(GREATEST(SUM(total_secs), 0), 86400)        AS listen_secs
FROM raw_user_logs
GROUP BY msno, ymd("date");
