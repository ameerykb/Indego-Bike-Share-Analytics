"""
Pull every analysis view out of MySQL and write it to exports/ as CSV.

Power BI reads these files, not the trip table. That is deliberate: the fact
table is 1.5 million rows and the biggest export here is a few thousand, so
the report opens and refreshes quickly even on a machine with 8GB of RAM.

Usage:
    python scripts/export_for_powerbi.py

Connection settings come from environment variables if they are set, otherwise
the defaults below are used:
    INDEGO_DB_HOST, INDEGO_DB_PORT, INDEGO_DB_USER, INDEGO_DB_PASSWORD,
    INDEGO_DB_SOCKET
"""

import os
import sys

import pandas as pd
import pymysql

EXPORTS = {
    "kpi":                 "SELECT * FROM v_kpi",
    "daily_trips":         "SELECT * FROM v_daily_trips ORDER BY date_key",
    "hourly_demand":       "SELECT * FROM v_hourly_demand ORDER BY weekday_num, start_hour",
    "station_summary":     "SELECT * FROM v_station_summary ORDER BY total_activity DESC",
    "station_hourly_flow": "SELECT * FROM v_station_hourly_flow ORDER BY station_id, is_weekend, start_hour",
    "od_flows":            "SELECT * FROM v_od_flows ORDER BY trips DESC",
    "expansion_cohort":    "SELECT * FROM v_expansion_cohort",
    "rider_mix":           "SELECT * FROM v_rider_mix ORDER BY year, month_num",
    "duration_buckets":    "SELECT * FROM v_duration_buckets ORDER BY duration_bucket",
    "cleaning_log":        "SELECT * FROM cleaning_log",
    "dim_date":            "SELECT * FROM dim_date ORDER BY date_key",
    "dim_station":         "SELECT * FROM dim_station ORDER BY station_id",
}


def connect():
    socket = os.environ.get("INDEGO_DB_SOCKET")
    kwargs = {
        "user": os.environ.get("INDEGO_DB_USER", "root"),
        "password": os.environ.get("INDEGO_DB_PASSWORD", ""),
        "database": "indego",
        "charset": "utf8mb4",
    }
    if socket:
        kwargs["unix_socket"] = socket
    else:
        kwargs["host"] = os.environ.get("INDEGO_DB_HOST", "127.0.0.1")
        kwargs["port"] = int(os.environ.get("INDEGO_DB_PORT", 3306))
    return pymysql.connect(**kwargs)


def main():
    out_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "exports")
    os.makedirs(out_dir, exist_ok=True)

    try:
        conn = connect()
    except pymysql.err.OperationalError as exc:
        print("Could not connect to MySQL:", exc)
        print("Check the INDEGO_DB_* environment variables, or that the server is running.")
        sys.exit(1)

    try:
        for name, query in EXPORTS.items():
            df = pd.read_sql(query, conn)
            path = os.path.join(out_dir, name + ".csv")
            df.to_csv(path, index=False)
            print(f"{name + '.csv':<28} {len(df):>8,} rows   {os.path.getsize(path) / 1024:>8.0f} KB")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
