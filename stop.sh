#!/usr/bin/env bash
# Stop the ORS server gracefully (SIGTERM). MySQL and Apache keep running.
cd "$(dirname "$0")"
if [[ -f logs/server.pid ]] && kill -0 "$(cat logs/server.pid)" 2>/dev/null; then
    pid=$(cat logs/server.pid)
    kill -TERM "$pid"
    for i in $(seq 1 20); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.25
    done
    tail -n 1 logs/server.log
    echo "ORS server stopped."
else
    echo "The ORS server is not running."
fi
