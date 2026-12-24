# Subscriber Engagement & Retention Analysis

Which subscribers cancel, what warns us first, and what churn costs. This is an analysis of KKBox, a music streaming service, using its anonymized subscriber, payment and daily listening data.

> **Status:** analysis complete; the Tableau dashboard is in progress. The one-page memo with recommendations is in [`docs/memo.md`](docs/memo.md).

## Questions

1. **Who cancels?** Churn by renewal type, plan length, registration channel, city, tenure and age.
2. **What warns us first?** Which listening behaviors in the two weeks before renewal go with churn, and how strongly.
3. **What is it worth?** Monthly revenue at risk, and the best segment for a retention test.

## Results

| Metric | Result |
|---|---|
| Subscribers analyzed | 492,881 (plans expiring March 15–31, 2017) |
| Churn rate | 4.9% |
| Churn: manual renewal vs auto-renew | 26.6% vs 2.4% (10.8×) |
| Strongest engagement signal | Share of days active: odds ratio 0.51 per standard deviation, holding plan and profile constant |
| Holdout AUC: plan and profile only → plus engagement | 0.821 → 0.872 |
| Monthly revenue at risk | NT$3.30 million (about US$109,000 at 2017 exchange rates) |

![Churn by engagement quartile and renewal type: manual renewers churn far more, and engagement separates them](outputs/figures/churn_by_engagement_and_renewal.png)

**Findings**

- **Manual renewers drive churn.** They are 10% of subscribers but 55% of churners and 59% of revenue at risk.
- **Listening warns early.** Churners' daily listening fell 16% over the two weeks before their plan expired (0.76 → 0.64 hours), while renewers held steady at 0.95. Among manual renewers, churn ran from 80% in the least-engaged quartile to 16% in the most engaged.
- **A small segment carries a quarter of the risk.** Manual renewers in the bottom half of engagement are 2.3% of subscribers. They churned at 47% and account for NT$817,000 a month, 25% of revenue at risk.
- **Auto-renew hides disengagement.** 134,210 auto-renew subscribers did not listen at all in the two weeks before renewal, and 95% of them renewed anyway.
- **Hypotheses:** H1, H2, H3 and H5 held. H4 held only in part: engagement cut churn by far more points for manual renewers, but on the odds scale the interaction was not significant (odds ratio 0.97, p = 0.15).

**Segments and risk rules** ([`notebooks/segments_and_tree.ipynb`](notebooks/segments_and_tree.ipynb))

- **K-means finds four kinds of listeners.** Built on behavior only, never on churn: steady, picking up, skippers and fading, plus subscribers who did not listen at all. Fading listeners churned at 6.4%, against 3.7% for steady ones. Among manual renewers the gap is 39% against 18%.
- **A decision tree puts the risk into rules.** Its high-risk groups hold 2.1% of held-out subscribers but 30% of churners, with a 72% churn rate.
- **The tree is easier to read, not more accurate.** Tuned, it ties the logistic regression on held-out subscribers (AUC 0.873 vs 0.872). The one-page version scores 0.850.

![Decision tree risk groups by churn rate on held-out subscribers](outputs/figures/decision_tree_rules.png)
**Recommendations:** A/B test an auto-renew offer and a pre-expiry re-engagement message on the low-engagement manual renewers. With 1,551 subscribers per group, the test can detect a 5-point drop in churn, and it fits in one half-month cohort. Also send a weekly churn-risk list from the model to the retention team. Details are in [`docs/memo.md`](docs/memo.md).
## Approach

- **SQL (DuckDB):** cleans and joins the four source files into one row per subscriber, then builds the segment KPIs. It uses CTEs, window functions (`ROW_NUMBER`, `NTILE`, `RANK`) and `GROUPING SETS`. See [`sql/`](sql/).
- **No leakage:** plan features use only payments made before the snapshot date, and engagement uses only the 14 days before each subscriber's renewal date. Churned subscribers lose access at expiry, so a log from after that date would give the answer away.
- **Python:** correlation analysis (point-biserial and Spearman), chi-square tests with Cramér's V, and logistic regression with odds ratios. It compares holdout AUC with and without engagement and sizes a retention A/B test. See [`notebooks/analysis.ipynb`](notebooks/analysis.ipynb).
- **Machine learning (scikit-learn):** k-means clustering on standardized behavior, with k chosen by inertia, silhouette and stability; a decision tree tuned by 5-fold cross-validation and tested on the same held-out 30% as the logistic regression. See [`notebooks/segments_and_tree.ipynb`](notebooks/segments_and_tree.ipynb).
- **Data quality:** every row dropped or cleaned is counted in `outputs/data_quality.csv`. That includes placeholder ages, impossible listening times and duplicate rows. A bias check compares the churn rate of subscribers analyzed with those excluded.
- **Label check:** 11,100 subscribers labeled churned had paid for a renewal in March and never cancelled it. That is 32% of the labeled churners who otherwise qualified. Their label contradicts the payment records, so they are left out. Keeping them would raise the churn rate from 4.9% to 7.0% and blur the difference between churners and renewers.
- **Tableau (in progress):** the aggregated tables in `outputs/tableau/` feed a KPI dashboard of churn, engagement and revenue at risk, filterable by segment.

## Data

From the WSDM 2018 [KKBox's Churn Prediction Challenge](https://www.kaggle.com/competitions/kkbox-churn-prediction-challenge) on Kaggle. Downloading it requires a free Kaggle account and accepting the competition rules. The raw files are not in this repository.

| File | Used for |
|---|---|
| `train_v2.csv` | Churn label (renewed or not in March 2017) |
| `members_v3.csv` | City, age, registration channel, tenure |
| `transactions.csv` | Plan and payment features before the snapshot |
| `transactions_v2.csv` | Label checks only (never a feature) |
| `user_logs_v2.csv` | Daily listening (engagement) |

## How to run

```
pip install -r requirements.txt
python src/run_pipeline.py        # finds the CSVs in the folder that holds the project
```

Then open `notebooks/analysis.ipynb` and run all cells, then `notebooks/segments_and_tree.ipynb` (about 2 minutes). To test the code without the real data, run `python src/make_fake_sample.py` and then `python src/run_pipeline.py --sample`. The sample is made up and its numbers mean nothing.

The pipeline also finds CSVs inside subfolders, such as the ones Windows creates when it extracts an archive. To read them from somewhere else, set `KKBOX_RAW_DIR`. The working database goes to `<home>/kkbox-data`; set `KKBOX_DATA_DIR` to change that.

## Files

| Path | Contents |
|---|---|
| `sql/` | DuckDB pipeline, run in order by `src/run_pipeline.py` |
| `src/run_pipeline.py` | Loads the CSVs, runs the SQL, exports the outputs |
| `src/make_fake_sample.py` | Writes a small fake dataset for testing the code |
| `notebooks/analysis.ipynb` | Statistics, charts and the key numbers |
| `notebooks/segments_and_tree.ipynb` | K-means segments, decision tree and model comparison |
| `outputs/` | Data-quality table, model results and figures |
| `outputs/tableau/` | Aggregated tables for the Tableau dashboard |
| `docs/` | Memo with findings and recommendations, analysis plan, dashboard spec |

## Caveats

- The k-means segments overlap at the edges (silhouette 0.30). They are useful for targeting, but they are not sharply separate groups.
- This data is observational: it shows which behaviors go with churn, not what causes it. Only a controlled test can show that an intervention reduces churn.
- KKBox is a music service in Taiwan, and its data is from 2017. The method carries over to other subscription products, but the specific rates do not.
- City and registration channel are anonymized codes, so segments can be compared but not named.
- Subscribers left out because their engagement window started before the logs, or because their plan had already lapsed, churned more (7.2% vs 4.9%). The rates here are therefore somewhat lower than for the whole subscriber base.
