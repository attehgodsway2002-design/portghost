#!/usr/bin/env bash
# uninstall.sh — removes PortGhost completely.
set -euo pipefail

PG_HOME="$HOME/.portghost"

echo "👻 Uninstalling PortGhost..."

echo "→ stopping all project containers..."
if [[ -f "$PG_HOME/state.json" ]] && command -v jq >/dev/null 2>&1; then
	for name in $(jq -r 'keys[]' "$PG_HOME/state.json" 2>/dev/null || true); do
		docker rm -f "portghost-$name" >/dev/null 2>&1 || true
	done
fi

echo "→ removing Caddy container + network..."
docker rm -f portghost-caddy >/dev/null 2>&1 || true
docker network rm portghost >/dev/null 2>&1 || true

echo "→ removing cron job..."
crontab -l 2>/dev/null | grep -v 'janitor.sh' | crontab - 2>/dev/null || true

echo "→ removing CLI..."
sudo rm -f /usr/local/bin/portghost
sudo rm -rf /usr/local/lib/portghost

echo "→ removing dnsmasq config for *.local..."
sudo rm -f /etc/dnsmasq.d/portghost.conf
sudo service dnsmasq restart 2>/dev/null || true

read -rp "Remove $PG_HOME (state, certs, logs)? [y/N] " confirm
if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then
	rm -rf "$PG_HOME"
fi

echo "✅ PortGhost uninstalled."
