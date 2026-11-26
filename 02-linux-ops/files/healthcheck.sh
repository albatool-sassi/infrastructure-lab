#!/bin/bash
# Logs the health of the web server, one line per run
LOG=/var/log/healthcheck.log
TS=$(date '+%Y-%m-%d %H:%M:%S')

if systemctl is-active --quiet nginx; then
  SERVICE="nginx=active"
else
  SERVICE="nginx=DOWN"
fi

HTTP=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost/)
DISK=$(df --output=pcent / | tail -1 | tr -d ' ')

echo "$TS $SERVICE http=$HTTP disk=$DISK" >> "$LOG"
