#!/usr/bin/env bash
# Start the store: MySQL, Apache (if installed) and the ORS server.
#     ./start.sh        server runs in the background (log: logs/server.log)
#     ./start.sh -f     server runs in this terminal (Ctrl+C to stop)
set -euo pipefail
cd "$(dirname "$0")"

FG=0
[[ ${1:-} == -f ]] && FG=1
if [[ $(id -u) -eq 0 ]]; then SUDO=""; else SUDO="sudo"; fi

[[ -x bin/ors_server ]] || { echo "Not built yet: run ./setup.sh first."; exit 1; }
[[ -f config/server.conf ]] || { cp config/server.conf.example config/server.conf; chmod 600 config/server.conf; }

# Services do not start by themselves inside WSL or containers.
DB_HOST=$(sed -n 's/^db_host *= *//p' config/server.conf | tr -d ' \r')
if [[ ${DB_HOST:-localhost} =~ ^(localhost|127\.0\.0\.1)$ ]] \
   && { [[ -x /etc/init.d/mysql ]] || [[ -x /etc/init.d/mariadb ]]; } \
   && ! mysqladmin ping -h 127.0.0.1 --silent >/dev/null 2>&1; then
    echo "Starting MySQL..."
    $SUDO service mysql start >/dev/null 2>&1 || $SUDO service mariadb start >/dev/null 2>&1 || true
    for i in $(seq 1 20); do
        mysqladmin ping -h 127.0.0.1 --silent >/dev/null 2>&1 && break
        sleep 1
    done
fi
if command -v apache2ctl >/dev/null && [[ -f /etc/apache2/conf-enabled/ors.conf ]] \
   && ! pgrep -x apache2 >/dev/null; then
    echo "Starting Apache..."
    $SUDO service apache2 start >/dev/null 2>&1 \
        || echo "  (Apache did not start - is port 80 in use? The terminal client still works.)"
fi

if [[ -f logs/server.pid ]] && kill -0 "$(cat logs/server.pid)" 2>/dev/null; then
    echo "The ORS server is already running (pid $(cat logs/server.pid))."
    echo "Open a client with:  ./bin/ors_client"
    exit 0
fi

if [[ $FG == 1 ]]; then
    exec ./bin/ors_server
fi

mkdir -p logs
before=0
[[ -f logs/server.log ]] && before=$(wc -l < logs/server.log)
./bin/ors_server -d
started=0
for i in $(seq 1 30); do
    fresh=$(tail -n +"$((before + 1))" logs/server.log 2>/dev/null || true)
    if grep -q "listening on port" <<<"$fresh"; then started=1; break; fi
    if grep -qE "ERROR|Cannot|already running" <<<"$fresh"; then break; fi
    sleep 0.5
done
if [[ $started == 1 ]]; then
    grep "listening on port" <<<"$fresh" | tail -n 1
    echo
    echo "The store is running in the background."
    echo "  Client:   ./bin/ors_client      (admin / Admin@123  or  aarav / Demo@1234)"
    echo "  Web:      http://localhost/ors/"
    echo "  Log:      tail -f logs/server.log"
    echo "  Stop:     ./stop.sh"
else
    echo "The server did not start. Log messages:"
    printf '%s\n' "${fresh:-"(none - see logs/server.log)"}" | tail -n 5
    exit 1
fi
