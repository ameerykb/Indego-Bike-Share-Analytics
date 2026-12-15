-- Clean the staged trips into the fact table, and build the calendar.
--
-- Cleaning rules, and why each one is here:
--
--   1. Trips capped at 1440 minutes. Indego caps trip length at 24 hours, so a
--      trip sitting exactly on the cap is a bike that was never returned
--      properly rather than a ride someone took. Out.
--
--   2. Round trips under 3 minutes. Someone undocked a bike, found something
--      wrong with it, and put it straight back. These are equipment faults,
--      not journeys. Out.
--
--   3. Trips with no usable timestamp. Out.
--
-- Station 3000 is NOT thrown away. It is Indego's "Virtual Station" - the code
-- used when a bike is left outside a dock. Those are real rides that happen to
-- end nowhere mappable, so they stay, flagged, and get excluded only from the
-- station-level analysis where they would make no sense.
--
-- Timestamps: the published files do not agree with each other. Through
-- 2026 Q2 the format is M/D/YYYY H:MM with no seconds; from 2026 Q3 it
-- switches to ISO, 2026-07-01 00:01:08. Both are handled below by checking
-- the shape of the string before parsing it, which is safer than relying on
-- a failed parse returning NULL.

USE indego;

TRUNCATE TABLE fact_trip;
TRUNCATE TABLE cleaning_log;

-- ---------------------------------------------------------------------------
-- Calendar
-- ---------------------------------------------------------------------------
TRUNCATE TABLE dim_date;

INSERT INTO dim_date
WITH RECURSIVE d AS (
    SELECT DATE('2025-10-01') AS dt
    UNION ALL
    SELECT dt + INTERVAL 1 DAY FROM d WHERE dt < '2026-09-30'
)
SELECT
    dt,
    YEAR(dt),
    QUARTER(dt),
    MONTH(dt),
    MONTHNAME(dt),
    DAY(dt),
    WEEKDAY(dt) + 1,
    DAYNAME(dt),
    CASE WHEN WEEKDAY(dt) >= 5 THEN 1 ELSE 0 END,
    CASE
        WHEN MONTH(dt) IN (12, 1, 2)  THEN 'Winter'
        WHEN MONTH(dt) IN (3, 4, 5)   THEN 'Spring'
        WHEN MONTH(dt) IN (6, 7, 8)   THEN 'Summer'
        ELSE 'Autumn'
    END
FROM d;

-- ---------------------------------------------------------------------------
-- Trips
-- ---------------------------------------------------------------------------
INSERT INTO fact_trip (
    trip_id, start_time, end_time, start_date, start_hour, duration_min,
    start_station_id, end_station_id, bike_id, bike_type, passholder_type,
    route_category, is_round_trip, ended_outside_dock
)
SELECT
    trip_id,
    started,
    ended,
    DATE(started),
    HOUR(started),
    duration_min,
    start_station_id,
    end_station_id,
    bike_id,
    bike_type,
    passholder_type,
    route_category,
    CASE WHEN route_category = 'Round Trip' THEN 1 ELSE 0 END,
    CASE WHEN end_station_id = 3000 THEN 1 ELSE 0 END
FROM (
    SELECT
        CAST(trip_id AS UNSIGNED) AS trip_id,
        CASE WHEN start_time LIKE '____-__-__%'
             THEN STR_TO_DATE(start_time, '%Y-%m-%d %H:%i:%s')
             ELSE STR_TO_DATE(start_time, '%c/%e/%Y %k:%i')
        END AS started,
        CASE WHEN end_time LIKE '____-__-__%'
             THEN STR_TO_DATE(end_time, '%Y-%m-%d %H:%i:%s')
             ELSE STR_TO_DATE(end_time, '%c/%e/%Y %k:%i')
        END AS ended,
        CAST(duration AS SIGNED)      AS duration_min,
        CAST(start_station AS SIGNED) AS start_station_id,
        CAST(end_station AS SIGNED)   AS end_station_id,
        NULLIF(bike_id, '')             AS bike_id,
        NULLIF(bike_type, '')           AS bike_type,
        NULLIF(passholder_type, '')     AS passholder_type,
        NULLIF(trip_route_category, '') AS route_category
    FROM stg_trips
) p
WHERE started IS NOT NULL
  AND duration_min < 1440
  AND NOT (route_category = 'Round Trip' AND duration_min < 3);

-- ---------------------------------------------------------------------------
-- Record what the cleaning actually removed
-- ---------------------------------------------------------------------------
INSERT INTO cleaning_log (rule, rows_removed, note)
SELECT 'Trip length at the 24 hour cap',
       COUNT(*),
       'Bikes not returned properly rather than real rides'
FROM stg_trips WHERE CAST(duration AS SIGNED) >= 1440;

INSERT INTO cleaning_log (rule, rows_removed, note)
SELECT 'Round trips under 3 minutes',
       COUNT(*),
       'Undocked and redocked straight away - faulty bike, not a journey'
FROM stg_trips
WHERE trip_route_category = 'Round Trip' AND CAST(duration AS SIGNED) < 3;

INSERT INTO cleaning_log (rule, rows_removed, note)
SELECT 'Unparseable start time',
       COUNT(*),
       'Timestamp matched neither published format'
FROM stg_trips
WHERE (CASE WHEN start_time LIKE '____-__-__%'
            THEN STR_TO_DATE(start_time, '%Y-%m-%d %H:%i:%s')
            ELSE STR_TO_DATE(start_time, '%c/%e/%Y %k:%i')
       END) IS NULL;

-- ---------------------------------------------------------------------------
-- Stations that show up in the trip data but not in the station reference.
-- They get a placeholder row so joins never silently drop trips.
-- ---------------------------------------------------------------------------
INSERT INTO dim_station (station_id, station_name, status, is_virtual, station_age)
SELECT DISTINCT f.start_station_id, CONCAT('Unknown station ', f.start_station_id),
       'Unknown', 0, 'Unknown'
FROM fact_trip f
LEFT JOIN dim_station s ON s.station_id = f.start_station_id
WHERE s.station_id IS NULL;

INSERT INTO dim_station (station_id, station_name, status, is_virtual, station_age)
SELECT DISTINCT f.end_station_id, CONCAT('Unknown station ', f.end_station_id),
       'Unknown', 0, 'Unknown'
FROM fact_trip f
LEFT JOIN dim_station s ON s.station_id = f.end_station_id
WHERE f.end_station_id IS NOT NULL AND s.station_id IS NULL;

SELECT
    (SELECT COUNT(*) FROM stg_trips)  AS raw_rows,
    (SELECT COUNT(*) FROM fact_trip)  AS clean_rows,
    (SELECT SUM(rows_removed) FROM cleaning_log) AS removed;
