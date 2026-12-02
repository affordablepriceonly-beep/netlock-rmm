#!/bin/bash
set -euo pipefail

LOG=/var/log/netlock-watchdog.log
STAMP() { date -u '+%Y-%m-%d %H:%M:%S UTC'; }

need=0
if ! systemctl is-active --quiet docker; then
    need=1
    printf "%s docker was inactive; starting\n" "$(STAMP)" >> "$LOG"
    systemctl start docker docker.socket
fi

running=$(docker ps --filter name=netlock- --filter name=traefik --filter name=mysql-container --format '{{.Names}}' 2>/dev/null | wc -l)
if [ "$running" -lt 5 ]; then
    need=1
    printf "%s netlock containers incomplete (%s/5); bringing stack up\n" "$(STAMP)" "$running" >> "$LOG"
    cd /home/netlock
    docker compose up -d >/dev/null
fi

if [ "$need" -eq 0 ]; then
    printf "%s ok\n" "$(STAMP)" >> "$LOG"
fi
