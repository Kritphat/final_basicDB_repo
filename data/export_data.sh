#!/usr/bin/env bash
# export_data.sh: write the fake NomadStay data of a loaded database to CSV files (one per table)
#
# This is how the CSV files in this folder were made. You do NOT need it to use them.
# Run it from anywhere, with the usual Postgres variables, for example:
#   PGHOST=localhost PGPORT=5433 PGUSER=postgres PGDATABASE=nomadstay ./data/export_data.sh
#
# Times are written in UTC, so the files are the same on every computer.
# Rows are sorted by primary key, so the files are the same every time.

set -eu
OUT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PGOPTIONS="-c timezone=UTC"

export_table() {  # name, columns, order by
    psql -X -q -c "\\copy (SELECT $2 FROM $1 ORDER BY $3) TO '$OUT/$1.csv' CSV HEADER"
    echo "  $1.csv: $(($(wc -l < "$OUT/$1.csv") - 1)) rows"
}

echo "Writing CSV files to $OUT"
export_table country       "country_id, name, currency_code"                                                   "country_id"
export_table channel       "channel_id, name"                                                                  "channel_id"
export_table exchange_rate "currency_code, rate_date, rate_to_usd"                                             "currency_code, rate_date"
export_table hostel        "hostel_id, name, city, country_id"                                                 "hostel_id"
export_table room          "room_id, hostel_id, room_number, room_type"                                        "room_id"
export_table bed           "bed_id, room_id, label"                                                            "bed_id"
export_table guest         "guest_id, full_name, email, home_country"                                          "guest_id"
export_table price         "price_id, hostel_id, room_type, day_of_week, valid_from, valid_to, price_per_night" "price_id"
export_table booking       "booking_id, guest_id, bed_id, channel_id, stay, status, price_paid, created_at"    "booking_id"
export_table payment       "payment_id, booking_id, amount, currency_code, rate_date, rate_to_usd, hostel_rate_to_usd, amount_usd, amount_hostel, paid_at" "payment_id"
