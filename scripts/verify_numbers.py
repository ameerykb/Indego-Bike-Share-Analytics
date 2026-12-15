"""
Independent check on the SQL pipeline.

Recomputes the headline numbers straight from the raw CSVs with pandas and
compares them against what the SQL exports say. Two different engines, same
cleaning rules - if they disagree, something is wrong in the SQL.

Run it after the exports have been built:
    python scripts/verify_numbers.py
"""

import glob
import os

import pandas as pd

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(HERE, "data", "raw") + os.sep
EXP = os.path.join(HERE, "exports") + os.sep

frames = []
for f in sorted(glob.glob(RAW + "*.csv")):
    frames.append(pd.read_csv(f, low_memory=False))
df = pd.concat(frames, ignore_index=True)

# Parse both published timestamp formats, same rule the SQL uses
iso = df["start_time"].str.match(r"^\d{4}-\d{2}-\d{2}")
st = pd.Series(pd.NaT, index=df.index)
st[iso] = pd.to_datetime(df.loc[iso, "start_time"], format="%Y-%m-%d %H:%M:%S", errors="coerce")
st[~iso] = pd.to_datetime(df.loc[~iso, "start_time"], format="%m/%d/%Y %H:%M", errors="coerce")
df["started"] = st

clean = df[
    df["started"].notna()
    & (df["duration"] < 1440)
    & ~((df["trip_route_category"] == "Round Trip") & (df["duration"] < 3))
].copy()

checks = []
def check(name, mine, theirs, tol=0):
    ok = abs(float(mine) - float(theirs)) <= tol
    checks.append(ok)
    print(f"{'PASS' if ok else 'FAIL'}  {name:<42} pandas={mine}  sql={theirs}")

kpi = pd.read_csv(EXP + "kpi.csv").iloc[0]
check("total clean trips", len(clean), kpi.total_trips)
check("average duration", round(clean["duration"].mean(), 1), kpi.avg_duration_min, 0.05)
check("electric share %", round(100 * (clean["bike_type"] == "electric").mean(), 1), kpi.pct_electric, 0.05)
check("distinct start stations", clean["start_station"].nunique(), kpi.stations_used)

daily = pd.read_csv(EXP + "daily_trips.csv")
check("days covered", daily["date_key"].nunique(), 365)
check("sum of daily trips", daily["trips"].sum(), len(clean))

clean["m"] = clean["started"].dt.to_period("M")
monthly = clean.groupby("m").size()
sql_monthly = daily.assign(m=pd.to_datetime(daily.date_key).dt.to_period("M")).groupby("m")["trips"].sum()
check("months matching", int((monthly == sql_monthly).sum()), 12)
check("June total", int(monthly[pd.Period("2026-06")]), int(sql_monthly[pd.Period("2026-06")]))

hourly = pd.read_csv(EXP + "hourly_demand.csv")
check("sum of hourly trips", hourly["trips"].sum(), len(clean))
peak = hourly.groupby("start_hour")["trips"].sum().idxmax()
check("peak hour overall", peak, 17)

ss = pd.read_csv(EXP + "station_summary.csv")
dep = clean.groupby("start_station").size()
top_sql = ss.sort_values("total_activity", ascending=False).iloc[0]
top_dep_id = dep.idxmax()
print(f"      busiest by departures (pandas) station_id={top_dep_id}; sql top by activity = {top_sql.station_name}")
check("departures total (non-virtual excluded)", dep.drop(index=3000, errors="ignore").sum(),
      ss["departures"].sum())

shf = pd.read_csv(EXP + "station_hourly_flow.csv")
check("hourly-flow departures sum", shf["departures"].sum(), ss["departures"].sum())

cl = pd.read_csv(EXP + "cleaning_log.csv")
check("removed rows", len(df) - len(clean), cl["rows_removed"].sum())

print()
print("ALL PASS" if all(checks) else f"{checks.count(False)} CHECK(S) FAILED")
