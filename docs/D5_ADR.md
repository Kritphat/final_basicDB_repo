# D5 Architecture Decision Records: NomadStay

## ADR-1: The database refuses overlapping bookings (EXCLUDE constraint)

### Context
The critical write of our case: no bed is ever booked twice for overlapping nights. A guest on the website and a guest at the front desk can both see Bed 4 as free and book at the same moment. We expect about 490 bookings a day (about 0.006 a second on average, a burst of 1 a second; D1 shows how we worked it out), so the rule must be safe under concurrency, not fast.

### Options considered
1. **Check in the app, then insert.** Good: simple. Bad: two sessions can both see the bed as free before either inserts, so both succeed. This does not meet the rule.
2. **Lock the bed row (`SELECT ... FOR UPDATE`), check, then insert.** Good: safe if every code path follows it. Bad: the safety is in the app code, so one forgotten path (for example a staff tool) allows a double booking.
3. **An EXCLUDE constraint on `(bed_id, stay)`.** Good: the database refuses an overlapping stay in every code path, with one statement. Bad: it needs the `btree_gist` add-on, and the app must handle the error.

### Decision
Option 3: `EXCLUDE USING gist (bed_id WITH =, stay WITH &&) WHERE (status <> 'cancelled')`. A stay is one `daterange` with the check-in day included and the check-out day not included, so one guest can leave on the 14th and another arrive on the 14th. Cancelled bookings are kept for reports (Q6) but free the bed. The rule must hold for all code, not only for code we remember to write correctly.

### Consequences
- Easier: no application locking code. The test is short (see `tests/concurrency_test.sh` and `results/concurrency_test_output.txt`: 20 sessions, 1 winner, 19 refused with error 23P01; with the constraint dropped, all 20 get the bed and 192 pairs overlap).
- Harder: the app must catch error 23P01 and show "this bed was just booked". A guest may lose the race and must search again.
- Cost: the GiST index adds a small write cost, not noticeable at 490 inserts a day. It also serves the bed search (Q1).
- Downside: the rule works for one bed per booking. A group booking of several beds needs all beds or none, so it must be one transaction.
- We look again if we add group bookings, or the hosting does not offer `btree_gist`.

## ADR-2: Postgres only, no Redis and no analytics store

### Context
NomadStay has 1,960 beds in 20 hostels: 98 per hostel, from 8 dorms of 12 beds and 2 private rooms of one bed row each. A private room is sold as a whole, so it is one bed row. (Our first plan of 2,400 beds assumed 12 beds in every room.) The booking table grows by about 490 rows a day (about 179,000 a year). This is an internal estimate: 1,960 beds x 75% occupied / 3 nights per stay (see D1). The data will be about 140 MB after one year. The bed search (Q1) is the hottest query: about 5 reads a second at busy times, under 200 ms, and it must be live. Reports Q2 to Q8 run a few times a day, may be 1 hour old, and must finish in under 5 seconds.

### Options considered
1. **Postgres only.** Good: one system to run and back up. The EXCLUDE rule and the booking and payment writes stay in one transaction. Bad: a long report uses the same CPU as the bookings.
2. **Postgres plus Redis as a cache for free beds.** Good: faster reads. Bad: 5 reads a second is already small, so we do not need the speed. A cached answer can show a bed as free after it was booked, which breaks the rule that free beds are live. One more system to run.
3. **Postgres plus DuckDB (or another analytics store) for reports.** Good: reports never slow the bookings. Bad: we must copy the data at least every hour, and reports are only as fresh as the copy. For 179,000 rows a year this adds work with no clear gain.

### Decision
Postgres only (option 1). Our numbers are small. If a report is slow, we first add an index or a materialized view refreshed every hour, which still fits the 1-hour freshness. We confirmed the speed with EXPLAIN ANALYZE on our seed data (`results/explain_output.txt`): Q1 about 5 ms and Q3 for one month about 16 ms, far below 200 ms and 5 s.

### Consequences
- Easier: one system, one backup, one place to check the data. A booking and its payment can be saved in one transaction.
- Harder: a heavy report can slow the bed search. We accept this at the current size. A report can be run outside the evening peak.
- What we run and watch: managed Postgres with point-in-time recovery (we can lose about 5 minutes; not yet checked with a provider). We watch the slowest queries (`pg_stat_statements`) and alert if the bed search takes more than 200 ms or a report takes more than 5 seconds.
- Downside: the database is a single point of failure. In a 10-minute outage about 3 bookings are affected. Online guests phone the reception or message our Facebook page, and walk-in guests are written on paper.
- We look again if the bed search passes 50 reads a second (10 times today), bookings pass 4,900 a day (10 times today), the bed search takes more than 200 ms or a report more than 5 seconds in a test on one year of data, or reports slow the booking inserts above 200 ms.
