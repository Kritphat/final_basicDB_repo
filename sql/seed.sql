-- seed.sql: NomadStay test data (D3)
-- Run after schema.sql, on an empty database:  psql -f seed.sql
-- All data is made up. Guests have IDs, not real names (PDPA).
-- The random numbers use a fixed seed, so every run gives the same data.
--
-- What it makes (internal assumptions, see the notes in each block):
--   4 countries, 20 hostels, 200 rooms, 1,960 beds
--   prices for 3 seasons x 7 days of the week x 2 room types per hostel
--   exchange rates for every day from 2025-11-01 to 2027-01-31
--   40,000 guests
--   about 130,000 bookings in 2026 (one stay after another on each bed,
--   so nothing overlaps), about 10% cancelled
--   one payment for about 95% of the confirmed bookings

SELECT setseed(0.42);

BEGIN;

-- 1. Reference data ---------------------------------------------------------
INSERT INTO country (name, currency_code) VALUES
    ('Thailand', 'THB'), ('Vietnam', 'VND'), ('Indonesia', 'IDR'), ('Malaysia', 'MYR');

INSERT INTO channel (name) VALUES ('website'), ('partner'), ('walk-in');

-- 2. Exchange rates: one row per currency per day --------------------------
-- Base rates are made-up round numbers that move a little (+/- 3%) over time.
INSERT INTO exchange_rate (currency_code, rate_date, rate_to_usd)
SELECT c.code,
       DATE '2025-11-01' + g,
       round((c.base * (1 + 0.03 * sin((DATE '2025-11-01' + g - DATE '2025-01-01') / 17.0 + c.phase)))::numeric, 8)
FROM (VALUES ('THB', 0.028, 0.0), ('VND', 0.000040, 1.0),
             ('IDR', 0.000062, 2.0), ('MYR', 0.22, 3.0)) AS c(code, base, phase)
CROSS JOIN generate_series(0, DATE '2027-01-31' - DATE '2025-11-01') AS g;

-- 3. Hostels: 5 per country -------------------------------------------------
INSERT INTO hostel (name, city, country_id)
SELECT 'NomadStay ' || v.city, v.city, c.country_id
FROM (VALUES
    ('Bangkok', 'Thailand'), ('Chiang Mai', 'Thailand'), ('Phuket', 'Thailand'),
    ('Krabi', 'Thailand'), ('Pattaya', 'Thailand'),
    ('Hanoi', 'Vietnam'), ('Ho Chi Minh City', 'Vietnam'), ('Da Nang', 'Vietnam'),
    ('Hoi An', 'Vietnam'), ('Hue', 'Vietnam'),
    ('Ubud', 'Indonesia'), ('Jakarta', 'Indonesia'), ('Yogyakarta', 'Indonesia'),
    ('Lombok', 'Indonesia'), ('Bandung', 'Indonesia'),
    ('Kuala Lumpur', 'Malaysia'), ('Penang', 'Malaysia'), ('Malacca', 'Malaysia'),
    ('Langkawi', 'Malaysia'), ('Kota Kinabalu', 'Malaysia')
) AS v(city, country)
JOIN country c ON c.name = v.country
ORDER BY c.country_id, v.city;

-- 4. Rooms and beds -----------------------------------------------------------
-- 10 rooms per hostel: rooms R01 to R08 are dorms with 12 beds,
-- R09 and R10 are private rooms with ONE bed row that stands for the whole room.
-- This gives 98 beds per hostel and 1,960 in total. The team decided to keep
-- 1,960 (a private room is sold as a whole, so it is ONE bed row). The first plan
-- of 2,400 beds (20 x 10 x 12) assumed 12 beds in every room.
INSERT INTO room (hostel_id, room_number, room_type)
SELECT h.hostel_id,
       'R' || lpad(n::text, 2, '0'),
       CASE WHEN n <= 8 THEN 'dorm' ELSE 'private' END
FROM hostel h CROSS JOIN generate_series(1, 10) AS n;

INSERT INTO bed (room_id, label)
SELECT r.room_id, 'B' || lpad(b::text, 2, '0')
FROM room r CROSS JOIN generate_series(1, 12) AS b
WHERE r.room_type = 'dorm';

INSERT INTO bed (room_id, label)
SELECT r.room_id, 'WHOLE'
FROM room r
WHERE r.room_type = 'private';

-- 5. Prices (local currency, per night) ---------------------------------------
-- Base price x hostel factor (0.90 to 1.10) x season factor (high 1.25)
-- x weekend factor (Friday and Saturday nights 1.20), rounded to a "nice" step.
INSERT INTO price (hostel_id, room_type, day_of_week, valid_from, valid_to, price_per_night)
SELECT h.hostel_id, t.room_type, d.dow, s.valid_from, s.valid_to,
       greatest(cur.step,
                round(cur.base * CASE t.room_type WHEN 'dorm' THEN 1 ELSE cur.private_x END
                      * (0.90 + 0.05 * (h.hostel_id % 5))
                      * s.season_x
                      * CASE WHEN d.dow IN (5, 6) THEN 1.20 ELSE 1.00 END
                      / cur.step) * cur.step)
FROM hostel h
JOIN country c ON c.country_id = h.country_id
JOIN (VALUES ('THB', 350::numeric, 10::numeric, 2.6),
             ('VND', 200000, 10000, 2.7),
             ('IDR', 150000, 10000, 3.0),
             ('MYR', 45, 1, 2.9)) AS cur(code, base, step, private_x)
  ON cur.code = c.currency_code
CROSS JOIN (VALUES ('dorm'), ('private')) AS t(room_type)
CROSS JOIN generate_series(0, 6) AS d(dow)
CROSS JOIN (VALUES (DATE '2026-01-01', DATE '2026-04-30', 1.25),
                   (DATE '2026-05-01', DATE '2026-10-31', 1.00),
                   (DATE '2026-11-01', DATE '2026-12-31', 1.25))
            AS s(valid_from, valid_to, season_x);

-- 6. Guests: 40,000, only IDs (no real names) --------------------------------
INSERT INTO guest (full_name, email, home_country)
SELECT 'Guest ' || lpad(n::text, 5, '0'),
       'guest' || n || '@example.com',
       (ARRAY['Thailand', 'Vietnam', 'Indonesia', 'Malaysia', 'Singapore', 'Japan',
              'Germany', 'France', 'United Kingdom', 'Australia', 'USA', 'Korea'])
           [1 + floor(random() * 12)::int]
FROM generate_series(1, 40000) AS n;

-- 7. Bookings -------------------------------------------------------------------
-- Helper table: where each bed is (hostel, room type, currency).
CREATE TEMP TABLE tmp_bed_info AS
SELECT b.bed_id, r.hostel_id, r.room_type, c.currency_code AS hostel_cur
FROM bed b
JOIN room r ON r.room_id = b.room_id
JOIN hostel h ON h.hostel_id = r.hostel_id
JOIN country c ON c.country_id = h.country_id;

-- For each bed: stays one after another. Length 1 to 6 nights, then a gap of
-- 0 to 5 empty nights. The first stay starts 0 to 3 days after 1 Jan 2026.
-- Only stays that check out on or before 1 Jan 2027 are kept.
CREATE TEMP TABLE tmp_stay AS
WITH bed_start AS MATERIALIZED (
    SELECT bed_id, floor(random() * 4)::int AS first_offset FROM bed
), cand AS MATERIALIZED (
    SELECT bs.bed_id, g.n, bs.first_offset,
           (1 + floor(random() * 6))::int AS len,
           floor(random() * 6)::int       AS gap
    FROM bed_start bs CROSS JOIN generate_series(1, 80) AS g(n)
), laid AS (
    SELECT bed_id, len,
           DATE '2026-01-01' + first_offset
             + coalesce(sum(len + gap) OVER (PARTITION BY bed_id ORDER BY n
                        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)::int AS check_in
    FROM cand
)
SELECT bed_id, check_in, check_in + len AS check_out
FROM laid
WHERE check_in + len <= DATE '2027-01-01';

-- Channel: website 50%, partner 30%, walk-in 20%.
-- Cancelled: website 10%, partner 18%, walk-in 3% (internal assumptions).
-- Booked 0 to 44 days before check-in (walk-ins on the day).
CREATE TEMP TABLE tmp_booking AS
SELECT bed_id, check_in, check_out,
       1 + floor(random() * 40000)::int AS guest_id,
       ch AS channel_id,
       CASE WHEN random() < CASE ch WHEN 1 THEN 0.10 WHEN 2 THEN 0.18 ELSE 0.03 END
            THEN 'cancelled' ELSE 'confirmed' END AS status,
       CASE WHEN ch = 3 THEN 0 ELSE floor(random() * 45)::int END AS lead_days
FROM (SELECT s.*, CASE WHEN u < 0.5 THEN 1 WHEN u < 0.8 THEN 2 ELSE 3 END AS ch
      FROM (SELECT t.*, random() AS u FROM tmp_stay t) s) x;

-- Price of a stay = sum of the nightly prices (day of week and season).
CREATE TEMP TABLE tmp_total AS
SELECT t.bed_id, t.check_in,
       count(*)                AS nights_found,
       sum(p.price_per_night)  AS total
FROM tmp_booking t
JOIN tmp_bed_info bi ON bi.bed_id = t.bed_id
CROSS JOIN LATERAL generate_series(0, t.check_out - t.check_in - 1) AS k
JOIN price p ON p.hostel_id = bi.hostel_id
            AND p.room_type = bi.room_type
            AND p.day_of_week = extract(dow FROM t.check_in + k)::int
            AND t.check_in + k BETWEEN p.valid_from AND p.valid_to
GROUP BY t.bed_id, t.check_in;

-- Stop if any night has no price.
DO $$
DECLARE bad int;
BEGIN
    SELECT count(*) INTO bad
    FROM tmp_booking t
    LEFT JOIN tmp_total x ON x.bed_id = t.bed_id AND x.check_in = t.check_in
    WHERE x.nights_found IS DISTINCT FROM (t.check_out - t.check_in);
    IF bad > 0 THEN
        RAISE EXCEPTION 'seed: % stays have a night without a price', bad;
    END IF;
END $$;

INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid, created_at)
SELECT t.guest_id, t.bed_id, t.channel_id,
       daterange(t.check_in, t.check_out, '[)'),
       t.status, x.total,
       ((t.check_in - t.lead_days)::timestamp
          + random() * interval '23 hours') AT TIME ZONE 'UTC'
FROM tmp_booking t
JOIN tmp_total x ON x.bed_id = t.bed_id AND x.check_in = t.check_in;

-- 8. Payments -------------------------------------------------------------------
-- Only confirmed bookings are paid, and about 95% of them (no refunds modelled).
-- 70% of guests pay in the hostel currency, 30% in a random one of the four.
-- The amount is the price_paid converted with the rates of the payment day.
-- hostel_rate_to_usd is taken from exchange_rate with a JOIN, so it always
-- belongs to the hostel's currency (the database cannot check this itself).
INSERT INTO payment (booking_id, amount, currency_code, rate_date,
                     rate_to_usd, hostel_rate_to_usd, paid_at)
SELECT k.booking_id,
       round(k.price_paid * hr.rate_to_usd / pr.rate_to_usd, 2),
       k.pay_cur, k.rate_date, pr.rate_to_usd, hr.rate_to_usd, k.created_at
FROM (
    SELECT k.booking_id, k.price_paid, k.created_at,
           (k.created_at AT TIME ZONE 'UTC')::date AS rate_date,
           bi.hostel_cur,
           CASE WHEN u1 < 0.70 THEN bi.hostel_cur
                ELSE (ARRAY['THB', 'VND', 'IDR', 'MYR'])[1 + floor(u2 * 4)::int]
           END AS pay_cur
    FROM (SELECT b.*, random() AS u1, random() AS u2, random() AS u3
          FROM booking b WHERE b.status = 'confirmed') k
    JOIN tmp_bed_info bi ON bi.bed_id = k.bed_id
    WHERE k.u3 < 0.95
) k
JOIN exchange_rate pr ON pr.currency_code = k.pay_cur    AND pr.rate_date = k.rate_date
JOIN exchange_rate hr ON hr.currency_code = k.hostel_cur AND hr.rate_date = k.rate_date;

COMMIT;

ANALYZE;

-- Row counts
SELECT 'country' AS tbl, count(*) FROM country
UNION ALL SELECT 'hostel', count(*) FROM hostel
UNION ALL SELECT 'room', count(*) FROM room
UNION ALL SELECT 'bed', count(*) FROM bed
UNION ALL SELECT 'guest', count(*) FROM guest
UNION ALL SELECT 'channel', count(*) FROM channel
UNION ALL SELECT 'price', count(*) FROM price
UNION ALL SELECT 'exchange_rate', count(*) FROM exchange_rate
UNION ALL SELECT 'booking', count(*) FROM booking
UNION ALL SELECT 'payment', count(*) FROM payment;
