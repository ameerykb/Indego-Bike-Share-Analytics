-- Analysis layer.
--
-- Everything Power BI reads comes from here. The point is that the 1.5 million
-- row fact table never leaves the database - Power BI gets summaries that are
-- a few thousand rows at most, which is what makes this work on a laptop with
-- 8GB of RAM.

USE indego;

-- ---------------------------------------------------------------------------
-- Headline numbers
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_kpi AS
SELECT
    COUNT(*)                                                   AS total_trips,
    COUNT(DISTINCT start_date)                                 AS days_covered,
    ROUND(COUNT(*) / COUNT(DISTINCT start_date))               AS trips_per_day,
    ROUND(AVG(duration_min), 1)                                AS avg_duration_min,
    ROUND(100 * SUM(bike_type = 'electric') / COUNT(*), 1)     AS pct_electric,
    ROUND(100 * SUM(is_round_trip) / COUNT(*), 1)              AS pct_round_trip,
    ROUND(100 * SUM(ended_outside_dock) / COUNT(*), 1)         AS pct_ended_outside_dock,
    COUNT(DISTINCT start_station_id)                           AS stations_used
FROM fact_trip;

-- ---------------------------------------------------------------------------
-- Daily trend. Drives the overview line chart.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_daily_trips AS
SELECT
    d.date_key,
    d.year,
    d.month_num,
    d.month_name,
    d.weekday_name,
    d.is_weekend,
    d.season,
    COUNT(f.trip_id)                                             AS trips,
    ROUND(AVG(f.duration_min), 1)                                AS avg_duration_min,
    SUM(f.passholder_type IN ('Indego30', 'Indego365'))          AS member_trips,
    SUM(f.passholder_type IN ('Walk-up', 'Day Pass'))            AS casual_trips,
    SUM(f.bike_type = 'electric')                                AS electric_trips
FROM dim_date d
LEFT JOIN fact_trip f ON f.start_date = d.date_key
GROUP BY d.date_key, d.year, d.month_num, d.month_name, d.weekday_name,
         d.is_weekend, d.season;

-- ---------------------------------------------------------------------------
-- Hour by weekday. This is the heatmap, and the core of the time-pattern story.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_hourly_demand AS
SELECT
    d.weekday_num,
    d.weekday_name,
    d.is_weekend,
    f.start_hour,
    COUNT(*)                                                     AS trips,
    ROUND(COUNT(*) / COUNT(DISTINCT f.start_date), 1)            AS avg_trips_per_day,
    ROUND(AVG(f.duration_min), 1)                                AS avg_duration_min,
    ROUND(100 * SUM(f.passholder_type IN ('Walk-up', 'Day Pass')) / COUNT(*), 1)
                                                                 AS pct_casual
FROM fact_trip f
JOIN dim_date d ON d.date_key = f.start_date
GROUP BY d.weekday_num, d.weekday_name, d.is_weekend, f.start_hour;

-- ---------------------------------------------------------------------------
-- Station totals. Feeds the map.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_station_summary AS
SELECT
    s.station_id,
    s.station_name,
    s.address,
    s.latitude,
    s.longitude,
    s.status,
    s.station_type,
    s.capacity,
    s.go_live_date,
    s.station_age,
    COALESCE(dep.trips, 0)                                       AS departures,
    COALESCE(arr.trips, 0)                                       AS arrivals,
    COALESCE(dep.trips, 0) + COALESCE(arr.trips, 0)              AS total_activity,
    COALESCE(arr.trips, 0) - COALESCE(dep.trips, 0)              AS net_flow,
    ROUND(
        (COALESCE(dep.trips, 0) + COALESCE(arr.trips, 0)) / NULLIF(s.capacity, 0), 1
    )                                                            AS activity_per_dock
FROM dim_station s
LEFT JOIN (
    SELECT start_station_id AS station_id, COUNT(*) AS trips
    FROM fact_trip GROUP BY start_station_id
) dep ON dep.station_id = s.station_id
LEFT JOIN (
    SELECT end_station_id AS station_id, COUNT(*) AS trips
    FROM fact_trip GROUP BY end_station_id
) arr ON arr.station_id = s.station_id
WHERE s.is_virtual = 0;

-- ---------------------------------------------------------------------------
-- The imbalance view, and the reason this project exists.
--
-- For each station and hour of the day: how many bikes leave, how many arrive,
-- and the gap between them. A station with a big negative net flow at 8am is
-- running dry every weekday morning; a big positive one is filling up and
-- turning riders away. Expressed against capacity so a 15-dock station and a
-- 40-dock station can be compared honestly.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_station_hourly_flow AS
SELECT
    s.station_id,
    s.station_name,
    s.latitude,
    s.longitude,
    s.capacity,
    s.station_age,
    h.start_hour,
    h.is_weekend,
    h.departures,
    h.arrivals,
    h.arrivals - h.departures                                    AS net_flow,
    ROUND((h.arrivals - h.departures) / h.days, 2)               AS net_flow_per_day,
    ROUND(100 * (h.arrivals - h.departures) / h.days / NULLIF(s.capacity, 0), 1)
                                                                 AS net_flow_pct_capacity
FROM dim_station s
JOIN (
    SELECT station_id, start_hour, is_weekend,
           SUM(departures) AS departures,
           SUM(arrivals)   AS arrivals,
           COUNT(DISTINCT start_date) AS days
    FROM (
        SELECT f.start_station_id AS station_id, f.start_hour, d.is_weekend,
               f.start_date, 1 AS departures, 0 AS arrivals
        FROM fact_trip f JOIN dim_date d ON d.date_key = f.start_date
        UNION ALL
        SELECT f.end_station_id, f.start_hour, d.is_weekend,
               f.start_date, 0, 1
        FROM fact_trip f JOIN dim_date d ON d.date_key = f.start_date
        WHERE f.end_station_id IS NOT NULL
    ) moves
    GROUP BY station_id, start_hour, is_weekend
) h ON h.station_id = s.station_id
WHERE s.is_virtual = 0;

-- ---------------------------------------------------------------------------
-- Where people actually ride between. Pairs only, virtual station excluded.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_od_flows AS
SELECT
    f.start_station_id,
    o.station_name                                               AS origin,
    o.latitude                                                   AS origin_lat,
    o.longitude                                                  AS origin_lon,
    f.end_station_id,
    dst.station_name                                             AS destination,
    dst.latitude                                                 AS dest_lat,
    dst.longitude                                                AS dest_lon,
    COUNT(*)                                                     AS trips,
    ROUND(AVG(f.duration_min), 1)                                AS avg_duration_min,
    SUM(CASE WHEN d.is_weekend = 0 THEN 1 ELSE 0 END)            AS weekday_trips,
    SUM(CASE WHEN d.is_weekend = 1 THEN 1 ELSE 0 END)            AS weekend_trips
FROM fact_trip f
JOIN dim_date d    ON d.date_key = f.start_date
JOIN dim_station o ON o.station_id = f.start_station_id
JOIN dim_station dst ON dst.station_id = f.end_station_id
WHERE f.is_round_trip = 0
  AND o.is_virtual = 0
  AND dst.is_virtual = 0
GROUP BY f.start_station_id, o.station_name, o.latitude, o.longitude,
         f.end_station_id, dst.station_name, dst.latitude, dst.longitude
HAVING COUNT(*) >= 50;

-- ---------------------------------------------------------------------------
-- Does the expansion pay off? Trips per station per day by how old the
-- station is.
--
-- The important bit: a station that opened in June 2026 was only open for part
-- of the study window, so dividing its trips by 365 would make it look far
-- worse than it is. Each station is credited only for the days it was actually
-- open, which is the difference between a fair comparison and a misleading one.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_expansion_cohort AS
SELECT
    station_age,
    COUNT(*)                                                     AS stations,
    SUM(trips)                                                   AS trips,
    ROUND(SUM(trips) / COUNT(*))                                 AS trips_per_station,
    ROUND(SUM(trips) / SUM(days_open), 1)                        AS trips_per_station_per_day,
    ROUND(AVG(days_open))                                        AS avg_days_open,
    ROUND(AVG(capacity), 1)                                      AS avg_capacity
FROM (
    SELECT
        s.station_id,
        s.station_age,
        s.capacity,
        COALESCE(dep.trips, 0) AS trips,
        DATEDIFF('2026-09-30',
                 GREATEST(COALESCE(s.go_live_date, '2025-10-01'), '2025-10-01')
        ) + 1 AS days_open
    FROM dim_station s
    LEFT JOIN (
        SELECT start_station_id AS station_id, COUNT(*) AS trips
        FROM fact_trip GROUP BY start_station_id
    ) dep ON dep.station_id = s.station_id
    WHERE s.is_virtual = 0
      AND s.status = 'Active'
      AND s.station_age IS NOT NULL
) x
GROUP BY station_age;

-- ---------------------------------------------------------------------------
-- Who rides, on what, and how that shifts through the year.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_rider_mix AS
SELECT
    d.year,
    d.month_num,
    d.month_name,
    d.season,
    f.passholder_type,
    f.bike_type,
    COUNT(*)                                                     AS trips,
    ROUND(AVG(f.duration_min), 1)                                AS avg_duration_min
FROM fact_trip f
JOIN dim_date d ON d.date_key = f.start_date
GROUP BY d.year, d.month_num, d.month_name, d.season,
         f.passholder_type, f.bike_type;

-- ---------------------------------------------------------------------------
-- Trip length distribution.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_duration_buckets AS
SELECT
    CASE
        WHEN duration_min < 5  THEN '00-05 min'
        WHEN duration_min < 10 THEN '05-10 min'
        WHEN duration_min < 15 THEN '10-15 min'
        WHEN duration_min < 20 THEN '15-20 min'
        WHEN duration_min < 30 THEN '20-30 min'
        WHEN duration_min < 60 THEN '30-60 min'
        ELSE '60+ min'
    END                                                          AS duration_bucket,
    passholder_type,
    bike_type,
    COUNT(*)                                                     AS trips
FROM fact_trip
GROUP BY duration_bucket, passholder_type, bike_type;
