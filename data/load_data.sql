-- load_data.sql: load the CSV files of this folder into an EMPTY database
--
-- The database must already have the tables (sql/schema.sql) and be empty.
-- Run it from THIS folder (the \copy commands read the CSV files from the current folder):
--
--   cd data
--   psql -d nomadstay -v ON_ERROR_STOP=1 -f load_data.sql
--
-- You get the same data as sql/seed.sql, without running the generator.
-- Do not run it on a database that was already loaded with seed.sql: the keys would clash.

BEGIN;

-- Tables are loaded in foreign key order.
\copy country       (country_id, name, currency_code)                                      FROM 'country.csv'       CSV HEADER
\copy channel       (channel_id, name)                                                     FROM 'channel.csv'       CSV HEADER
\copy exchange_rate (currency_code, rate_date, rate_to_usd)                                FROM 'exchange_rate.csv' CSV HEADER
\copy hostel        (hostel_id, name, city, country_id)                                    FROM 'hostel.csv'        CSV HEADER
\copy room          (room_id, hostel_id, room_number, room_type)                           FROM 'room.csv'          CSV HEADER
\copy bed           (bed_id, room_id, label)                                               FROM 'bed.csv'           CSV HEADER
\copy guest         (guest_id, full_name, email, home_country)                             FROM 'guest.csv'         CSV HEADER
\copy price         (price_id, hostel_id, room_type, day_of_week, valid_from, valid_to, price_per_night) FROM 'price.csv' CSV HEADER
\copy booking       (booking_id, guest_id, bed_id, channel_id, stay, status, price_paid, created_at)     FROM 'booking.csv' CSV HEADER

-- payment.csv also holds amount_usd and amount_hostel, so you can read them. In the database
-- these two columns are generated, so they cannot be loaded. Load into a temporary table first,
-- insert the other columns, and let Postgres calculate the two again.
CREATE TEMP TABLE payment_csv (
    payment_id int, booking_id int, amount numeric, currency_code char(3), rate_date date,
    rate_to_usd numeric, hostel_rate_to_usd numeric, amount_usd numeric, amount_hostel numeric,
    paid_at timestamptz
);
\copy payment_csv FROM 'payment.csv' CSV HEADER

INSERT INTO payment (payment_id, booking_id, amount, currency_code, rate_date,
                     rate_to_usd, hostel_rate_to_usd, paid_at)
SELECT payment_id, booking_id, amount, currency_code, rate_date,
       rate_to_usd, hostel_rate_to_usd, paid_at
FROM payment_csv
ORDER BY payment_id;

COMMIT;

-- The ids were given by the CSV files, so move each serial counter past the highest id.
SELECT setval(pg_get_serial_sequence('country',  'country_id'),  (SELECT max(country_id)  FROM country));
SELECT setval(pg_get_serial_sequence('channel',  'channel_id'),  (SELECT max(channel_id)  FROM channel));
SELECT setval(pg_get_serial_sequence('hostel',   'hostel_id'),   (SELECT max(hostel_id)   FROM hostel));
SELECT setval(pg_get_serial_sequence('room',     'room_id'),     (SELECT max(room_id)     FROM room));
SELECT setval(pg_get_serial_sequence('bed',      'bed_id'),      (SELECT max(bed_id)      FROM bed));
SELECT setval(pg_get_serial_sequence('guest',    'guest_id'),    (SELECT max(guest_id)    FROM guest));
SELECT setval(pg_get_serial_sequence('price',    'price_id'),    (SELECT max(price_id)    FROM price));
SELECT setval(pg_get_serial_sequence('booking',  'booking_id'),  (SELECT max(booking_id)  FROM booking));
SELECT setval(pg_get_serial_sequence('payment',  'payment_id'),  (SELECT max(payment_id)  FROM payment));

ANALYZE;

-- Check: the two generated columns calculated by Postgres must equal the two columns in the CSV.
\echo 'payments where a generated amount differs from the CSV (must be 0):'
SELECT count(*) AS mismatch
FROM payment p JOIN payment_csv c USING (payment_id)
WHERE p.amount_usd IS DISTINCT FROM c.amount_usd
   OR p.amount_hostel IS DISTINCT FROM c.amount_hostel;

\echo 'Rows loaded:'
SELECT 'booking' AS tbl, count(*) FROM booking
UNION ALL SELECT 'payment', count(*) FROM payment
UNION ALL SELECT 'guest', count(*) FROM guest;
