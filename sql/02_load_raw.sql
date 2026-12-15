-- Load the raw files into staging.
--
-- Before running: start the MySQL client with local file loading enabled,
--     mysql --local-infile=1 -u root -p indego < sql/02_load_raw.sql
-- and make sure the server allows it too (local_infile=ON).
--
-- The paths below assume you run this from the project root with the trip
-- CSVs sitting in data/raw/. Change them if your files live elsewhere.
--
-- Note: the published quarterly files are not consistent about line endings -
-- three of the four are Windows CRLF and one is plain LF. Rather than using a
-- different terminator per file, every load reads lines on \n and strips the
-- stray carriage return off the last column.

USE indego;

SET @OLD_UNIQUE = @@unique_checks, @OLD_FK = @@foreign_key_checks;
SET unique_checks = 0, foreign_key_checks = 0;

LOAD DATA LOCAL INFILE 'data/raw/indego-trips-2025-q4.csv'
INTO TABLE stg_trips
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(trip_id, duration, start_time, end_time, start_station, start_lat, start_lon,
 end_station, end_lat, end_lon, bike_id, plan_duration, trip_route_category,
 passholder_type, @bike_type)
SET bike_type = TRIM(TRAILING '\r' FROM @bike_type);

LOAD DATA LOCAL INFILE 'data/raw/indego-trips-2026-q1.csv'
INTO TABLE stg_trips
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(trip_id, duration, start_time, end_time, start_station, start_lat, start_lon,
 end_station, end_lat, end_lon, bike_id, plan_duration, trip_route_category,
 passholder_type, @bike_type)
SET bike_type = TRIM(TRAILING '\r' FROM @bike_type);

LOAD DATA LOCAL INFILE 'data/raw/indego-trips-2026-q2.csv'
INTO TABLE stg_trips
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(trip_id, duration, start_time, end_time, start_station, start_lat, start_lon,
 end_station, end_lat, end_lon, bike_id, plan_duration, trip_route_category,
 passholder_type, @bike_type)
SET bike_type = TRIM(TRAILING '\r' FROM @bike_type);

LOAD DATA LOCAL INFILE 'data/raw/indego-trips-2026-q3.csv'
INTO TABLE stg_trips
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(trip_id, duration, start_time, end_time, start_station, start_lat, start_lon,
 end_station, end_lat, end_lon, bike_id, plan_duration, trip_route_category,
 passholder_type, @bike_type)
SET bike_type = TRIM(TRAILING '\r' FROM @bike_type);

-- Station reference. Empty cells in the CSV become NULL rather than 0,
-- which matters for capacity - an inactive station has no capacity, it
-- does not have zero docks.
LOAD DATA LOCAL INFILE 'data/reference/stations_master.csv'
INTO TABLE dim_station
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(@station_id, @station_name, @go_live_date, @status, @address,
 @lat, @lon, @station_type, @bikes_now, @docks_free_now, @capacity, @is_renting,
 @station_age_unused)
SET
    station_id   = @station_id,
    station_name = NULLIF(@station_name, ''),
    go_live_date = NULLIF(LEFT(@go_live_date, 10), ''),
    status       = NULLIF(@status, ''),
    address      = NULLIF(@address, ''),
    latitude     = NULLIF(@lat, ''),
    longitude    = NULLIF(@lon, ''),
    station_type = NULLIF(@station_type, ''),
    capacity     = NULLIF(@capacity, ''),
    is_virtual   = CASE WHEN @station_id = 3000 THEN 1 ELSE 0 END,
    -- the cohort is recomputed here rather than trusted from the CSV, so the
    -- database is right even if the file was built by an older script
    station_age  = CASE
                       WHEN @go_live_date = '' THEN NULL
                       WHEN LEFT(@go_live_date, 4) IN ('2025', '2026') THEN 'New'
                       WHEN LEFT(@go_live_date, 4) IN ('2023', '2024') THEN 'Recent'
                       ELSE 'Established'
                   END;

SET unique_checks = @OLD_UNIQUE, foreign_key_checks = @OLD_FK;

SELECT 'stg_trips'   AS table_name, COUNT(*) AS rows_loaded FROM stg_trips
UNION ALL
SELECT 'dim_station', COUNT(*) FROM dim_station;
