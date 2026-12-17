"""Write a small FAKE dataset in the same format as the KKBox files.

It exists only to test the pipeline and notebook before the real data is
downloaded. Every number in it is made up: never report results from it.

    python src/make_fake_sample.py          # 4,000 fake subscribers
    python src/run_pipeline.py --sample     # then run the pipeline on them

The files go to <data folder>/sample_FAKE/raw (data folder: see run_pipeline.py).
"""
from __future__ import annotations

import argparse
import os
from pathlib import Path

import numpy as np
import pandas as pd

DATA_ROOT = Path(os.environ.get("KKBOX_DATA_DIR", Path.home() / "kkbox-data"))
SNAPSHOT = pd.Timestamp("2017-03-01")
PRICE = {7: 35, 30: 149, 90: 447, 180: 894}


def ymd(dates) -> np.ndarray:
    return pd.to_datetime(pd.Series(dates)).dt.strftime("%Y%m%d").astype(int).to_numpy()


def sigmoid(x):
    return 1 / (1 + np.exp(-x))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--n", type=int, default=4000, help="number of fake subscribers")
    parser.add_argument("--seed", type=int, default=7)
    args = parser.parse_args()
    rng = np.random.default_rng(args.seed)
    n = args.n
    out = DATA_ROOT / "sample_FAKE" / "raw"
    out.mkdir(parents=True, exist_ok=True)

    msno = np.array([f"FAKE{i:06d}" for i in range(n)])

    # --- Profiles, with the same kinds of placeholders as the real file -------------
    bd = rng.integers(16, 61, n)
    junk = rng.random(n)
    bd = np.where(junk < 0.40, 0, bd)
    bd = np.where((junk >= 0.40) & (junk < 0.42), rng.choice([-38, 931, 1051], n), bd)
    channel = rng.choice([7, 9, 3, 4, 13], n, p=[0.40, 0.30, 0.15, 0.10, 0.05])
    members = pd.DataFrame({
        "msno": msno,
        "city": rng.choice([1, 13, 5, 4, 15, 22, 6, 14], n,
                           p=[0.45, 0.12, 0.09, 0.08, 0.08, 0.07, 0.06, 0.05]),
        "bd": bd,
        "gender": rng.choice(["", "male", "female"], n, p=[0.55, 0.23, 0.22]),
        "registered_via": channel,
        "registration_init_time": ymd(SNAPSHOT - pd.to_timedelta(rng.integers(30, 4500, n), "D")),
    })
    # 1% have no profile; a few rows are duplicated
    members = members.sample(frac=0.99, random_state=args.seed)
    members = pd.concat([members, members.head(15)], ignore_index=True)

    # --- Plans and the hidden drivers of churn -----------------------------------------
    auto = (rng.random(n) < 0.72).astype(int)
    plan_days = rng.choice([30, 7, 90, 180], n, p=[0.86, 0.04, 0.06, 0.04])
    list_price = np.array([PRICE[d] for d in plan_days])
    free = rng.random(n) < 0.05
    discounted = ~free & (rng.random(n) < 0.08)
    paid = np.where(free, 0, np.where(discounted, np.round(list_price * 0.7), list_price)).astype(int)
    method = np.where(auto == 1, rng.choice([41, 40, 36], n, p=[0.7, 0.2, 0.1]),
                      rng.choice([38, 39, 32, 29], n))
    cancelled = rng.random(n) < 0.04
    expire = SNAPSHOT + pd.to_timedelta(rng.integers(0, 31, n), "D")
    engagement = rng.normal(0, 1, n)

    logit = (-2.3 + 2.2 * (1 - auto) + 1.6 * cancelled + 0.9 * free
             - 0.7 * engagement + 0.3 * (channel == 4) + rng.normal(0, 0.5, n))
    churn = (rng.random(n) < sigmoid(logit)).astype(int)

    # --- Payment history before the snapshot (transactions.csv) ------------------------
    rows = []
    for i in range(n):
        last_txn = expire[i] - pd.Timedelta(days=int(plan_days[i]))
        if last_txn >= SNAPSHOT:  # short plans: renewed early, just before the snapshot
            last_txn = SNAPSHOT - pd.Timedelta(days=int(rng.integers(1, 6)))
        for k in range(int(rng.integers(1, 13))):
            t = last_txn - pd.Timedelta(days=int(plan_days[i]) * k)
            e = expire[i] if k == 0 else t + pd.Timedelta(days=int(plan_days[i]))
            rows.append((msno[i], method[i], plan_days[i], list_price[i], paid[i],
                         auto[i], t, e, 0))
        if cancelled[i]:  # cancelled the current plan before the snapshot
            t = min(last_txn + pd.Timedelta(days=int(rng.integers(1, 20))),
                    SNAPSHOT - pd.Timedelta(days=1))
            rows.append((msno[i], method[i], plan_days[i], list_price[i], 0, 0, t, expire[i], 1))
    cols = ["msno", "payment_method_id", "payment_plan_days", "plan_list_price",
            "actual_amount_paid", "is_auto_renew", "transaction_date",
            "membership_expire_date", "is_cancel"]
    history = pd.DataFrame(rows, columns=cols)
    # A few rows with the expiry before the transaction date (a real data issue)
    bad = history.sample(10, random_state=args.seed).index
    history.loc[bad, "membership_expire_date"] = (
        history.loc[bad, "transaction_date"] - pd.Timedelta(days=3))

    # --- March transactions (transactions_v2.csv): renewals and cancellations ----------
    march = []
    for i in range(n):
        if churn[i] == 0:
            t = max(expire[i] - pd.Timedelta(days=int(rng.integers(0, 4))), SNAPSHOT)
            march.append((msno[i], method[i], plan_days[i], list_price[i], paid[i], auto[i],
                          t, expire[i] + pd.Timedelta(days=int(plan_days[i])), 0))
        elif rng.random() < 0.3:  # a March cancellation: the pipeline must NOT use it
            t = max(expire[i] - pd.Timedelta(days=int(rng.integers(1, 10))), SNAPSHOT)
            march.append((msno[i], method[i], plan_days[i], list_price[i], 0, 0, t, expire[i], 1))
    march = pd.DataFrame(march, columns=cols)
    march = pd.concat([march, history.tail(20)], ignore_index=True)  # overlap between files

    for df in (history, march):
        for c in ("transaction_date", "membership_expire_date"):
            df[c] = ymd(df[c])

    # --- Daily listening in March (user_logs_v2.csv) -----------------------------------
    days = pd.date_range(SNAPSHOT, "2017-03-31")
    days_to_exp = ((expire.to_numpy()[:, None] - days.to_numpy()[None, :])
                   / np.timedelta64(1, "D"))
    p_active = sigmoid(0.6 + 0.9 * engagement)[:, None] * np.ones((n, len(days)))
    fading = (churn[:, None] == 1) & (days_to_exp <= 14)
    p_active = np.where(fading, p_active * (0.4 + 0.6 * np.clip(days_to_exp / 14, 0, 1)), p_active)
    active = rng.random((n, len(days))) < p_active
    active &= ~((churn[:, None] == 1) & (days_to_exp <= 0))  # churners lose access at expiry

    ui, di = np.nonzero(active)
    eng = engagement[ui]
    plays = rng.poisson(np.exp(3.0 + 0.35 * eng)) + 1
    skip = np.clip(0.25 - 0.06 * eng, 0.05, 0.6)
    n25 = rng.binomial(plays, skip)
    rest = plays - n25
    n50 = rng.binomial(rest, 0.07)
    rest -= n50
    n75 = rng.binomial(rest, 0.06)
    rest -= n75
    n985 = rng.binomial(rest, 0.05)
    n100 = rest - n985
    secs = (n100 * 230 + n985 * 210 + n75 * 150 + n50 * 90 + n25 * 30) * rng.uniform(0.8, 1.2, len(ui))
    odd = rng.random(len(ui))
    secs = np.where(odd < 0.001, -rng.uniform(1e4, 1e6, len(ui)), secs)              # negative
    secs = np.where((odd >= 0.001) & (odd < 0.002), rng.uniform(9e4, 2e5, len(ui)), secs)  # over 24 h
    logs = pd.DataFrame({
        "msno": msno[ui],
        "date": ymd(days[di]),
        "num_25": n25, "num_50": n50, "num_75": n75, "num_985": n985, "num_100": n100,
        "num_unq": np.maximum(1, np.round(plays * rng.uniform(0.6, 0.95, len(ui)))).astype(int),
        "total_secs": np.round(secs, 3),
    })

    # --- Labels (train_v2.csv), with a couple of duplicate rows -------------------------
    labels = pd.DataFrame({"msno": msno, "is_churn": churn})
    dupes = labels.head(3).copy()
    dupes.loc[dupes.index[0], "is_churn"] = 1 - dupes.loc[dupes.index[0], "is_churn"]  # one conflict
    labels = pd.concat([labels, dupes], ignore_index=True)

    files = {
        "members_v3.csv": members,
        "transactions.csv": history,
        "transactions_v2.csv": march,
        "user_logs_v2.csv": logs,
        "train_v2.csv": labels,
    }
    for name, df in files.items():
        df.to_csv(out / name, index=False)
        print(f"  {name:<20} {len(df):>8,} rows")
    (out / "README_FAKE.txt").write_text(
        "These files are FAKE, made by src/make_fake_sample.py to test the code.\n"
        "Never report numbers from them.\n", encoding="utf-8")
    print(f"\nFAKE test data written to {out}")


if __name__ == "__main__":
    main()
