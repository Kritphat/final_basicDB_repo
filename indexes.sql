-- indexes.sql: extra indexes on top of schema.sql (D3, performance)
-- Run after seed.sql. Safe to run twice.
--
-- Already there from schema.sql (not repeated here):
--   booking_bed_id_stay_excl  the GiST index made by the EXCLUDE constraint. It stops double
--                             bookings AND serves the bed search Q1 (bed_id = ... AND stay && ...).
--   room (hostel_id, room_number) UNIQUE   serves "rooms of a hostel".
--   bed (room_id, label) UNIQUE            serves "beds of a room".

-- Used by manager reports that look at one period (revenue of one month, Q3).
CREATE INDEX IF NOT EXISTS payment_paid_at_idx ON payment (paid_at);

-- Foreign key lookups: "payments of a booking" and "bookings of a guest".
-- Postgres does not create indexes on foreign keys by itself. Not needed by Q1 to Q8
-- (the plans use hash joins), but needed by the app screens.
CREATE INDEX IF NOT EXISTS payment_booking_id_idx ON payment (booking_id);
CREATE INDEX IF NOT EXISTS booking_guest_id_idx   ON booking (guest_id);

ANALYZE;

-- Trade-off: every index costs disk and makes each insert a little slower.
-- At 600 bookings a day the cost is not noticeable. Sizes:
SELECT indexrelid::regclass AS index_name,
       pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_index
WHERE indrelid IN ('booking'::regclass, 'payment'::regclass)
ORDER BY pg_relation_size(indexrelid) DESC;
