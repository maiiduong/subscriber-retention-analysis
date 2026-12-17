**To:** Head of Subscriptions · **From:** Melanie Duong · **Date:** December 2026
**Subject:** Manual renewers who stop listening are 2% of subscribers but a quarter of the revenue we lose

## Bottom line

Manual renewers churn at 10.8 times the rate of auto-renew subscribers, and how often they listen in the two weeks before renewal separates those who stay from those who leave. I recommend testing an auto-renew offer and a re-engagement message on the least-engaged manual renewers: 11,563 subscribers in this half-month cohort, whose churn cost NT$817,000 in monthly revenue.

## What I found

*492,881 KKBox subscribers whose plans expired March 15–31, 2017; 4.9% churned.*

1. **Who cancels.** Manual renewers churned at 26.6% vs 2.4% for auto-renew. They are 10% of subscribers but 55% of churners and 59% of monthly revenue at risk. Renewal type (Cramér's V 0.34) and plan length (0.35) separate churners far more than registration channel (0.18) or city (0.08).
2. **What warns us first.** Churners listened less and faded: their daily listening fell 16% over the final two weeks (0.76 → 0.64 hours), while renewers held steady at 0.95 hours. Among manual renewers, churn fell from 80% in the least-engaged quartile to 16% in the most engaged. In a logistic regression that holds plan and profile constant, each standard deviation more of active days cut the odds of churning by half (odds ratio 0.51, 95% CI 0.49–0.52).
3. **How much it predicts.** Adding engagement to plan and profile data raised holdout AUC from 0.821 to 0.872. Churners' plans were worth NT$3.30 million a month (about US$109,000 at 2017 exchange rates). A quarter of that, NT$817,000, came from the 2.3% of subscribers who renew manually and sit in the bottom half of engagement; they churned at 47%.

**Hypothesis checks:** H1, H2, H3 and H5 held. H4 held only in part: engagement cut churn by far more percentage points for manual renewers, but the interaction term was not significant on the odds scale (odds ratio 0.97, p = 0.15). Engagement matters about equally in relative terms; manual renewers simply start from a much higher churn rate.

## What I recommend

| Action | Who it targets | KPI to watch | How to test it |
|---|---|---|---|
| Offer auto-renew, with a small incentive, at the next payment | Manual renewers in the bottom half of engagement (11,563 in this cohort) | Auto-renew uptake; 30-day renewal rate | A/B test: 1,551 per group detects a 5-point churn drop (4,328 for 3 points); both fit in one half-month cohort |
| Re-engagement message (new releases, saved playlists) 7–10 days before expiry | Same segment, listening falling week over week | Share of days active; renewal rate | Holdout group, same sizing |
| Weekly churn-risk list from the model | Retention and CRM teams | Churn rate in the top 10% of the risk list vs the rest | Compare flagged vs actual churn each month |
| Watch silent auto-renew subscribers | 134,210 auto-renew subscribers with no listening in the 14 days before renewal; 95% still renewed | Their listening and renewal next cycle | Track as a cohort; they are revenue today but a possible source of future churn |

## Caveats

- Observational data: low listening may signal a decision already made rather than cause it. Only the tests above can show that an action reduces churn.
- One cohort (plans expiring March 15–31, 2017). Results should be rechecked on other months.
- **Label fix:** 11,100 subscribers (32% of labeled churners who otherwise qualified) were labeled churned but paid for a renewal in March and never cancelled it. Their label contradicts the payment records, so they are left out. With them the churn rate would read 7.0% instead of 4.9%.
- Subscribers left out because their engagement window fell before the logs, or their plan had already lapsed, churned more (7.2% vs 4.9%), so rates here are somewhat lower than for the whole base.
- 12.6% of subscribers have no member profile and are left out of the regression only; half of recorded ages are placeholders.
