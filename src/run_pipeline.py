"""Build the subscriber analysis tables from the KKBox CSV files with DuckDB.

Run from the project folder:
    python src/run_pipeline.py              # the real data
    python src/run_pipeline.py --sample     # fake test data from make_fake_sample.py
    python src/run_pipeline.py --skip-load  # reuse the loaded raw tables, rerun the SQL only

Raw CSVs: found in the folder that holds this project folder, or in any folder
inside it (so files extracted into their own subfolders are found too).
Set KKBOX_RAW_DIR to look somewhere else.

Working files (the DuckDB database and the subscriber table) go to KKBOX_DATA_DIR
if set, otherwise <home>/kkbox-data. They stay out of OneDrive because they are
large and rewritten on every run.
"""
from __future__ import annotations

import argparse
import os
import sys
import time
from pathlib import Path

import duckdb

PROJECT = Path(__file__).resolve().parents[1]
SQL_DIR = PROJECT / "sql"
RAW_ROOT = Path(os.environ.get("KKBOX_RAW_DIR", PROJECT.parent))
DATA_ROOT = Path(os.environ.get("KKBOX_DATA_DIR", Path.home() / "kkbox-data"))

# Analysis settings, explained in docs/analysis-plan.md
SNAPSHOT_DATE = "2017-03-01"  # plan features use only transactions before this date
WINDOW_DAYS = 14              # engagement = the 14 days before each subscriber's expiry

# Raw table -> ([(file name, required?)], column types). Columns are matched by name.
RAW_TABLES = {
    "raw_train": (
        [("train_v2.csv", True)],
        {"msno": "VARCHAR", "is_churn": "INTEGER"},
    ),
    "raw_members": (
        [("members_v3.csv", True)],
        {"msno": "VARCHAR", "city": "INTEGER", "bd": "INTEGER", "gender": "VARCHAR",
         "registered_via": "INTEGER", "registration_init_time": "INTEGER"},
    ),
    "raw_transactions": (
        [("transactions.csv", True), ("transactions_v2.csv", False)],
        {"msno": "VARCHAR", "payment_method_id": "INTEGER", "payment_plan_days": "INTEGER",
         "plan_list_price": "INTEGER", "actual_amount_paid": "INTEGER",
         "is_auto_renew": "INTEGER", "transaction_date": "INTEGER",
         "membership_expire_date": "INTEGER", "is_cancel": "INTEGER"},
    ),
    "raw_user_logs": (
        [("user_logs_v2.csv", True)],
        {"msno": "VARCHAR", "date": "INTEGER", "num_25": "INTEGER", "num_50": "INTEGER",
         "num_75": "INTEGER", "num_985": "INTEGER", "num_100": "INTEGER",
         "num_unq": "INTEGER", "total_secs": "DOUBLE"},
    ),
}

# Table -> output file. Small tables go in the project; the subscriber-level
# table is large, so it stays in the data folder.
EXPORTS = {
    "data_quality": "data_quality.csv",
    "kpi_summary": "tableau/kpi_summary.csv",
    "segment_kpis": "tableau/segment_kpis.csv",
    "engagement_bands": "tableau/engagement_bands.csv",
    "churn_by_renewal_engagement": "tableau/churn_by_renewal_engagement.csv",
    "engagement_curve": "tableau/engagement_curve.csv",
    "tableau_cube": "tableau/subscriber_cube.csv",
}


def quoted(path: Path) -> str:
    """A file path as a SQL string literal."""
    return "'" + path.as_posix().replace("'", "''") + "'"


def find_file(name: str, root: Path) -> Path | None:
    """The shallowest file called `name` under root, outside this project's own folder."""
    matches = [p for p in root.rglob(name) if p.is_file() and PROJECT not in p.parents]
    return min(matches, key=lambda p: len(p.parts)) if matches else None


def locate_raw(raw_root: Path) -> dict[str, Path | None]:
    """Find every raw file, or stop with a clear message if a required one is missing."""
    found = {name: find_file(name, raw_root)
             for files, _ in RAW_TABLES.values() for name, _ in files}
    missing = [name for files, _ in RAW_TABLES.values()
               for name, required in files if required and found[name] is None]
    if missing:
        archives = sorted(p.name for p in raw_root.rglob("*.7z"))
        hint = ("\nThese .7z archives still need extracting: " + ", ".join(archives)
                if archives else "")
        sys.exit(f"Missing from {raw_root} and its subfolders:\n  " + "\n  ".join(missing)
                 + hint + "\nSee docs/analysis-plan.md, Day 1, for the download.")
    return found


def load_raw(con: duckdb.DuckDBPyConnection, found: dict[str, Path | None]) -> None:
    for table, (files, types) in RAW_TABLES.items():
        paths = [found[name] for name, _ in files if found[name] is not None]
        type_map = "{" + ", ".join(f"'{col}': '{typ}'" for col, typ in types.items()) + "}"
        file_list = "[" + ", ".join(quoted(p) for p in paths) + "]"
        start = time.time()
        try:
            con.execute(
                f"CREATE OR REPLACE TABLE {table} AS SELECT * FROM read_csv("
                f"{file_list}, header = true, union_by_name = true, types = {type_map})"
            )
        except duckdb.Error as err:
            sys.exit(f"Could not read {', '.join(p.name for p in paths)}: {err}\n"
                     f"Expected columns: {', '.join(types)}")
        columns = {row[0] for row in con.execute(f"DESCRIBE {table}").fetchall()}
        absent = set(types) - columns
        if absent:
            sys.exit(f"{table} is missing columns: {', '.join(sorted(absent))}")
        rows = con.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
        print(f"  {table:<17} {rows:>13,} rows  ({', '.join(p.name for p in paths)}, "
              f"{time.time() - start:.0f}s)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sample", action="store_true",
                        help="use the fake test data from make_fake_sample.py")
    parser.add_argument("--skip-load", action="store_true",
                        help="reuse the raw tables already in the database")
    args = parser.parse_args()

    if args.sample:
        data_dir = DATA_ROOT / "sample_FAKE"
        raw_root = data_dir / "raw"
        out_dir = PROJECT / "outputs" / "sample_FAKE"
        print("FAKE SAMPLE DATA: the outputs test the code and mean nothing.\n")
    else:
        data_dir = DATA_ROOT
        raw_root = RAW_ROOT
        out_dir = PROJECT / "outputs"
    found = None
    if not args.skip_load:
        print(f"Looking for the CSVs in {raw_root}")
        found = locate_raw(raw_root)  # stops here if a file is missing

    data_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "tableau").mkdir(parents=True, exist_ok=True)
    con = duckdb.connect(str(data_dir / "kkbox.duckdb"))

    if found is None:
        print("Reusing the raw tables already loaded.")
    else:
        load_raw(con, found)

    con.execute(f"""
        CREATE OR REPLACE TABLE pipeline_params AS
        SELECT
            DATE '{SNAPSHOT_DATE}'                                       AS snapshot_date,
            CAST({WINDOW_DAYS} AS INTEGER)                               AS window_days,
            CAST(DATE '{SNAPSHOT_DATE}' + INTERVAL 1 MONTH - INTERVAL 1 DAY AS DATE)
                                                                         AS label_month_end
    """)

    print("\nRunning SQL")
    for sql_file in sorted(SQL_DIR.glob("*.sql")):
        start = time.time()
        con.execute(sql_file.read_text(encoding="utf-8"))
        print(f"  {sql_file.name:<32} {time.time() - start:5.1f}s")

    print(f"\nWriting outputs to {out_dir}")
    for table, rel_path in EXPORTS.items():
        con.execute(f"COPY {table} TO {quoted(out_dir / rel_path)} (HEADER, DELIMITER ',')")
        print(f"  {rel_path}")
    con.execute(f"COPY subscribers TO {quoted(data_dir / 'subscribers.parquet')} (FORMAT parquet)")
    print(f"  {data_dir / 'subscribers.parquet'} (subscriber-level, for the notebook)")

    print("\nCohort funnel")
    funnel = con.execute(
        "SELECT check_name, n, pct FROM data_quality WHERE area IN ('Cohort', 'Bias check') "
        "ORDER BY step").fetchall()
    for name, n, pct in funnel:
        share = "" if pct is None else f"  {pct:6.1%}"
        print(f"  {name:<52} {n:>11,}{share}")

    k = con.execute("SELECT subscribers, churn_rate, auto_renew_share, "
                    "avg_weekly_listen_hours FROM kpi_summary").fetchone()
    print(f"\nSubscribers analyzed: {k[0]:,} | churn rate {k[1]:.1%} | "
          f"auto-renew {k[2]:.1%} | avg weekly listening {k[3]:.1f} h")
    con.close()


if __name__ == "__main__":
    main()
