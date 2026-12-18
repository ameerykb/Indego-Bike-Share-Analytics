# Indego Bike Share: When and Where Demand Goes Wrong

An analysis of 1.5 million bike share trips in Philadelphia, looking at when people ride,
where the bikes end up, and which stations run out at predictable times of day.

Built with MySQL and Power BI. The full dashboard is in `dashboard/index.html` if you want
to look at the result before reading any of this.

![Dashboard](docs/dashboard-preview.png)

## The question

Bike share systems have an awkward problem. Bikes do not come back on their own. People ride
from where they live to where they work in the morning, and the fleet quietly piles up in one
part of the city while another part runs dry. Operators fix this by driving vans around and
moving bikes, which is expensive, so it helps to know exactly where and when to send them.

That is what this project is about: using a year of Indego trip history to work out which
stations need attention, and at what time of day.

## Data

Four quarters of published Indego trip data, October 2025 through September 2026, plus the
station reference table and the live GBFS feeds for dock counts and addresses.

| | |
|---|---|
| Trips in the raw files | 1,556,107 |
| Trips after cleaning | 1,513,122 |
| Stations | 352 after reconciling duplicates, 331 with activity in the period |
| Period | 1 Oct 2025 to 30 Sep 2026 |

Sources: [Indego open data](https://www.rideindego.com/about/data/) and the Indego GBFS
endpoints at `gbfs.bcycle.com/bcycle_indego/`.

### What had to be cleaned, and why

Three things get removed, 42,985 rows in total, about 2.8%:

**Round trips under three minutes (41,792 rows).** Someone takes a bike out, notices the
brakes are soft or the tyre is flat, and puts it straight back in the same dock. That is a
maintenance event, not a journey, and leaving them in would inflate every station's departure
count.

**Trips sitting exactly on the 24-hour cap (1,193 rows).** Indego caps recorded trip length at
1440 minutes. A trip at exactly the cap is a bike that was never returned properly.

**Unparseable timestamps (0 rows).** The check is there anyway, because the timestamp format
is not consistent across the files, which is the next problem.

Two things caught me out while loading:

- The published quarterly files **do not use the same timestamp format**. Through 2026 Q2 it
  is `M/D/YYYY H:MM` with no seconds. From 2026 Q3 it switches to ISO, `2026-07-01 00:01:08`.
  The load handles both by checking the shape of the string before parsing it.
- **Line endings are inconsistent too.** Three files are Windows CRLF and one is plain LF.

**Station 3000 is not a real station.** It is named "Virtual Station" and it is the code used
when a bike is parked outside a dock. About 1.6% of trips end there. I kept them, flagged, and
left them out only of the station-level analysis, where mapping them would be meaningless.

### The station table had 35 stations listed twice

This one only surfaced when a station went missing from a ranked table in Power BI.

When Indego rebuilds or moves a station, it issues a new `station_id` and leaves the old
record in the published station table under the same name. Thirty-five names appeared twice:
one active record with a dock count, one retired record with none.

Anything that groups by station name merges the two. Where the retired record had no dock
count, a percentage-of-capacity figure divides by a blank and comes back empty - and Power BI
hides table rows whose measure is empty. So the station did not show up wrong, it simply
vanished from the list, which is the harder kind of error to catch.

Five of the pairs had real trips under both ids, so those stations were reporting roughly half
their actual traffic.

`sql/05_dedupe_stations.sql` collapses each name onto its active record and re-points the
trips: 34 records merged, 35,824 trips moved, nothing dropped. The total trip count is
unchanged. It is worth saying what this corrected - the newest cohort was reading 7.1 trips
per station per day when the true figure is 8.1, because its trips were split across the old
and new ids.

## What the data says

### Seasonality dominates everything

| Season | Trips | Average day |
|---|---|---|
| Summer | 534,981 | 5,815 |
| Autumn | 427,544 | 4,698 |
| Spring | 382,498 | 4,158 |
| Winter | 168,099 | 1,868 |

June ran 4 times busier than February. Any plan built on an annual average will be wrong for
most of the year.

### Weekdays and weekends are two different products

Weekdays have the commute shape you would expect, with a morning peak around 8am and a larger
evening one at 5pm. Weekends have no peaks at all, just a slow hump that tops out in the early
afternoon. Weekend trips also run longer, 18.3 minutes against 14.9, and casual riders go from
9.1% of weekday trips to 20.3% at weekends.

Same bikes, same docks, two completely different usage patterns.

### Summer brings a different crowd, not just more of the same one

Casual riders - Walk-up and Day Pass - are 11.9% of trips across the year. That figure hides
how much it moves.

| Season | Casual share |
|---|---|
| Winter | 4.7% |
| Autumn | 10.3% |
| Spring | 11.7% |
| Summer | 15.7% |

Month by month it runs from 4.4% in January to 17.0% in June. The share does not drift
upwards gently either - it jumps in March and again in June, which looks less like existing
riders changing habits and more like a different group arriving.

This matters for how the summer peak is read. The obvious explanation is that regular riders
ride more in good weather, and that is part of it. But the mix changes at the same time, so a
meaningful slice of the summer volume is people who are not around in February. Pricing,
dock planning and bike availability all look different depending on which of those you think
you are serving.

### The morning rush pulls bikes in one direction

This is the finding worth acting on. Between 7 and 9am on weekdays, 86 stations lose more than
15% of their docks' worth of bikes, and 50 gain more than that.

Rankings below only include stations with at least 10 docks. Smaller ones swing wildly on a
handful of trips and would otherwise fill the top of the list without meaning much.

Worst drains, as a share of each station's capacity:

| Station | Docks | Net bikes, 7-9am | % of capacity |
|---|---|---|---|
| 22nd & Federal | 17 | -7.5 | -44% |
| 18th & Washington, Chew Playground | 21 | -8.9 | -42% |
| 7th & Fitzwater | 17 | -7.0 | -41% |

Worst fills:

| Station | Docks | Net bikes, 7-9am | % of capacity |
|---|---|---|---|
| The Children's Hospital of Philadelphia | 28 | +16.4 | +59% |
| 18th & JFK Curbside | 23 | +13.4 | +58% |
| 36th & Sansom | 17 | +8.9 | +53% |

Put those on a map and the pattern is obvious. The stations that empty are residential, in
South and West Philadelphia. The stations that fill are the hospital, the university and the
office blocks around JFK Boulevard. It is one directional flow, repeating every working day.

That makes it a solvable problem. These are not random outages, they are a schedule.

### The expansion has not caught up yet

Indego has been growing fast, with 41 new stations in each of 2025 and 2026, and 67 in 2023.

| Cohort | Stations | Trips per station per day |
|---|---|---|
| Established (2022 and earlier) | 165 | 16.7 |
| Recent (2023-24) | 78 | 11.3 |
| New (2025-26) | 79 | 8.1 |

A station opened in the last two years does about half the work of one from the
original core. Each station is credited only for the days it was actually open, so this is not
a case of new stations being penalised for existing for half the year.

Some of that gap is normal. New stations take time to be found, and they are further out where
there are fewer people. But it is worth watching, and no station opened in the last two years
appears anywhere near the top of the busiest list.

### Smaller things worth noting

- **72% of trips are on e-bikes**, and the share rises in winter. When it is cold, people pay
  for the assist.
- **68% of trips finish inside 15 minutes.** This is transport, not recreation.
- **88% of trips come from pass holders**, which confirms the commuter reading.
- The busiest route in the system is **University City Station to 23rd & South**, 1,338 trips
  in the year, averaging 7 minutes. Most of the top routes connect the universities to the
  neighbourhoods just south of Center City.

## What I would recommend

**Run morning rebalancing as a fixed route, not a reactive one.** The same residential stations
drain at the same time every weekday. A van leaving around 6am, working South Philadelphia and
clearing toward Center City and University City, would deal with most of it before it happens.

**Size the operation by season, not by average.** Winter runs at a third of summer. Staffing
for the average means being overstretched in June and idle in February.

**Give the new stations a year before judging them, but track them separately.** Mixing them
into system-wide averages hides both their weakness and any improvement.

## The Power BI report

`indego_dashboard.pbix` is the report. It reads the CSVs in `exports/` in import mode, so it
opens without a database connection. Four pages, each with a header band so they read as one
document rather than four loose pages.

**Overview** — the headline numbers, trips by month, and trips by day.

![Overview](docs/01-overview.png)

**Time patterns** — a weekday-by-hour heatmap and the hour-of-day curve split by weekday
against weekend. The two commuter peaks show up as dark columns at 8am and 5pm from Monday
to Friday, and vanish at the weekend.

The other half of the page is about who is riding rather than when. A donut gives the annual
split by pass type, and an area chart tracks the casual share month by month. Read together
they say that casual riders are a small minority over the year and a large one in June.

![Time patterns](docs/02-time-patterns.png)

**Where the bikes are** — every station on a map, coloured by when it opened, beside two
tables: the stations that lose the most bikes between 7 and 9am, and the ones that gain the
most. Both are filtered to stations with at least 10 docks, because a three-dock station
swings wildly on one or two trips and would otherwise fill the top of the list.

The two tables together are the point of the page. One is where a rebalancing van collects,
the other is where it drops off.

![Where the bikes are](docs/03-map-and-imbalance.png)

**Expansion and routes** — how much work each station cohort does per day, the spread of trip
lengths, and the busiest origin-destination pairs.

![Expansion and routes](docs/04-expansion-and-routes.png)

A few notes on the model, since they are the parts that are easy to get wrong:

- Average duration is a trips-weighted average (`SUMX` over trips x average, divided by total
  trips), not an average of the per-group averages. The naive version reads 15.9 minutes
  instead of 16.1.
- `dim_date` is marked as a date table so the time intelligence behaves.
- Month names sort by month number rather than alphabetically.
- `Day Type` is a calculated column turning the 0/1 weekend flag into readable labels.
- The morning imbalance column uses a diverging background - coral where stations empty out,
  forest green where they fill up, white at zero.
- The cohort chart is a dot plot, not bars. Three bars for three numbers is a lot of ink for
  very little, and the dots make the drop from 16.7 to 8.1 easier to read.
- `Casual share` divides casual trips by total trips rather than averaging the daily shares,
  so a quiet January day does not count for as much as a busy July one.
- The seasonal chart is an area chart with the axis pinned to zero. Left to itself Power BI
  starts the axis near 4% and the summer rise looks about three times larger than it is.

Colours and fonts come from `powerbi/indego_theme.json` - a warm editorial palette with
forest green as the primary data colour, mustard gold and coral for contrast, and muted
lavender for the newest stations. Load it with **View -> Themes -> Browse for themes** if you
open the report on another machine and it looks unstyled.

## How it is built

```
sql/01_schema.sql          database and tables
sql/02_load_raw.sql        load the CSVs into staging
sql/03_clean_transform.sql clean into the fact table, build the calendar
sql/04_analysis_views.sql  the analysis views Power BI reads
sql/05_dedupe_stations.sql collapse duplicate station records onto one id

scripts/build_stations_master.py  merge station table + GBFS feeds
scripts/export_for_powerbi.py     write every view to exports/*.csv
scripts/build_dashboard_data.py   pull the dashboard figures out of MySQL
scripts/build_dashboard.py        build the standalone HTML dashboard
scripts/verify_numbers.py         recompute the headlines in pandas and compare
run_all.sh                        do all of the above in order

exports/                   Power BI-ready CSVs
dashboard/index.html       standalone dashboard, opens in any browser
powerbi/indego_theme.json  colours and fonts for the Power BI report
indego_dashboard.pbix      the Power BI report
docs/powerbi_build_guide.md  how the Power BI report is put together
```

The design decision worth explaining: **Power BI never sees the trip table.** All 1.5 million
rows stay in MySQL, and the report reads summary views that are a few thousand rows at most.
The largest export is 1.3 MB. That is what makes the report open quickly on an ordinary laptop
instead of grinding through a refresh every time a slicer moves.

### Running it yourself

You need MySQL 8 or MariaDB 10.3+, and Python with `pandas` and `pymysql`.

Put the four quarterly trip CSVs in `data/raw/` named
`indego-trips-2025-q4.csv` through `indego-trips-2026-q3.csv`, then:

```bash
mysql -u root -p < sql/01_schema.sql
mysql --local-infile=1 -u root -p indego < sql/02_load_raw.sql
mysql -u root -p indego < sql/03_clean_transform.sql
mysql -u root -p indego < sql/04_analysis_views.sql

python scripts/export_for_powerbi.py
python scripts/build_dashboard_data.py
python scripts/build_dashboard.py
```

Or just `./run_all.sh`, which does the lot and finishes by running the checks.

`scripts/verify_numbers.py` recomputes the headline figures from the raw CSVs in pandas and
compares them against the SQL exports. Two engines, same cleaning rules. If they disagree, the
SQL is wrong somewhere.

The raw trip files are not in the repo, they are about 210 MB. The station reference is, since
it is small and takes two live API calls to rebuild.

## Caveats

- **Net flow is inferred, not observed.** The trip data says bikes left and arrived; it does
  not say whether a station actually hit zero. A station could drain and be refilled by the
  operator within the same hour and look fine here. Without historical dock status there is no
  way to tell, so treat the imbalance figures as "where pressure builds", not "where riders
  were turned away".
- **Dock counts are a current snapshot**, taken from the live feed, applied to a year of
  history. Stations that were resized during the year will be slightly off.
- **No weather data.** Temperature and rain clearly drive a lot of the daily variation and
  joining hourly weather would sharpen the seasonality section considerably. It is the obvious
  next step.
- **Inactive stations.** 63 stations in the reference are marked inactive but still appear in
  earlier trip history. They are kept and flagged rather than deleted.

## Data licence

Indego trip data is published by the City of Philadelphia and Bicycle Transit Systems under
the [City of Philadelphia terms of use](https://metadata.phila.gov/#help/help-faqs/what-are-the-terms-of-use/).
