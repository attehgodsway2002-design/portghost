#!/usr/bin/env bash
# lib/janitor.sh — cron'd every 5 minutes. Kills any project with no real
# HTTP traffic (per Caddy's access log) and no `portghost up` call in the
# last IDLE_LIMIT seconds. This is what stops "zombie docker containers."
set -euo pipefail

PG_HOME="${PORTGHOST_HOME:-$HOME/.portghost}"
STATE="$PG_HOME/state.json"
SITES_DIR="$PG_HOME/sites-enabled"
LOG_DIR="$PG_HOME/logs/caddy"
JANITOR_LOG="$PG_HOME/janitor.log"
CADDY_CONTAINER="portghost-caddy"
IDLE_LIMIT=3600   # 60 minutes

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$JANITOR_LOG"; }

[[ -f "$STATE" ]] || exit 0
command -v jq >/dev/null 2>&1 || { log "jq missing, aborting"; exit 1; }

now=$(date +%s)

names=$(jq -r 'keys[]' "$STATE")
for name in $names; do
	container="portghost-$name"
	last_used=$(jq -r --arg n "$name" '.[$n].last_used' "$STATE")

	# Prefer real traffic evidence (Caddy access log mtime) over the
	# state file's last_used, since the log reflects actual browser hits.
	access_log="$LOG_DIR/$name.log"
	if [[ -f "$access_log" ]]; then
		log_mtime=$(stat -c %Y "$access_log" 2>/dev/null || echo "$last_used")
		if [[ "$log_mtime" -gt "$last_used" ]]; then
			last_used="$log_mtime"
		fi
	fi

	idle=$(( now - last_used ))

	if [[ "$idle" -gt "$IDLE_LIMIT" ]]; then
		if docker ps --format '{{.Names}}' | grep -qx "$container"; then
			docker rm -f "$container" >/dev/null 2>&1 || true
			log "killed $name (idle ${idle}s > ${IDLE_LIMIT}s)"
		fi
		rm -f "$SITES_DIR/$name.caddy"
		docker exec "$CADDY_CONTAINER" caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1 || true

		tmp="$(mktemp)"
		jq --arg n "$name" 'del(.[$n])' "$STATE" > "$tmp" && mv "$tmp" "$STATE"
	fi
done
