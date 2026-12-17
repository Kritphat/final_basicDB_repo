#!/usr/bin/env bash
# setup_local_db.sh: make the NomadStay fake database on YOUR computer (Mac or Linux)
#
# It makes its own small Postgres server (a new data folder), so it does not touch any
# Postgres you already use. The server listens on this computer only and has no password.
# The data is made up. Run it from this folder:
#
#   ./setup_local_db.sh            make the server and load schema.sql, seed.sql, indexes.sql
#   ./setup_local_db.sh status     is the server running?
#   ./setup_local_db.sh start      start the server (after a restart of your computer)
#   ./setup_local_db.sh stop       stop the server
#   ./setup_local_db.sh reset      drop the database "nomadstay" and load it again
#   ./setup_local_db.sh dbeaver    add a saved connection in DBeaver (if DBeaver is installed)
#
# Settings (optional, put them before the command):
#   NOMAD_PORT=5433   NOMAD_DATA=$HOME/pg_nomadstay_local   NOMAD_DB=nomadstay
#
# Needs Postgres 14 or newer with the contrib add-ons (btree_gist).
#   Mac:    brew install postgresql@17
#   Ubuntu: sudo apt install postgresql postgresql-contrib
# On Windows use docker-compose.yml instead (see README.md).

set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL_DIR="$HERE/sql"
PORT="${NOMAD_PORT:-5433}"
DATA="${NOMAD_DATA:-$HOME/pg_nomadstay_local}"
DB="${NOMAD_DB:-nomadstay}"
CMD="${1:-setup}"
CONN_NAME="NomadStay local (fake data)"

say()  { printf '%s\n' "$*"; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# --- find the Postgres programs (initdb, pg_ctl, psql) ---------------------------------
BIN=""
if command -v initdb >/dev/null 2>&1; then
    BIN="$(dirname "$(command -v initdb)")"
else
    for d in /opt/homebrew/opt/postgresql@*/bin /usr/local/opt/postgresql@*/bin \
             /usr/lib/postgresql/*/bin /Applications/Postgres.app/Contents/Versions/latest/bin; do
        [ -x "$d/initdb" ] && BIN="$d"      # the last match is the highest version
    done
fi
[ -n "$BIN" ] || fail "Postgres programs not found. Install Postgres first (Mac: brew install postgresql@17, Ubuntu: sudo apt install postgresql postgresql-contrib)."
[ -x "$BIN/psql" ] && [ -x "$BIN/pg_ctl" ] || fail "psql or pg_ctl is missing in $BIN"

PSQL="$BIN/psql -X -h localhost -p $PORT -U postgres"

ours_running() { "$BIN/pg_ctl" -D "$DATA" status >/dev/null 2>&1; }

init_cluster() {
    if [ -f "$DATA/PG_VERSION" ]; then return; fi
    if [ -e "$DATA" ] && [ -n "$(ls -A "$DATA" 2>/dev/null)" ]; then
        fail "$DATA exists and is not a Postgres data folder. Set NOMAD_DATA to a new path."
    fi
    say "Making a new Postgres server in $DATA ..."
    "$BIN/initdb" -D "$DATA" -U postgres --auth=trust -E UTF8 --no-locale >/dev/null
    {
        printf '\n# NomadStay local fake DB: only this computer can connect\n'
        printf "listen_addresses = 'localhost'\nport = %s\n" "$PORT"
    } >> "$DATA/postgresql.conf"
}

check_port() {
    if ! ours_running && "$BIN/pg_isready" -q -h localhost -p "$PORT"; then
        fail "Port $PORT is used by another server. Use another port, for example: NOMAD_PORT=5434 ./setup_local_db.sh"
    fi
}

start_server() {
    if ours_running; then say "Server already running (port $PORT)."; return; fi
    check_port
    "$BIN/pg_ctl" -D "$DATA" -l "$DATA/server.log" -w start >/dev/null
    say "Server started on localhost:$PORT."
}

db_exists() { [ "$($PSQL -d postgres -Atc "SELECT 1 FROM pg_database WHERE datname = '$DB'")" = "1" ]; }

load_db() {
    for f in schema.sql seed.sql indexes.sql; do
        [ -f "$SQL_DIR/$f" ] || fail "$f not found in $SQL_DIR."
    done
    if db_exists; then
        if [ "$CMD" = "reset" ]; then
            say "Dropping database $DB ..."
            $PSQL -d postgres -qc "DROP DATABASE \"$DB\""
        else
            say "Database $DB already exists, nothing loaded. Use './setup_local_db.sh reset' to load it again."
            return
        fi
    fi
    $PSQL -d postgres -qc "CREATE DATABASE \"$DB\""
    say "Loading schema.sql ..."
    $PSQL -d "$DB" -q -v ON_ERROR_STOP=1 -f "$SQL_DIR/schema.sql"
    say "Loading seed.sql (about 10 seconds) ..."
    $PSQL -d "$DB" -q -v ON_ERROR_STOP=1 -f "$SQL_DIR/seed.sql" >/dev/null
    say "Loading indexes.sql ..."
    $PSQL -d "$DB" -q -v ON_ERROR_STOP=1 -f "$SQL_DIR/indexes.sql" >/dev/null
    say "Rows loaded:"
    $PSQL -d "$DB" -Atc "SELECT '  booking: ' || count(*) FROM booking" \
                    -c "SELECT '  payment: ' || count(*) FROM payment" \
                    -c "SELECT '  guest:   ' || count(*) FROM guest"
}

show_info() {
    cat <<EOF

Ready. Connect with these settings (DBeaver, psql or any other tool):
  Host:      localhost
  Port:      $PORT
  Database:  $DB
  Username:  postgres
  Password:  (none, leave it empty)

  psql:      $BIN/psql -h localhost -p $PORT -U postgres -d $DB
  Stop:      ./setup_local_db.sh stop
  Start:     ./setup_local_db.sh start      (needed again after you restart your computer)
EOF
}

add_dbeaver() {
    local dbeaver="" cfg=""
    for c in /Applications/DBeaver.app/Contents/MacOS/dbeaver; do [ -x "$c" ] && dbeaver="$c"; done
    [ -n "$dbeaver" ] || { command -v dbeaver >/dev/null 2>&1 && dbeaver="$(command -v dbeaver)"; } || true
    [ -n "$dbeaver" ] || fail "DBeaver not found. Add the connection by hand (see README.md)."
    for c in "$HOME/Library/DBeaverData/workspace6/General/.dbeaver/data-sources.json" \
             "$HOME/.local/share/DBeaverData/workspace6/General/.dbeaver/data-sources.json"; do
        [ -f "$c" ] && cfg="$c"
    done
    if [ -n "$cfg" ] && grep -q "$CONN_NAME" "$cfg"; then
        say "DBeaver already has the connection \"$CONN_NAME\". Nothing added."
        return
    fi
    if [ -n "$cfg" ]; then cp -n -p "$cfg" "$cfg.bak-nomadstay" || true; fi
    say "Asking DBeaver to save the connection \"$CONN_NAME\" ..."
    nohup "$dbeaver" -con "driver=postgresql|host=localhost|port=$PORT|database=$DB|user=postgres|name=$CONN_NAME|save=true|connect=false" >/dev/null 2>&1 &
    sleep 12
    if [ -n "$cfg" ] && grep -q "$CONN_NAME" "$cfg"; then
        say "Done. In DBeaver press F5 in the Database Navigator (or restart DBeaver) to see it."
    else
        say "DBeaver did not confirm. Add the connection by hand (see README.md)."
    fi
}

case "$CMD" in
    setup|reset)
        check_port; init_cluster; start_server; load_db; show_info ;;
    start)
        [ -f "$DATA/PG_VERSION" ] || fail "No server in $DATA yet. Run ./setup_local_db.sh first."
        start_server ;;
    stop)
        if ours_running; then "$BIN/pg_ctl" -D "$DATA" -m fast stop >/dev/null; say "Server stopped."; else say "Server is not running."; fi ;;
    status)
        if ours_running; then say "Running on localhost:$PORT (data folder $DATA)."; else say "Not running."; fi ;;
    dbeaver)
        add_dbeaver ;;
    *)
        sed -n '2,20p' "$0"; exit 1 ;;
esac
