#!/usr/bin/env bash
# concurrency_test.sh: the critical write (D4)
# "No bed is ever booked twice for overlapping nights."
#
# Needs a database that already has schema.sql and seed.sql loaded.
# Connection comes from the normal Postgres variables, for example:
#   PGHOST=localhost PGPORT=5432 PGUSER=me PGDATABASE=nomadstay ./concurrency_test.sh
#
# What it does: it makes one test bed (room TEST, bed T1 in hostel 1), runs real
# sessions at the same time (separate psql processes), prints what each session saw,
# checks the result with a separate query, and then deletes its test bed and bookings.
# It does not touch other rows. Exit code 0 means all checks passed.
#
# The booking is ONE statement, no application lock, no SELECT first:
#   INSERT INTO booking (...) VALUES (...);
# The EXCLUDE constraint decides. The loser gets error 23P01 (exclusion_violation).

set -u
OUT=$(mktemp -d)
PSQL=(psql -X -A -t -v VERBOSITY=verbose)
pass=0; fail=0

q() { "${PSQL[@]}" -c "$1"; }

check() {   # name, expected, actual
    if [ "$2" = "$3" ]; then
        echo "  PASS  $1 (expected $2, got $3)"; pass=$((pass + 1))
    else
        echo "  FAIL  $1 (expected $2, got $3)"; fail=$((fail + 1))
    fi
}

cleanup() {
    q "DELETE FROM booking WHERE bed_id IN (SELECT b.bed_id FROM bed b JOIN room r USING (room_id) WHERE r.hostel_id = 1 AND r.room_number = 'TEST');" >/dev/null
    q "DELETE FROM bed WHERE room_id IN (SELECT room_id FROM room WHERE hostel_id = 1 AND room_number = 'TEST');" >/dev/null
    q "DELETE FROM room WHERE hostel_id = 1 AND room_number = 'TEST';" >/dev/null
}

echo "== Setup: one test bed in hostel 1 (removed at the end)"
cleanup
q "INSERT INTO room (hostel_id, room_number, room_type) VALUES (1, 'TEST', 'dorm');" >/dev/null
q "INSERT INTO bed (room_id, label) SELECT room_id, 'T1' FROM room WHERE hostel_id = 1 AND room_number = 'TEST';" >/dev/null
BED=$(q "SELECT b.bed_id FROM bed b JOIN room r USING (room_id) WHERE r.hostel_id = 1 AND r.room_number = 'TEST' AND b.label = 'T1';")
echo "   test bed_id = $BED"

nights_on() {  # how many confirmed bookings cover this night on the test bed
    q "SELECT count(*) FROM booking WHERE bed_id = $BED AND status = 'confirmed' AND stay @> DATE '$1';"
}

# ---------------------------------------------------------------------------
echo
echo "== Test 1: two sessions want the same night, at the same moment"
echo "   Session A books 12-14 June and holds its transaction open for 3 seconds."
echo "   Session B (1 second later) wants 13-15 June. The night of 13 June is in both."
cat > "$OUT/a1.sql" <<EOF
BEGIN;
INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid)
VALUES (1, $BED, 1, '[2026-06-12,2026-06-14)', 'confirmed', 100);
SELECT pg_sleep(3);
COMMIT;
EOF
cat > "$OUT/b1.sql" <<EOF
INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid)
VALUES (2, $BED, 1, '[2026-06-13,2026-06-15)', 'confirmed', 100);
EOF
"${PSQL[@]}" -f "$OUT/a1.sql" > "$OUT/a1.out" 2>&1 &
PID_A=$!
sleep 1
T0=$(date +%s)
"${PSQL[@]}" -f "$OUT/b1.sql" > "$OUT/b1.out" 2>&1 &
PID_B=$!
wait $PID_A; wait $PID_B
T1=$(date +%s)
echo "   --- session A output:"; sed 's/^/     /' "$OUT/a1.out"
echo "   --- session B output (it waited $((T1 - T0)) s for A, then lost):"; sed 's/^/     /' "$OUT/b1.out"
check "session B failed with 23P01" "1" "$(grep -c '23P01' "$OUT/b1.out")"
check "session A committed (one booking for night 13 June)" "1" "$(nights_on 2026-06-13)"
check "that booking belongs to guest 1" "1" "$(q "SELECT guest_id FROM booking WHERE bed_id = $BED AND stay @> DATE '2026-06-13' AND status = 'confirmed';")"

# ---------------------------------------------------------------------------
echo
echo "== Test 2: check-out day is free (guest 1 leaves on the 14th, guest 5 arrives on the 14th)"
"${PSQL[@]}" -f /dev/stdin > "$OUT/t2.out" 2>&1 <<EOF
INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid)
VALUES (5, $BED, 1, '[2026-06-14,2026-06-16)', 'confirmed', 100);
EOF
sed 's/^/     /' "$OUT/t2.out"
check "booking from 14 June accepted" "INSERT 0 1" "$(grep 'INSERT' "$OUT/t2.out")"
check "night of 13 June still has exactly 1 booking" "1" "$(nights_on 2026-06-13)"
check "night of 14 June has exactly 1 booking" "1" "$(nights_on 2026-06-14)"

# ---------------------------------------------------------------------------
echo
echo "== Test 3: the first session rolls back, so the waiting session wins"
echo "   Session A inserts 1-3 July, waits 3 seconds, then ROLLBACK."
echo "   Session B (1 second later) wants 2-4 July. It must wait, then succeed."
cat > "$OUT/a3.sql" <<EOF
BEGIN;
INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid)
VALUES (3, $BED, 1, '[2026-07-01,2026-07-03)', 'confirmed', 100);
SELECT pg_sleep(3);
ROLLBACK;
EOF
cat > "$OUT/b3.sql" <<EOF
INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid)
VALUES (4, $BED, 1, '[2026-07-02,2026-07-04)', 'confirmed', 100);
EOF
"${PSQL[@]}" -f "$OUT/a3.sql" > "$OUT/a3.out" 2>&1 &
PID_A=$!
sleep 1
T0=$(date +%s)
"${PSQL[@]}" -f "$OUT/b3.sql" > "$OUT/b3.out" 2>&1 &
PID_B=$!
wait $PID_A; wait $PID_B
T1=$(date +%s)
echo "   --- session B output (waited $((T1 - T0)) s):"; sed 's/^/     /' "$OUT/b3.out"
check "session B accepted after A rolled back" "INSERT 0 1" "$(grep 'INSERT' "$OUT/b3.out")"
check "night of 2 July has exactly 1 booking" "1" "$(nights_on 2026-07-02)"
check "that booking belongs to guest 4" "4" "$(q "SELECT guest_id FROM booking WHERE bed_id = $BED AND stay @> DATE '2026-07-02' AND status = 'confirmed';")"

# ---------------------------------------------------------------------------
echo
echo "== Test 4: 20 sessions try the same bed for the same night at the same instant"
echo "   Each session waits on an advisory lock; one controller releases them all together."
cat > "$OUT/ctrl.sql" <<EOF
SELECT pg_advisory_lock(777);
SELECT pg_sleep(2);
EOF
"${PSQL[@]}" -f "$OUT/ctrl.sql" > /dev/null 2>&1 &
PID_C=$!
sleep 1
PIDS=""
for i in $(seq 1 20); do
    G=$((100 + i))
    "${PSQL[@]}" \
        -c "SELECT pg_advisory_lock_shared(777);" \
        -c "INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid) VALUES ($G, $BED, 2, '[2026-08-10,2026-08-11)', 'confirmed', 100);" \
        > "$OUT/w$i.out" 2>&1 &
    PIDS="$PIDS $!"
done
wait $PID_C
for p in $PIDS; do wait "$p"; done
OK=$(cat "$OUT"/w*.out | grep -c 'INSERT 0 1')
LOST=$(cat "$OUT"/w*.out | grep -c '23P01')
echo "   sessions that got the bed: $OK, sessions refused with 23P01: $LOST"
# If the two numbers do not add up to 20, show what the other sessions said.
if [ $((OK + LOST)) -ne 20 ]; then
    echo "   WARNING: $((20 - OK - LOST)) sessions gave another answer:"
    for f in "$OUT"/w*.out; do grep -q -e 'INSERT 0 1' -e '23P01' "$f" || sed 's/^/     /' "$f"; done
fi
check "exactly one session got the bed" "1" "$OK"
check "the other 19 got error 23P01" "19" "$LOST"
check "night of 10 August has exactly 1 booking in the table" "1" "$(nights_on 2026-08-10)"

# ---------------------------------------------------------------------------
echo
echo "== Test 5: cancelling frees the bed, and the cancelled booking is kept"
q "UPDATE booking SET status = 'cancelled' WHERE bed_id = $BED AND guest_id = 1;" >/dev/null
"${PSQL[@]}" -f /dev/stdin > "$OUT/t5.out" 2>&1 <<EOF
INSERT INTO booking (guest_id, bed_id, channel_id, stay, status, price_paid)
VALUES (6, $BED, 1, '[2026-06-12,2026-06-14)', 'confirmed', 100);
EOF
sed 's/^/     /' "$OUT/t5.out"
check "new booking for 12-14 June accepted after the cancel" "INSERT 0 1" "$(grep 'INSERT' "$OUT/t5.out")"
check "the cancelled booking of guest 1 is still in the table" "1" "$(q "SELECT count(*) FROM booking WHERE bed_id = $BED AND guest_id = 1 AND status = 'cancelled';")"

# ---------------------------------------------------------------------------
echo
echo "== Final check, separate query: any two active bookings of the test bed that overlap?"
check "overlapping pairs on the test bed" "0" "$(q "SELECT count(*) FROM booking a JOIN booking b ON a.bed_id = b.bed_id AND a.booking_id < b.booking_id WHERE a.bed_id = $BED AND a.status <> 'cancelled' AND b.status <> 'cancelled' AND a.stay && b.stay;")"

echo
echo "== Cleanup: removing the test bed and its bookings"
cleanup
check "seed data untouched: bookings with the test bed left" "0" "$(q "SELECT count(*) FROM booking WHERE bed_id = $BED;")"

echo
echo "RESULT: $pass passed, $fail failed"
rm -rf "$OUT"
[ "$fail" -eq 0 ]
