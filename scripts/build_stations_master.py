"""
Build the station reference table.

Three sources get merged into one file, because no single one has everything:

  indego-stations-*.csv        published station table - id, name, go-live date, status
  gbfs_station_information.json  live feed - street address, hardware type, coordinates
  gbfs_station_status.json       live feed - bikes and free docks right now

Capacity is not published anywhere directly. It comes from the status feed:
bikes currently at the station plus docks currently free is the number of docks.
That is a snapshot rather than history, so a station resized during the year
will be slightly off, but capacity rarely changes.

The go-live date gets bucketed into three cohorts so new stations can be
compared against the original network rather than lost inside an average.

Usage:
    python scripts/build_stations_master.py

Refresh the two JSON files by saving these URLs:
    https://gbfs.bcycle.com/bcycle_indego/station_information.json
    https://gbfs.bcycle.com/bcycle_indego/station_status.json
"""

import glob
import json
import os

import pandas as pd

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REF = os.path.join(HERE, "data", "reference")


def station_number(gbfs_id):
    """bcycle_indego_3004 -> 3004"""
    return int(gbfs_id.split("_")[-1])


def cohort(go_live):
    """Group stations by age so the expansion can be judged on its own terms."""
    if pd.isna(go_live):
        return None
    if go_live.year >= 2025:
        return "New"
    if go_live.year >= 2023:
        return "Recent"
    return "Established"


def main():
    with open(os.path.join(REF, "gbfs_station_information.json")) as f:
        info_raw = json.load(f)["data"]["stations"]
    with open(os.path.join(REF, "gbfs_station_status.json")) as f:
        status_raw = json.load(f)["data"]["stations"]

    info = pd.DataFrame([{
        "station_id": station_number(s["station_id"]),
        "address": s.get("address"),
        "lat_feed": s.get("lat"),
        "lon_feed": s.get("lon"),
        # bcycle's own field, not part of the GBFS spec - tells old kiosk
        # stations apart from the newer 3.0 dock hardware
        "station_type": s.get("_bcycle_station_type") or None,
    } for s in info_raw])

    status = pd.DataFrame([{
        "station_id": station_number(s["station_id"]),
        "bikes_now": s["num_bikes_available"],
        "docks_free_now": s["num_docks_available"],
        "capacity": s["num_bikes_available"] + s["num_docks_available"],
        "is_renting": s["is_renting"],
    } for s in status_raw])

    matches = sorted(glob.glob(os.path.join(REF, "indego-stations-*.csv")))
    if not matches:
        raise SystemExit("No indego-stations-*.csv in data/reference/")
    table = pd.read_csv(matches[-1])

    # The published export carries a run of blank rows at the end
    table = table.dropna(subset=["Station_ID"])
    table["station_id"] = table["Station_ID"].astype(int)
    table = table.rename(columns={
        "Station_Name": "station_name",
        "Day of Go_live_date": "go_live_date",
        "Status": "status",
    })[["station_id", "station_name", "go_live_date", "status"]]
    table["go_live_date"] = pd.to_datetime(
        table["go_live_date"], format="%m/%d/%Y", errors="coerce")

    # Outer joins throughout: the published table has stations the live feed has
    # retired, and the feed has stations opened since the table was published.
    merged = (table
              .merge(info, on="station_id", how="outer")
              .merge(status, on="station_id", how="outer"))
    merged["station_age"] = merged["go_live_date"].apply(cohort)
    # A handful of stations have no opening date in the published table.
    # Label them rather than leaving a blank group in the charts.
    merged["station_age"] = merged["station_age"].fillna("Unknown")

    out = os.path.join(REF, "stations_master.csv")
    merged.to_csv(out, index=False)

    print(f"published station table : {len(table):>4} rows")
    print(f"live feed               : {len(info):>4} rows")
    print(f"merged                  : {len(merged):>4} rows -> {out}")
    print(f"with a dock count       : {merged['capacity'].notna().sum():>4}")
    print(f"missing from live feed  : {merged['capacity'].isna().sum():>4} (retired or inactive)")


if __name__ == "__main__":
    main()
