-- explain.sql: EXPLAIN ANALYZE before and after indexes for the 2 key queries (D3)
-- Run after schema.sql and seed.sql:  psql -f explain.sql
-- Q1 is the hottest query (live bed search, must answer in under 200 ms).
-- Q3 is the main revenue report.
-- Each query is run once without output first, so the data is in memory and
-- the timing is fair ("warm"). Read the "Execution Time" line at the bottom of each plan.
--
-- This file only creates and drops its own objects: the temporary table
-- booking_noindex and the index payment_paid_at_idx.

SET max_parallel_workers_per_gather = 0;   -- same plan shape every run, easier to compare

-- =====================================================================
-- Q1  free beds in hostel 1 for 10 to 14 July 2026
-- =====================================================================
-- BEFORE: a copy of booking with NO index at all (no EXCLUDE index either).
CREATE TEMP TABLE booking_noindex AS SELECT * FROM booking;
ANALYZE booking_noindex;

\o /dev/null
SELECT count(*) FROM bed b JOIN room r ON r.room_id = b.room_id
WHERE r.hostel_id = 1 AND NOT EXISTS (SELECT 1 FROM booking_noindex k WHERE k.bed_id = b.bed_id
      AND k.status <> 'cancelled' AND k.stay && daterange('2026-07-10', '2026-07-14'));
\o

\echo
\echo '##### Q1 BEFORE: booking without any index #####'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT r.room_number, r.room_type, b.label, b.bed_id
FROM bed b JOIN room r ON r.room_id = b.room_id
WHERE r.hostel_id = 1
  AND NOT EXISTS (SELECT 1 FROM booking_noindex k WHERE k.bed_id = b.bed_id
                  AND k.status <> 'cancelled'
                  AND k.stay && daterange('2026-07-10', '2026-07-14'));

-- AFTER: the real booking table. Its EXCLUDE constraint already built the GiST index.
\o /dev/null
SELECT count(*) FROM bed b JOIN room r ON r.room_id = b.room_id
WHERE r.hostel_id = 1 AND NOT EXISTS (SELECT 1 FROM booking k WHERE k.bed_id = b.bed_id
      AND k.status <> 'cancelled' AND k.stay && daterange('2026-07-10', '2026-07-14'));
\o

\echo
\echo '##### Q1 AFTER: real booking table (index booking_bed_id_stay_excl) #####'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT r.room_number, r.room_type, b.label, b.bed_id
FROM bed b JOIN room r ON r.room_id = b.room_id
WHERE r.hostel_id = 1
  AND NOT EXISTS (SELECT 1 FROM booking k WHERE k.bed_id = b.bed_id
                  AND k.status <> 'cancelled'
                  AND k.stay && daterange('2026-07-10', '2026-07-14'));

DROP TABLE booking_noindex;

-- =====================================================================
-- Q3  revenue in USD per country, for one month (June 2026)
-- =====================================================================
-- The full-year Q3 reads every payment, so no index can help it (a full scan is
-- the right plan). Managers also ask for one period, so we measure that version.
DROP INDEX IF EXISTS payment_paid_at_idx;
ANALYZE payment;

\o /dev/null
SELECT count(*) FROM payment p JOIN booking k ON k.booking_id = p.booking_id
WHERE p.paid_at >= '2026-06-01' AND p.paid_at < '2026-07-01';
\o

\echo
\echo '##### Q3 (June 2026) BEFORE: no index on payment.paid_at #####'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT c.name AS country, count(*) AS payments, round(sum(p.amount_usd), 2) AS revenue_usd
FROM payment p
JOIN booking k ON k.booking_id = p.booking_id
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id
JOIN hostel h ON h.hostel_id = r.hostel_id
JOIN country c ON c.country_id = h.country_id
WHERE p.paid_at >= '2026-06-01' AND p.paid_at < '2026-07-01'
GROUP BY c.name;

CREATE INDEX payment_paid_at_idx ON payment (paid_at);
ANALYZE payment;

\o /dev/null
SELECT count(*) FROM payment p JOIN booking k ON k.booking_id = p.booking_id
WHERE p.paid_at >= '2026-06-01' AND p.paid_at < '2026-07-01';
\o

\echo
\echo '##### Q3 (June 2026) AFTER: index payment_paid_at_idx #####'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT c.name AS country, count(*) AS payments, round(sum(p.amount_usd), 2) AS revenue_usd
FROM payment p
JOIN booking k ON k.booking_id = p.booking_id
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id
JOIN hostel h ON h.hostel_id = r.hostel_id
JOIN country c ON c.country_id = h.country_id
WHERE p.paid_at >= '2026-06-01' AND p.paid_at < '2026-07-01'
GROUP BY c.name;

-- The index is left in place (same as in indexes.sql).
