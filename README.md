# NomadStay: Basic Database final project (Case 5)
Team: Arm & North

A chain of 20 hostels in Thailand, Vietnam, Indonesia and Malaysia. Guests book a bed for a range of nights and pay in four currencies.
**Critical write:** no bed is ever booked twice for overlapping nights (a `daterange` column and an `EXCLUDE` constraint).

All data in this repository is made up. Guests have IDs, not real names.

## What is where

```
final_basicDB_repo/
├── README.md                    this file
├── setup_local_db.sh            make the database on your computer (Mac or Linux)
├── docker-compose.yml           make the database with Docker (Mac, Linux, Windows)
│
├── sql/                         all the SQL
│   ├── schema.sql               D2  the 10 tables, keys and constraints (including the EXCLUDE rule)
│   ├── seed.sql                 D3  the generator of the fake data
│   ├── queries.sql              D3  the 8 questions (Q1 to Q8), each with a check query, then data checks
│   ├── indexes.sql              D3  the extra indexes
│   └── explain.sql              D3  EXPLAIN ANALYZE before and after the indexes (Q1 and Q3)
│
├── tests/
│   └── concurrency_test.sh      D4  real two-session and 20-session test of the critical write
│
├── results/                     what the files above printed when we ran them (the evidence)
│   ├── queries_output.txt
│   ├── explain_output.txt
│   └── concurrency_test_output.txt
│
├── data/                        the fake data as CSV files, one per table (see data/README.md)
│
└── docs/
    ├── D1_requirements.md       D1  users, data, the 8 questions, numbers, business rules
    ├── D2_schema_notes.md       D2  normal form, deliberate denormalisation, decisions
    ├── schema.dbml              D2  DBML source for dbdiagram.io
    ├── schema_diagram.png       D2  dbdiagram.io picture of the tables and relations (made from schema.dbml)
    ├── schema_diagram_overview.png  D2  simpler picture: booking in the centre and the EXCLUDE rule
    ├── D5_ADR.md                D5  ADR-1 (double booking) and ADR-2 (Postgres only)
    ├── AI_log.md                D6  our AI log
    └── NomadStay_defence_slides.pdf   D7  slides for the defence
```

## Reading order

1. `docs/`: requirements (D1), schema notes and diagram (D2), the two ADRs (D5).
2. `sql/schema.sql`: the tables. Look for `EXCLUDE USING gist` in `booking`.
3. `sql/queries.sql` and `results/queries_output.txt`: the 8 answers and their checks.
4. `tests/concurrency_test.sh` and `results/concurrency_test_output.txt`: the proof for the critical write.
5. `sql/explain.sql` and `results/explain_output.txt`: the indexes and the timings.
6. `docs/AI_log.md`: how we used AI and what we found wrong.

## Quick start: the fake database on your own computer, and DBeaver

Pick ONE of the two ways. Both give the same database: 118,547 bookings, 100,320 payments, 40,000 guests.
Both make a new server on **port 5433** that only your computer can reach, with **no password**. They do not touch other Postgres servers you have.

**Way 1: setup script (Mac or Linux, needs Postgres 14 or newer, tested on 17)**

```bash
# Mac:    brew install postgresql@17        Ubuntu: sudo apt install postgresql postgresql-contrib
./setup_local_db.sh            # makes the server and loads sql/schema.sql, seed.sql, indexes.sql (about 20 seconds)
./setup_local_db.sh dbeaver    # optional: saves the connection in DBeaver for you
```

Other commands: `status`, `start` (needed after you restart your computer), `stop`, `reset` (loads the database again).
Port 5433 busy? Use another: `NOMAD_PORT=5434 ./setup_local_db.sh`.

**Way 2: Docker (Mac, Linux and Windows)**

```bash
docker compose up -d           # first start takes about 15 seconds
docker compose down            # stop (data is kept)      docker compose down -v   # stop and delete the data
```

**Connect DBeaver by hand** (if you did not use `./setup_local_db.sh dbeaver`):
1. Database > New Database Connection > PostgreSQL > Next.
2. Host `localhost`, Port `5433`, Database `nomadstay`, Username `postgres`, leave Password empty.
3. Click Test Connection. If DBeaver asks to download the PostgreSQL driver, click Download. Then Finish.
4. Open it in the Database Navigator: nomadstay > Schemas > public > Tables.

## Run the project files on this database

The data is already loaded, so skip `schema.sql` and `seed.sql`.

```bash
export PGHOST=localhost PGPORT=5433 PGUSER=postgres PGDATABASE=nomadstay
psql -f sql/queries.sql            # Q1 to Q8 with checks, then data checks
psql -f sql/explain.sql            # EXPLAIN ANALYZE before and after (drops and recreates payment_paid_at_idx)
./tests/concurrency_test.sh        # exit code 0 = all checks pass (adds and removes one test bed)
```

`queries.sql`, `explain.sql` and `concurrency_test.sh` use psql commands (`\echo`, `\o`), so run them with `psql`, not as a script in DBeaver.
In DBeaver, open a SQL editor (Ctrl+] or Cmd+]) and paste one query from `sql/queries.sql` at a time, for example Q1, and press Ctrl+Enter or Cmd+Enter.

## Load the database by hand, from an empty database

Use this if you have your own Postgres server (14 or newer, tested on 17).

```bash
createdb nomadstay
psql -d nomadstay -v ON_ERROR_STOP=1 -f sql/schema.sql
psql -d nomadstay -v ON_ERROR_STOP=1 -f sql/seed.sql      # about 6 seconds, about 118,000 bookings
psql -d nomadstay -f sql/indexes.sql
```

No generator? Load the CSV files instead of `sql/seed.sql`: see `data/README.md`.

## Notes for the team

- Beds: we keep 1,960 (8 dorms x 12 beds + 2 private rooms x 1 bed row per hostel = 98 per hostel). Our first plan said 2,400 (20 x 10 x 12), which assumed 12 beds in every room. A private room is sold as a whole, so it is one bed row.
- Prices, channel mix, cancel rates and exchange rates in the seed are internal assumptions, not real data.
- `amount_hostel` is not exactly `price_paid` (rounding to cents in the paid currency, about 0.01%), so the check uses 0.1%.
- EXPLAIN results are modest at this size (Q1 11.6 ms to 5.0 ms, Q3 for one month 20.7 ms to 15.9 ms). Both are far below the limits (200 ms and 5 s).
- `docs/AI_log.md`: Entry 1 is from the class AI pair block. Entries 2 to 6 come from one Claude Code session.
- `queries.sql` prints all 16 free beds for Q1 and all 240 rows for Q2. Q5 prints the first 10 of 11,510 guests; its two checks count all of them.
- `tests/concurrency_test.sh` may need `chmod +x` after a download. Or run it with `bash tests/concurrency_test.sh`.
