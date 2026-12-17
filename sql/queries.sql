-- queries.sql: the 8 questions (D3)
-- Run after schema.sql and seed.sql:  psql -f queries.sql
-- Every question has a second, different query ("check") that must agree.
-- Choices to explain in the defence:
--   * "Sold" and "stayed" count confirmed bookings only. Cancelled ones are ignored,
--     except in Q6, where they are the point.
--   * Revenue is money received: the sum of payment.amount_usd (no refunds modelled).
--   * A private room has one bed row for the whole room, so occupancy counts bed rows.

\echo
\echo '=== Q1. Free beds in hostel 1 for 10 to 14 July 2026 (nights 10, 11, 12, 13), all of them ==='
-- A bed is free if it has no confirmed booking whose stay overlaps the range.
-- && is the same overlap test that the EXCLUDE constraint uses.
SELECT r.room_number, r.room_type, b.label, b.bed_id
FROM bed b
JOIN room r ON r.room_id = b.room_id
WHERE r.hostel_id = 1
  AND NOT EXISTS (SELECT 1
                  FROM booking k
                  WHERE k.bed_id = b.bed_id
                    AND k.status <> 'cancelled'
                    AND k.stay && daterange('2026-07-10', '2026-07-14'))
ORDER BY r.room_number, b.label;

\echo '--- Q1 check: free + taken = all beds of the hostel (second query: generate the nights) ---'
WITH beds AS (
    SELECT b.bed_id FROM bed b JOIN room r USING (room_id) WHERE r.hostel_id = 1
), taken AS (
    SELECT DISTINCT k.bed_id
    FROM booking k
    CROSS JOIN LATERAL generate_series(lower(k.stay), upper(k.stay) - 1, interval '1 day') AS night
    WHERE k.bed_id IN (SELECT bed_id FROM beds)
      AND k.status = 'confirmed'
      AND night::date BETWEEN DATE '2026-07-10' AND DATE '2026-07-13'
)
SELECT (SELECT count(*) FROM beds)                               AS all_beds,
       (SELECT count(*) FROM taken)                              AS taken_beds,
       (SELECT count(*) FROM beds) - (SELECT count(*) FROM taken) AS free_beds_by_check;

\echo 'free beds by Q1 (must equal free_beds_by_check):'
SELECT count(*) AS free_beds_q1
FROM bed b JOIN room r ON r.room_id = b.room_id
WHERE r.hostel_id = 1
  AND NOT EXISTS (SELECT 1 FROM booking k
                  WHERE k.bed_id = b.bed_id AND k.status <> 'cancelled'
                    AND k.stay && daterange('2026-07-10', '2026-07-14'));

\echo
\echo '=== Q2. Occupancy rate per hostel per month (2026), all hostels and months ==='
-- occupancy = nights sold / (beds x days in month). The nights of a stay inside
-- a month = length of the overlap (the * operator gives the intersection of two ranges).
WITH months AS (
    SELECT m::date AS month_start,
           daterange(m::date, (m + interval '1 month')::date) AS rng,
           ((m + interval '1 month')::date - m::date) AS days
    FROM generate_series(DATE '2026-01-01', DATE '2026-12-01', interval '1 month') AS m
), bed_count AS (
    SELECT r.hostel_id, count(*) AS beds
    FROM bed b JOIN room r USING (room_id) GROUP BY r.hostel_id
), sold AS (
    SELECT r.hostel_id, m.month_start,
           sum(upper(k.stay * m.rng) - lower(k.stay * m.rng)) AS nights
    FROM booking k
    JOIN bed b ON b.bed_id = k.bed_id
    JOIN room r ON r.room_id = b.room_id
    JOIN months m ON k.stay && m.rng
    WHERE k.status = 'confirmed'
    GROUP BY r.hostel_id, m.month_start
)
SELECT h.name AS hostel, to_char(s.month_start, 'YYYY-MM') AS month,
       s.nights AS nights_sold, bc.beds,
       round(100.0 * s.nights / (bc.beds * m.days), 1) AS occupancy_pct
FROM sold s
JOIN hostel h ON h.hostel_id = s.hostel_id
JOIN bed_count bc ON bc.hostel_id = s.hostel_id
JOIN months m ON m.month_start = s.month_start
ORDER BY h.hostel_id, s.month_start;

\echo '--- Q2 check: hostel 1, March 2026, counted night by night (second query) ---'
SELECT count(*) AS nights_sold_check,
       round(100.0 * count(*) / (98 * 31), 1) AS occupancy_pct_check
FROM booking k
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id
CROSS JOIN LATERAL generate_series(lower(k.stay), upper(k.stay) - 1, interval '1 day') AS night
WHERE r.hostel_id = 1 AND k.status = 'confirmed'
  AND night::date BETWEEN DATE '2026-03-01' AND DATE '2026-03-31';

\echo 'Q2 value for hostel 1, March 2026 (must match):'
WITH rng AS (SELECT daterange('2026-03-01', '2026-04-01') AS r)
SELECT sum(upper(k.stay * rng.r) - lower(k.stay * rng.r)) AS nights_sold_q2,
       round(100.0 * sum(upper(k.stay * rng.r) - lower(k.stay * rng.r)) / (98 * 31), 1) AS occupancy_pct_q2
FROM booking k
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id, rng
WHERE r.hostel_id = 1 AND k.status = 'confirmed' AND k.stay && rng.r;

\echo
\echo '=== Q3. Revenue in USD per country ==='
SELECT c.name AS country, count(*) AS payments, round(sum(p.amount_usd), 2) AS revenue_usd
FROM payment p
JOIN booking k ON k.booking_id = p.booking_id
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id
JOIN hostel h ON h.hostel_id = r.hostel_id
JOIN country c ON c.country_id = h.country_id
GROUP BY c.name
ORDER BY revenue_usd DESC;

\echo '--- Q3 check: total must equal the sum of all payments, and a manual recompute of amount x rate ---'
SELECT (SELECT round(sum(amount_usd), 2) FROM payment)               AS sum_all_payments_usd,
       (SELECT round(sum(round(amount * rate_to_usd, 2)), 2) FROM payment) AS recomputed_usd,
       (SELECT round(sum(round(p.amount * e.rate_to_usd, 2)), 2)
        FROM payment p JOIN exchange_rate e
          ON e.currency_code = p.currency_code AND e.rate_date = p.rate_date) AS recomputed_from_rate_table;

\echo
\echo '=== Q4. Average length of stay (nights, confirmed bookings) ==='
SELECT round(avg(upper(stay) - lower(stay)), 2) AS avg_nights,
       count(*) AS bookings
FROM booking
WHERE status = 'confirmed';

\echo '--- Q4 check: total nights / bookings, nights counted with generate_series ---'
SELECT round(count(*)::numeric / count(DISTINCT k.booking_id), 2) AS avg_nights_check
FROM booking k
CROSS JOIN LATERAL generate_series(lower(k.stay), upper(k.stay) - 1, interval '1 day') AS night
WHERE k.status = 'confirmed';

\echo
\echo '=== Q5. Guests who stayed in 3 or more countries (confirmed bookings), first 10 of the list ==='
-- The full list has 11,510 guests, so only 10 are printed. The two checks below count all of them.
SELECT g.guest_id, g.full_name, count(DISTINCT h.country_id) AS countries
FROM booking k
JOIN guest g ON g.guest_id = k.guest_id
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id
JOIN hostel h ON h.hostel_id = r.hostel_id
WHERE k.status = 'confirmed'
GROUP BY g.guest_id, g.full_name
HAVING count(DISTINCT h.country_id) >= 3
ORDER BY countries DESC, g.guest_id
LIMIT 10;

\echo '--- Q5 check: number of such guests, counted a second way (per guest, array of countries) ---'
SELECT count(*) AS guests_q5
FROM (SELECT k.guest_id
      FROM booking k
      JOIN bed b ON b.bed_id = k.bed_id
      JOIN room r ON r.room_id = b.room_id
      JOIN hostel h ON h.hostel_id = r.hostel_id
      WHERE k.status = 'confirmed'
      GROUP BY k.guest_id
      HAVING count(DISTINCT h.country_id) >= 3) q;

SELECT count(*) AS guests_check
FROM (SELECT guest_id, array_length(array_agg(DISTINCT country_id), 1) AS n
      FROM (SELECT k.guest_id, h.country_id
            FROM booking k
            JOIN bed b ON b.bed_id = k.bed_id
            JOIN room r ON r.room_id = b.room_id
            JOIN hostel h ON h.hostel_id = r.hostel_id
            WHERE k.status = 'confirmed') x
      GROUP BY guest_id) y
WHERE n >= 3;

\echo
\echo '=== Q6. Cancellation rate by booking channel ==='
SELECT c.name AS channel,
       count(*) AS bookings,
       count(*) FILTER (WHERE k.status = 'cancelled') AS cancelled,
       round(100.0 * count(*) FILTER (WHERE k.status = 'cancelled') / count(*), 1) AS cancel_rate_pct
FROM booking k
JOIN channel c ON c.channel_id = k.channel_id
GROUP BY c.name
ORDER BY cancel_rate_pct DESC;

\echo '--- Q6 check: the bookings add up to the table, and the overall rate ---'
SELECT count(*) AS all_bookings,
       count(*) FILTER (WHERE status = 'cancelled') AS all_cancelled,
       round(100.0 * count(*) FILTER (WHERE status = 'cancelled') / count(*), 1) AS overall_rate_pct
FROM booking;

\echo
\echo '=== Q7. Most profitable room type (revenue in USD) ==='
-- "Profit" here means revenue: we have no cost data. Revenue per bed row is shown
-- too, because a private room has one bed row for the whole room.
SELECT r.room_type,
       round(sum(p.amount_usd), 2) AS revenue_usd,
       (SELECT count(*) FROM bed b2 JOIN room r2 USING (room_id) WHERE r2.room_type = r.room_type) AS bed_rows,
       round(sum(p.amount_usd) /
             (SELECT count(*) FROM bed b2 JOIN room r2 USING (room_id) WHERE r2.room_type = r.room_type), 2)
             AS revenue_usd_per_bed_row
FROM payment p
JOIN booking k ON k.booking_id = p.booking_id
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id
GROUP BY r.room_type
ORDER BY revenue_usd DESC;

\echo '--- Q7 check: the two room types add up to the total revenue of Q3 ---'
SELECT round(sum(amount_usd), 2) AS total_revenue_usd FROM payment;

\echo
\echo '=== Q8. Nights sold per day of week (0 = Sunday) ==='
-- One row per night: generate_series from check-in to the day before check-out.
SELECT extract(dow FROM night)::int AS day_of_week,
       to_char(night, 'Dy') AS day_name,
       count(*) AS nights_sold
FROM booking k
CROSS JOIN LATERAL generate_series(lower(k.stay), upper(k.stay) - 1, interval '1 day') AS night
WHERE k.status = 'confirmed'
GROUP BY extract(dow FROM night)::int, to_char(night, 'Dy')
ORDER BY day_of_week;

\echo '--- Q8 check: total nights = sum of (check-out minus check-in) ---'
SELECT sum(upper(stay) - lower(stay)) AS total_nights_check FROM booking WHERE status = 'confirmed';

\echo
\echo '=== DATA CHECKS (should all be 0 problems) ==='
\echo 'overlapping confirmed bookings on one bed (must be 0):'
SELECT count(*) AS overlapping_pairs
FROM booking a
JOIN booking b ON a.bed_id = b.bed_id AND a.booking_id < b.booking_id
WHERE a.status <> 'cancelled' AND b.status <> 'cancelled' AND a.stay && b.stay;

\echo 'payments whose hostel_rate_to_usd is not the rate of the hostel currency (must be 0):'
SELECT count(*) AS wrong_hostel_rate
FROM payment p
JOIN booking k ON k.booking_id = p.booking_id
JOIN bed b ON b.bed_id = k.bed_id
JOIN room r ON r.room_id = b.room_id
JOIN hostel h ON h.hostel_id = r.hostel_id
JOIN country c ON c.country_id = h.country_id
JOIN exchange_rate e ON e.currency_code = c.currency_code AND e.rate_date = p.rate_date
WHERE e.rate_to_usd <> p.hostel_rate_to_usd;

\echo 'payments whose rate_to_usd is not the rate in exchange_rate (must be 0):'
SELECT count(*) AS wrong_paid_rate
FROM payment p
JOIN exchange_rate e ON e.currency_code = p.currency_code AND e.rate_date = p.rate_date
WHERE e.rate_to_usd <> p.rate_to_usd;

\echo 'payments where rate_date is not the UTC day of paid_at (must be 0):'
SELECT count(*) AS wrong_rate_date
FROM payment WHERE rate_date <> (paid_at AT TIME ZONE 'UTC')::date;

\echo 'payments where amount_hostel differs from price_paid by more than 0.1 percent (must be 0):'
-- Not exactly equal: the amount is rounded to cents in the paid currency (for example
-- MYR), which is a few VND when converted back. So the test is relative, not exact.
SELECT count(*) AS unpaid_gap
FROM payment p JOIN booking k ON k.booking_id = p.booking_id
WHERE abs(p.amount_hostel - k.price_paid) > 0.001 * k.price_paid;

\echo 'payments on cancelled bookings (seed makes none; refunds are not modelled):'
SELECT count(*) AS payments_on_cancelled
FROM payment p JOIN booking k ON k.booking_id = p.booking_id
WHERE k.status = 'cancelled';
