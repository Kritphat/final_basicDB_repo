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

## How to run (Postgres 14 or newer, tested on 17)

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
