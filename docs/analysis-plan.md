# Analysis plan: subscriber engagement and retention

## The question

A subscription business grows only if subscribers renew. This project asks the three questions a consumer analytics team asks about renewal:

1. **Who cancels?** Churn rate by renewal type, plan length, registration channel, city, tenure and age.
2. **What warns us first?** Which listening behaviors in the two weeks before renewal go with churn, and how strongly.
3. **What is it worth?** How much monthly revenue leaves with churners, and which segment is the best target for a retention test.

## Data

KKBox is a music streaming service in Taiwan. For the WSDM 2018 "KKBox's Churn Prediction Challenge" on Kaggle, it released anonymized data on close to a million subscribers, labeled by whether they renewed in March 2017.

| File | What it holds | Used for |
|---|---|---|
| `train_v2.csv` | `msno` (subscriber ID), `is_churn` | The outcome |
| `members_v3.csv` | `city`, `bd` (age), `gender`, `registered_via` (registration channel), `registration_init_time` | Segments and tenure |
| `transactions.csv` | Payment history before March 2017: plan length, list price, amount paid, auto-renew, cancellations, expiry date | Plan features as of March 1 |
| `transactions_v2.csv` | Payments in March 2017 | Only to sanity-check the labels |
| `user_logs_v2.csv` | Daily listening in March 2017: songs played by how much of each song was heard (`num_25` to `num_100`), distinct songs, total seconds | Engagement |

**Skip `user_logs.csv`.** It is the full listening history and runs to tens of GB unzipped. This project needs only `user_logs_v2.csv`.

**Churn** follows the competition's definition: no new valid subscription within 30 days after the current plan expires.

The data-quality table (`outputs/data_quality.csv`) prints the real date range of every file. Check it on day 1, before relying on any date in this plan.

## Definitions

| Term | Definition |
|---|---|
| Snapshot date | 2017-03-01. Plan features use only payments dated before it. |
| Renewal date | Expiry date of each subscriber's latest paid (non-cancel) transaction before the snapshot. |
| Engagement window | The 14 days before the renewal date. |
| Analysis sample | Labeled subscribers whose plan expires in March 2017, whose whole engagement window falls inside the March logs, and whose label agrees with the payment records. With a 14-day window, that means expiry dates from March 15. |
| Label conflict | Labeled churned, but paid for a renewal on or after the snapshot that extends the plan and was not cancelled. Left out of the analysis; counted in the data-quality table. |
| Churn rate | Churners ÷ subscribers. |
| Weekly listening hours | Listening seconds in the window ÷ 3,600 × 7 ÷ 14. |
| Share of days active | Days with any listening ÷ 14. |
| Completion rate | Songs played at least 75% of the way through (`num_985` + `num_100`) ÷ all songs played. |
| Skip rate | Songs stopped before 25% (`num_25`) ÷ all songs played. |
| Variety | Daily distinct songs ÷ songs played. |
| Listening trend | (Hours in week 2 − hours in week 1) ÷ total hours. −1 means all listening happened in the first week, so it faded; +1 means it all happened in the second. |
| Days since last listen | Days from the last listening day to the renewal date (15 if none). |
| Monthly value | Amount paid × 30 ÷ plan days, in NT$ (New Taiwan dollars). |
| Revenue at risk | Monthly value summed over churners. |

Both the window length and the snapshot date are settings at the top of `src/run_pipeline.py`.

## Leakage rules

A result is only useful if it uses information the business would have **before** the renewal decision.

1. Plan features use only transactions dated before March 1. A March cancellation is part of the answer, not a predictor.
2. Engagement uses only days before each subscriber's renewal date. Churned subscribers lose access at expiry, so any log after that date gives the answer away.
3. March transactions (`transactions_v2.csv`) only check the labels and are never used as features. They also flag label conflicts: subscribers labeled churned who paid for a renewal and never cancelled it are left out. This rule removes rows; it does not change anyone's label.

## Hypotheses

Write down whether each one held, with the number. A rejected hypothesis is a finding too.

| # | Hypothesis | Test |
|---|---|---|
| H1 | Manual renewers churn far more than auto-renew subscribers. | Churn by renewal type with 95% Wilson intervals |
| H2 | Churners' listening fades in the two weeks before renewal. | Daily listening curve; listening trend |
| H3 | Engagement predicts churn beyond plan and profile data. | Holdout AUC with and without engagement |
| H4 | Engagement matters more for manual renewers. | Churn by engagement quartile × renewal type; interaction term |
| H5 | Channel and city differ in churn, but less than renewal type does. | Cramér's V for each segment |

## Methods

- **SQL (DuckDB):** staging and cleaning, CTEs, window functions (`ROW_NUMBER`, `NTILE`, `RANK`, `SUM() OVER`), `GROUPING SETS`.
- **Python:** pandas; point-biserial and Spearman correlation; chi-square with Cramér's V; logistic regression (statsmodels) with odds ratios per standard deviation; holdout AUC (scikit-learn); variance inflation factors; power analysis for a retention A/B test.
- **Tableau:** a KPI dashboard (see `tableau-dashboard.md`).

## Day-by-day plan

**Optional, 2 minutes: test the code first.** `make_fake_sample.py` writes a small made-up dataset in the same format. Run the pipeline and notebook on it to see every output before the real download finishes. Never report numbers from it.

**Day 1: get the data and run the pipeline**
- Create a free Kaggle account, open the competition's Data tab and accept its rules.
- Download the five files in the Data table above into the folder that holds the project folder.
- They come as `.7z` archives. Extract each one in place: right-click and choose Extract All, or run `tar -xf <file>.7z`. The pipeline also finds CSVs inside subfolders.
- Run `python src/run_pipeline.py` (a few minutes).
- Read `outputs/data_quality.csv`. Write down the cohort funnel, the bias check and the main data issues.

**Day 2: read the SQL and check the KPIs**
- Read each file in `sql/` until you can explain every step out loud.
- Open `outputs/tableau/segment_kpis.csv`. Recompute two of its numbers with your own query to confirm them.

**Day 3: statistics**
- Run `notebooks/analysis.ipynb`. Mark each hypothesis as held or not held.
- Copy the key numbers from section 7 of the notebook.

**Day 4: dashboard**
- Build the Tableau dashboard from `tableau-dashboard.md` and publish it to Tableau Public.

**Day 5: memo, README and GitHub**
- Write the one-page memo (`memo-template.md`).
- Fill in the README results with real numbers and push the project to GitHub.

## Done checklist

- [ ] Data-quality table reviewed, and any gap in the bias check explained
- [ ] Each hypothesis marked held or not held, with its number
- [ ] Dashboard published, link in the README
- [ ] Memo: three findings and three recommendations, each with a KPI and a way to test it
- [ ] README results filled in with real numbers
