# data/: the fake NomadStay data as CSV files

One CSV file per table, with a header row. This is the same data that `sql/seed.sql` makes
(it uses a fixed random seed, so it is the same on every computer). Open the files in Excel,
DBeaver or any text editor to look at the data without running anything.

**All of it is made up.** Guests are `Guest 00001` and so on, with emails at `example.com`. There are no real people.
Prices, exchange rates, channel mix and cancel rates are internal assumptions, not real business data.

| File | Rows | What it holds |
|---|---:|---|
| `country.csv` | 4 | Thailand, Vietnam, Indonesia, Malaysia and their currency |
| `channel.csv` | 3 | website, partner, walk-in |
| `exchange_rate.csv` | 1,828 | one rate to USD per currency per day, 1 Nov 2025 to 31 Jan 2027 |
| `hostel.csv` | 20 | 5 hostels in each country |
| `room.csv` | 200 | 10 rooms per hostel: 8 dorms and 2 private rooms |
| `bed.csv` | 1,960 | 12 beds in each dorm, 1 bed row for each private room |
| `guest.csv` | 40,000 | made-up guests |
| `price.csv` | 840 | price per night by hostel, room type, weekday and season (local currency) |
| `booking.csv` | 118,547 | stays in 2026, about 11% cancelled. `stay` is a daterange: `[check-in,check-out)` |
| `payment.csv` | 100,320 | one payment for about 95% of the confirmed bookings, in any of the four currencies |

About 22 MB in total. The biggest files are `booking.csv` (11 MB) and `payment.csv` (10 MB).

## Things to know when you read the files

- Times are in UTC. `stay` is written like `"[2026-01-01,2026-01-03)"`: the check-in night is included, the check-out day is not.
- `payment.csv` has `amount_usd` and `amount_hostel`. In the database these two columns are calculated by Postgres from the amount and the rates, so they are in the file only for reading.
- `price_paid` and `amount` are in the currency written next to them (the hostel currency for `price_paid`).

## Load the files into a database

The database must have the tables (`sql/schema.sql`) and be empty. Do not use this on a database that was loaded with `sql/seed.sql`.

```bash
createdb nomadstay
psql -d nomadstay -v ON_ERROR_STOP=1 -f sql/schema.sql     # run from the root of the repository
cd data                                                    # load_data.sql reads the CSV files from the current folder
psql -d nomadstay -v ON_ERROR_STOP=1 -f load_data.sql
```

`load_data.sql` loads the tables in foreign key order, lets Postgres calculate the two payment columns again and checks them
against the file, and moves the id counters past the highest id. We loaded the files into a fresh database and compared every
table with the original: all 10 tables are identical.

## Make the files again

`export_data.sh` writes these files from a loaded database (you do not need it to use them):

```bash
PGHOST=localhost PGPORT=5433 PGUSER=postgres PGDATABASE=nomadstay ./export_data.sh
```
