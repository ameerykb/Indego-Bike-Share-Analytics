#!/usr/bin/env bash
# Rebuild everything from the raw CSVs.
#
# Run from the project root. The trip files need to be in data/raw/ first -
# they are not in the repo, see the README.
#
#   ./run_all.sh              uses mysql on localhost as root
#   DB_USER=me ./run_all.sh   or set DB_USER / DB_PASS / MYSQL to override

set -euo pipefail

MYSQL="${MYSQL:-mysql}"
DB_USER="${DB_USER:-root}"
DB_PASS="${DB_PASS:-}"

if [ -n "$DB_PASS" ]; then
    AUTH=(-u "$DB_USER" -p"$DB_PASS")
else
    AUTH=(-u "$DB_USER")
fi

for f in data/raw/indego-trips-2025-q4.csv data/raw/indego-trips-2026-q1.csv \
         data/raw/indego-trips-2026-q2.csv data/raw/indego-trips-2026-q3.csv; do
    if [ ! -f "$f" ]; then
        echo "Missing $f - download the quarterly files from rideindego.com/about/data"
        exit 1
    fi
done

echo "1/6  creating schema"
"$MYSQL" "${AUTH[@]}" < sql/01_schema.sql

echo "2/6  loading raw files"
"$MYSQL" --local-infile=1 "${AUTH[@]}" indego < sql/02_load_raw.sql

echo "3/6  cleaning and transforming"
"$MYSQL" "${AUTH[@]}" indego < sql/03_clean_transform.sql

echo "4/6  creating analysis views"
"$MYSQL" "${AUTH[@]}" indego < sql/04_analysis_views.sql

echo "5/6  exporting for Power BI"
python scripts/export_for_powerbi.py

echo "6/6  building the dashboard"
python scripts/build_dashboard_data.py
python scripts/build_dashboard.py

echo
echo "Done. Checking the numbers against the raw files:"
python scripts/verify_numbers.py
