"""
Pull the figures the standalone dashboard needs out of MySQL into
dashboard/data.json. Run this before build_dashboard.py.

Connection settings come from INDEGO_DB_* environment variables, same as
export_for_powerbi.py.
"""

import json
import os

import pandas as pd
import pymysql
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

_kw = {"user": os.environ.get("INDEGO_DB_USER", "root"),
       "password": os.environ.get("INDEGO_DB_PASSWORD", ""),
       "database": "indego", "charset": "utf8mb4"}
if os.environ.get("INDEGO_DB_SOCKET"):
    _kw["unix_socket"] = os.environ["INDEGO_DB_SOCKET"]
else:
    _kw["host"] = os.environ.get("INDEGO_DB_HOST", "127.0.0.1")
    _kw["port"] = int(os.environ.get("INDEGO_DB_PORT", 3306))
c = pymysql.connect(**_kw)
q = lambda s: pd.read_sql(s, c)

out = {}
out["kpi"] = q("SELECT * FROM v_kpi").iloc[0].to_dict()
out["monthly"] = q("""SELECT CONCAT(year,'-',LPAD(month_num,2,'0')) AS ym, month_name, year,
  SUM(trips) AS trips FROM v_daily_trips GROUP BY year, month_num, month_name ORDER BY year, month_num""").to_dict("records")
out["hourly"] = q("""SELECT start_hour,
  ROUND(SUM(CASE WHEN is_weekend=0 THEN avg_trips_per_day ELSE 0 END)/5,1) AS weekday,
  ROUND(SUM(CASE WHEN is_weekend=1 THEN avg_trips_per_day ELSE 0 END)/2,1) AS weekend
  FROM v_hourly_demand GROUP BY start_hour ORDER BY start_hour""").to_dict("records")
out["heatmap"] = q("""SELECT weekday_num, weekday_name, start_hour, avg_trips_per_day
  FROM v_hourly_demand ORDER BY weekday_num, start_hour""").to_dict("records")
out["top_stations"] = q("""SELECT station_name, departures, arrivals, total_activity, capacity, activity_per_dock
  FROM v_station_summary ORDER BY total_activity DESC LIMIT 12""").to_dict("records")
out["drain"] = q("""SELECT station_name, capacity, ROUND(SUM(net_flow_per_day),1) AS net_per_day,
  ROUND(100*SUM(net_flow_per_day)/capacity,1) AS pct_cap FROM v_station_hourly_flow
  WHERE is_weekend=0 AND start_hour BETWEEN 7 AND 9 AND capacity >= 10
  GROUP BY station_id, station_name, capacity ORDER BY pct_cap ASC LIMIT 10""").to_dict("records")
out["fill"] = q("""SELECT station_name, capacity, ROUND(SUM(net_flow_per_day),1) AS net_per_day,
  ROUND(100*SUM(net_flow_per_day)/capacity,1) AS pct_cap FROM v_station_hourly_flow
  WHERE is_weekend=0 AND start_hour BETWEEN 7 AND 9 AND capacity >= 10
  GROUP BY station_id, station_name, capacity ORDER BY pct_cap DESC LIMIT 10""").to_dict("records")
out["cohort"] = q("SELECT * FROM v_expansion_cohort ORDER BY FIELD(station_age,'Established','Recent','New')").to_dict("records")
out["duration"] = q("""SELECT duration_bucket, SUM(trips) AS trips FROM v_duration_buckets
  GROUP BY duration_bucket ORDER BY duration_bucket""").to_dict("records")
out["pass_mix"] = q("""SELECT passholder_type, SUM(trips) AS trips FROM v_rider_mix
  GROUP BY passholder_type ORDER BY trips DESC""").to_dict("records")
out["bike_mix_month"] = q("""SELECT CONCAT(year,'-',LPAD(month_num,2,'0')) AS ym, bike_type, SUM(trips) AS trips
  FROM v_rider_mix GROUP BY year, month_num, bike_type ORDER BY year, month_num""").to_dict("records")
out["stations_geo"] = q("""
  SELECT s.station_name, s.latitude, s.longitude, s.total_activity, s.capacity,
         s.station_age, s.net_flow,
         ROUND(100 * am.net_am / NULLIF(s.capacity,0), 1) AS am_pct_cap
  FROM v_station_summary s
  LEFT JOIN (
      SELECT station_id, SUM(net_flow_per_day) AS net_am
      FROM v_station_hourly_flow
      WHERE is_weekend = 0 AND start_hour BETWEEN 7 AND 9
      GROUP BY station_id
  ) am ON am.station_id = s.station_id
  WHERE s.latitude IS NOT NULL AND s.total_activity > 0""").to_dict("records")
out["top_od"] = q("SELECT origin, destination, trips, avg_duration_min FROM v_od_flows ORDER BY trips DESC LIMIT 12").to_dict("records")
out["weekend_split"] = q("""SELECT is_weekend, ROUND(AVG(trips)) AS avg_daily_trips, ROUND(AVG(avg_duration_min),1) AS avg_dur
  FROM v_daily_trips WHERE trips > 0 GROUP BY is_weekend""").to_dict("records")
out["casual_by_daytype"] = q("""SELECT is_weekend, ROUND(100*SUM(casual_trips)/SUM(trips),1) AS pct_casual
  FROM v_daily_trips GROUP BY is_weekend""").to_dict("records")
out["cleaning"] = q("SELECT * FROM cleaning_log ORDER BY rows_removed DESC").to_dict("records")

def conv(o):
    import decimal, datetime
    if isinstance(o, decimal.Decimal): return float(o)
    if isinstance(o, (datetime.date, datetime.datetime)): return str(o)
    return str(o)

json.dump(out, open(os.path.join(HERE, "dashboard", "data.json"), "w"), default=conv)
print("written")
for k,v in out.items():
    print(f"  {k}: {len(v) if isinstance(v,list) else 1}")
