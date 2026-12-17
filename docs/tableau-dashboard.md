# Tableau dashboard spec

**Title:** Who cancels, and what warns us first?
**Subtitle:** KKBox subscribers whose plans expired in March 2017 · engagement = the 14 days before expiry

Build it in Tableau Public (free) from the CSVs in `outputs/tableau/`, then publish it and add the link to the README.

## Data sources

| File | Grain | Use |
|---|---|---|
| `subscriber_cube.csv` | One row per combination of renewal type, plan, channel, city, tenure and engagement quartile | KPI tiles, filters, segment bars |
| `engagement_curve.csv` | Outcome × renewal type × day before expiry | Listening curve |
| `engagement_bands.csv` | Weekly listening band | Churn by listening band |

The cube holds counts, not rates. Always compute a rate as a sum divided by a sum, so it stays right under any filter:

| Calculated field | Formula |
|---|---|
| Churn rate | `SUM([churners]) / SUM([subscribers])` |
| Avg weekly listening (h) | `SUM([sum_weekly_listen_hours]) / SUM([subscribers])` |
| Avg share of days active | `SUM([sum_active_day_share]) / SUM([subscribers])` |
| Revenue at risk (NT$/month) | `SUM([revenue_at_risk_ntd])` |
| Listening per subscriber (curve) | `SUM([total_listen_hours]) / SUM([group_subscribers])` |

In the curve, each day row repeats `group_subscribers`. Sum it across renewal types (not across days), with the day on the axis.

## Layout (1200 × 800)

1. **KPI tiles row:** Subscribers · Churn rate · Auto-renew share · Avg weekly listening · Revenue at risk. One number each, with the label above it. Make churn rate the largest.
2. **Filter row, under the tiles:** Renewal type, Plan length, Registration channel, City, Tenure. Use single dropdowns that apply to every sheet from the cube.
3. **Left, large: "Churn by engagement and renewal type."** Grouped columns: engagement quartile on the x-axis, churn rate on the y-axis, colored by renewal type. Label only the Q1 and Q4 bars.
4. **Right, large: "Listening before renewal."** Lines: days before expiry (−14 to −1) on the x-axis, listening per subscriber on the y-axis, one line each for Renewed and Churned. Put the end value at the right edge of each line.
5. **Bottom left: "Churn by segment."** Horizontal bars sorted by churn rate, with a parameter to switch the dimension (channel, city, tenure, plan length), and a dashed reference line at the overall churn rate labeled "Average X%".
6. **Bottom right: "Revenue at risk by segment."** Horizontal bars, same dimension parameter.

## Style

- **Colors:** blue `#257de0` for single-series charts. For pairs, use blue for Renewed and Auto-renew, and orange `#f47230` for Churned and Manual renewal, so orange always means the at-risk group.
- **Text:** near-black `#191919`, with secondary text and axes in gray `#666666`. Gridlines are light gray `#e7e7e7` and horizontal only. No borders and no chart backgrounds.
- **Tooltips:** segment, subscribers, churners, churn rate, and revenue at risk on every mark.
- **Footer note:** "Source: KKBox Churn Prediction Challenge (WSDM 2018, Kaggle). Observational data: shows association, not cause."
