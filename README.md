# NomadStay: Basic Database final project (Case 5)

Hostel chain with 20 hostels in Thailand, Vietnam, Indonesia and Malaysia.
Critical write: no bed is booked twice for overlapping nights (a `daterange` column and an `EXCLUDE` constraint).

## Where each deliverable is

| Deliverable | Where |
|---|---|
| D1 Requirements, D2 notes and DBML, D5 ADRs | Google Doc "NomadStay" (not in this folder) |
| D2 `schema.sql` | `schema.sql` |
| D3 data and queries | `seed.sql`, `queries.sql`, `indexes.sql`, `explain.sql` and their `*_output.txt` files |
| D4 critical write | `concurrency_test.sh`, output in `concurrency_test_output.txt` |
| D6 AI log | `AI_log.md` (6 entries. Entries 2 to 6 come from the Claude Code session of 17 Dec. The team should read Entry 1's update note and add its own entries for ADR-001, ADR-002 and the payment design) |
| D7 Slides | not in this folder yet |

## Quick start: the fake database on your own computer, and DBeaver

All data is made up. Pick ONE of the two ways. Both give the same database: 118,547 bookings, 100,320 payments, 40,000 guests.
Both make a new server on **port 5433** that only your computer can reach, with **no password**. They do not touch other Postgres servers you have.

**Way 1: setup script (Mac or Linux, needs Postgres 14 or newer, tested on 17)**

```bash
# Mac:    brew install postgresql@17        Ubuntu: sudo apt install postgresql postgresql-contrib
./setup_local_db.sh            # makes the server and loads schema.sql, seed.sql, indexes.sql (about 20 seconds)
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

**Run the project files on this database** (the data is already loaded, so skip `schema.sql` and `seed.sql`):

```bash
export PGHOST=localhost PGPORT=5433 PGUSER=postgres PGDATABASE=nomadstay
psql -f queries.sql
psql -f explain.sql
./concurrency_test.sh
```

`queries.sql`, `explain.sql` and `concurrency_test.sh` use psql commands (`\echo`, `\o`), so run them with `psql`, not as a script in DBeaver. In DBeaver, open a SQL editor (Ctrl+] or Cmd+]) and paste one query from `queries.sql` at a time, for example Q1, and press Ctrl+Enter or Cmd+Enter.

## How to run from an empty database (Postgres 14 or newer, tested on 17)

Use this if you have your own Postgres server and want to load the files yourself.

```bash
createdb nomadstay
psql -d nomadstay -v ON_ERROR_STOP=1 -f schema.sql
psql -d nomadstay -v ON_ERROR_STOP=1 -f seed.sql      # about 6 seconds, about 118,000 bookings
psql -d nomadstay -f queries.sql                      # Q1 to Q8, each with a check query, then data checks
psql -d nomadstay -f indexes.sql                      # extra indexes
psql -d nomadstay -f explain.sql                      # EXPLAIN ANALYZE before and after (Q1 and Q3)
PGDATABASE=nomadstay ./concurrency_test.sh            # two-session and 20-session test, exit code 0 = pass
```

Use your own `PGHOST`, `PGPORT` and `PGUSER` if needed. Run on a database you can throw away:
`concurrency_test.sh` adds and removes one test bed, and `explain.sql` drops and recreates the index `payment_paid_at_idx`.

## Notes for the team

- All seed data is made up. Guests have IDs, not real names.
- Seed has 1,960 beds (8 dorms x 12 beds + 2 private rooms x 1 bed per hostel). The docs say 2,400. [TO CONFIRM] which one we keep.
- Prices, channel mix, cancel rates and exchange rates in the seed are internal assumptions, not real data.
- `amount_hostel` is not exactly `price_paid` (rounding to cents in the paid currency, about 0.01%), so the check uses 0.1%.
- EXPLAIN results are modest at this size (Q1 11.8 ms to 5.0 ms, Q3 for one month 20.9 ms to 15.8 ms). Both are far below the limits (200 ms and 5 s).
