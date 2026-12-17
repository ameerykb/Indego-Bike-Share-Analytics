-- Indego publishes a new station_id when a station is rebuilt or moved, and keeps
-- the retired record under the same name. 35 names appeared twice: one active
-- record with a dock count, one retired record with none.
--
-- Anything that groups by station name merged the two. Where the retired record
-- had no capacity, percentage-of-capacity measures divided by a blank and came
-- back empty, so those stations silently vanished from ranked tables. Five of the
-- pairs had real trips under both ids, so their totals were split in half.
--
-- This collapses each name onto its active record: trips move across, the retired
-- record goes. Trip count is unchanged - nothing is dropped, only re-pointed.

USE indego;

DROP TABLE IF EXISTS station_target;
DROP TABLE IF EXISTS station_remap;

-- For each repeated name, keep the record that has a dock count. If both have one,
-- keep the one that opened most recently.
CREATE TABLE station_target AS
SELECT station_name,
       CAST(SUBSTRING_INDEX(
            GROUP_CONCAT(station_id ORDER BY (capacity IS NOT NULL) DESC, go_live_date DESC),
            ',', 1) AS UNSIGNED) AS new_id
FROM dim_station
WHERE station_name IS NOT NULL AND station_name <> ''
GROUP BY station_name
HAVING COUNT(*) > 1;

CREATE TABLE station_remap AS
SELECT d.station_id AS old_id, t.new_id
FROM dim_station d
JOIN station_target t ON d.station_name = t.station_name
WHERE d.station_id <> t.new_id;

-- Move the trips onto the surviving record.
UPDATE fact_trip f JOIN station_remap r ON f.start_station_id = r.old_id
   SET f.start_station_id = r.new_id;
UPDATE fact_trip f JOIN station_remap r ON f.end_station_id = r.old_id
   SET f.end_station_id = r.new_id;

-- Drop the retired duplicates.
DELETE d FROM dim_station d JOIN station_remap r ON d.station_id = r.old_id;

-- A handful of records carry no name and no trips at all. Nothing references them.
DELETE FROM dim_station
 WHERE (station_name IS NULL OR station_name = '')
   AND station_id NOT IN (SELECT DISTINCT start_station_id FROM fact_trip)
   AND station_id NOT IN (SELECT DISTINCT end_station_id FROM fact_trip
                           WHERE end_station_id IS NOT NULL);

DROP TABLE station_target;
DROP TABLE station_remap;

-- Should return zero.
SELECT COUNT(*) AS remaining_duplicate_names FROM (
  SELECT station_name FROM dim_station
   WHERE station_name <> '' GROUP BY station_name HAVING COUNT(*) > 1
) x;
