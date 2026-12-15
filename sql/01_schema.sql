-- Indego bike share analytics - database and tables
-- Run this first. Everything else assumes these tables exist.

DROP DATABASE IF EXISTS indego;
CREATE DATABASE indego CHARACTER SET utf8mb4;
USE indego;

-- Raw landing table. Everything comes in as text so a bad value in one row
-- can't blow up the whole load. Cleaning happens in script 03.
CREATE TABLE stg_trips (
    trip_id              VARCHAR(32),
    duration             VARCHAR(32),
    start_time           VARCHAR(32),
    end_time             VARCHAR(32),
    start_station        VARCHAR(32),
    start_lat            VARCHAR(32),
    start_lon            VARCHAR(32),
    end_station          VARCHAR(32),
    end_lat              VARCHAR(32),
    end_lon              VARCHAR(32),
    bike_id              VARCHAR(32),
    plan_duration        VARCHAR(32),
    trip_route_category  VARCHAR(32),
    passholder_type      VARCHAR(32),
    bike_type            VARCHAR(32)
) ENGINE=InnoDB;

-- Station reference, built from the published station table plus the live
-- GBFS feeds (addresses, hardware type, dock counts).
CREATE TABLE dim_station (
    station_id      INT PRIMARY KEY,
    station_name    VARCHAR(120),
    go_live_date    DATE,
    status          VARCHAR(16),
    address         VARCHAR(160),
    latitude        DECIMAL(9,6),
    longitude       DECIMAL(9,6),
    station_type    VARCHAR(40),
    capacity        INT,
    is_virtual      TINYINT(1) NOT NULL DEFAULT 0,
    station_age     VARCHAR(16)
) ENGINE=InnoDB;

-- Calendar table. Saves writing date maths into every query and gives Power BI
-- something clean to build its time slicers on.
CREATE TABLE dim_date (
    date_key        DATE PRIMARY KEY,
    year            SMALLINT,
    quarter         TINYINT,
    month_num       TINYINT,
    month_name      VARCHAR(12),
    day_of_month    TINYINT,
    weekday_num     TINYINT,      -- 1 = Monday ... 7 = Sunday
    weekday_name    VARCHAR(12),
    is_weekend      TINYINT(1),
    season          VARCHAR(10)
) ENGINE=InnoDB;

-- The cleaned fact table. One row per usable trip.
CREATE TABLE fact_trip (
    trip_id             BIGINT PRIMARY KEY,
    start_time          DATETIME NOT NULL,
    end_time            DATETIME,
    start_date          DATE NOT NULL,
    start_hour          TINYINT NOT NULL,
    duration_min        SMALLINT NOT NULL,
    start_station_id    INT NOT NULL,
    end_station_id      INT,
    bike_id             VARCHAR(32),
    bike_type           VARCHAR(16),
    passholder_type     VARCHAR(24),
    route_category      VARCHAR(16),
    is_round_trip       TINYINT(1) NOT NULL DEFAULT 0,
    ended_outside_dock  TINYINT(1) NOT NULL DEFAULT 0,
    KEY idx_start_date (start_date),
    KEY idx_start_station (start_station_id),
    KEY idx_end_station (end_station_id),
    KEY idx_hour (start_hour)
) ENGINE=InnoDB;

-- Rows thrown out during cleaning, kept so the numbers in the README can be
-- backed up rather than asserted.
CREATE TABLE cleaning_log (
    rule            VARCHAR(80) PRIMARY KEY,
    rows_removed    INT,
    note            VARCHAR(255)
) ENGINE=InnoDB;
