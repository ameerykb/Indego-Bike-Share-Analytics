# Building the Power BI report

Everything the report needs is already in `exports/` as CSV. You are not connecting Power BI
to MySQL and you are not importing the trip table. The whole point of the SQL layer is that
by the time Power BI gets involved, the heavy work is done.

Total size of all twelve files: about 2.2 MB. It will open instantly.

---

## 1. Load the data

**Home → Get Data → Text/CSV**, and bring in these nine files from `exports/`:

| File | Rows | What it is |
|---|---|---|
| `kpi.csv` | 1 | the headline numbers |
| `daily_trips.csv` | 365 | one row per day |
| `hourly_demand.csv` | 168 | day of week × hour |
| `station_summary.csv` | 393 | one row per station, with coordinates |
| `station_hourly_flow.csv` | 15,706 | station × hour × weekday/weekend |
| `od_flows.csv` | 7,903 | origin-destination pairs with 50+ trips |
| `expansion_cohort.csv` | 3 | station age groups |
| `duration_buckets.csv` | 70 | trip length distribution |
| `dim_date.csv` | 365 | calendar |

Skip `dim_station.csv`, `rider_mix.csv` and `cleaning_log.csv` unless you want them — the
first duplicates most of `station_summary`, and the other two are reference.

Check the types after loading. Power BI usually gets these right but sometimes does not:

- `date_key` in `daily_trips` and `dim_date` must be **Date**, not Text
- `latitude` and `longitude` must be **Decimal Number**
- `is_weekend` is easier to work with as **Whole Number** (0/1)

## 2. Set up the model

Two relationships, both one-to-many, both single direction:

```
dim_date[date_key]  →  daily_trips[date_key]
station_summary[station_id]  →  station_hourly_flow[station_id]
```

Then mark `dim_date` as a date table: select it, **Table tools → Mark as Date Table**, with
`date_key` as the date column. Without this, Power BI's time intelligence will not work
properly.

`hourly_demand`, `expansion_cohort`, `duration_buckets` and `od_flows` sit on their own, which
is fine. They are already aggregated at the grain their visuals need.

## 3. Measures

A handful is enough. Put them all in one place — right-click `daily_trips` → New measure.

```dax
Total Trips = SUM(daily_trips[trips])

Avg Trips Per Day = AVERAGE(daily_trips[trips])

Avg Duration = AVERAGE(daily_trips[avg_duration_min])

Member Share =
DIVIDE(SUM(daily_trips[member_trips]), SUM(daily_trips[trips]))

Electric Share =
DIVIDE(SUM(daily_trips[electric_trips]), SUM(daily_trips[trips]))

-- morning imbalance for the map and the imbalance page
AM Net Flow =
CALCULATE(
    SUM(station_hourly_flow[net_flow_per_day]),
    station_hourly_flow[is_weekend] = 0,
    station_hourly_flow[start_hour] >= 7,
    station_hourly_flow[start_hour] <= 9
)

AM Net Flow % Capacity =
DIVIDE([AM Net Flow], SELECTEDVALUE(station_summary[capacity]))
```

Format `Member Share`, `Electric Share` and `AM Net Flow % Capacity` as percentage, one
decimal place.

---

## Page 1 — Overview

The question this page answers: how big is this system and how does it move through the year?

**Across the top**, five card visuals: Total Trips, Avg Trips Per Day, Avg Duration, Electric
Share, and a count of stations from `station_summary`.

**Main chart, a column chart.** Axis `dim_date[month_name]` sorted by `month_num`, values
`Total Trips`. This is the seasonality chart and it should be the biggest thing on the page —
the 4x summer-to-winter swing is the first thing anyone should see.

> To sort months properly: select `dim_date`, click `month_name`, then **Column tools → Sort by
> column → month_num**. Otherwise Power BI sorts them alphabetically and April comes first.

**Bottom left, a line chart.** Axis `date_key`, values `Total Trips`. Daily detail, showing how
noisy it is day to day.

**Bottom right, a donut or stacked bar** of member versus casual trips.

**Slicer:** a date range slicer on `dim_date[date_key]`, top right.

---

## Page 2 — Time patterns

The question: when do people ride, and is it the same every day?

**The heatmap.** Use a Matrix visual: rows `hourly_demand[weekday_name]`, columns
`start_hour`, values `avg_trips_per_day`. Then **Format → Cell elements → Background color →
On**, and set a gradient from a pale blue to a dark one.

> Sort weekday names using `weekday_num`, the same way as the months, or you get Friday first.

This single visual carries the page. The two weekday bands and the weekend block are visible
immediately.

**Line chart below it.** Axis `start_hour`, values `avg_trips_per_day`, legend `is_weekend`.
Rename the legend values to "Weekday" and "Weekend" — you can do this with a small calculated
column on `hourly_demand`:

```dax
Day Type = IF(hourly_demand[is_weekend] = 1, "Weekend", "Weekday")
```

**Bar chart, bottom corner:** `duration_buckets[duration_bucket]` against trips.

---

## Page 3 — The map

The question: where does the pressure build?

**Map visual** (the standard Map, not ArcGIS, so it works without a sign-in):

- Latitude: `station_summary[latitude]`
- Longitude: `station_summary[longitude]`
- Bubble size: `station_summary[total_activity]`
- Legend: leave empty, and set the bubble colour conditionally instead

For the colour, add a calculated column on `station_summary` so the map can diverge:

```dax
Morning Status =
VAR pct = [AM Net Flow % Capacity]
RETURN
    SWITCH(
        TRUE(),
        pct < -0.15, "Empties",
        pct > 0.15,  "Fills",
        "Balanced"
    )
```

Put `Morning Status` in the Legend field and set the three colours by hand: red for Empties,
blue for Fills, light grey for Balanced.

**Table beside the map**, showing station name, capacity, AM Net Flow and AM Net Flow %
Capacity, sorted ascending. That is your "send the van here" list.

---

## Page 4 — Imbalance and expansion

The question: which stations, and is the growth working?

**Top half, a diverging bar chart.** Power BI does not have one natively, so use a stacked bar
with `station_summary[station_name]` on the axis and `AM Net Flow % Capacity` as the value,
with conditional formatting on the bar colour (negative red, positive blue). Filter to the top
and bottom 8 using a Top N filter, and add a filter for `capacity >= 10` so tiny stations do
not dominate the ranking on noise.

**Bottom left, column chart** from `expansion_cohort`: `station_age` against
`trips_per_station_per_day`, with `stations` shown as a tooltip.

**Bottom right, a table** of the top origin-destination pairs from `od_flows`: origin,
destination, trips, avg duration. Sort by trips descending, show the top 15.

---

## Styling

Keep it plain. The findings are strong enough that decoration only gets in the way.

- One accent colour for everything that is just "a number" (a mid blue works)
- Red and blue only on the imbalance visuals, where the direction actually means something
- No 3D, no gradients on bars, no drop shadows
- Titles that say what the chart shows, not what type of chart it is. "Trips by month" is
  fine. "Column chart of monthly data" is not.
- Put a one-line takeaway as a text box under each chart. This is what makes a report readable
  by someone who was not in the room when you built it.

The HTML dashboard in `dashboard/index.html` is laid out the same way. If you want a reference
for spacing and wording, open it beside Power BI and copy the structure.

---

## When you are done

Export to PDF (**File → Export → Export to PDF**) and keep it in `docs/`. Screenshots of each
page in the README do more for a recruiter than the `.pbix` file ever will, since most people
looking at your repo will not have Power BI installed.
