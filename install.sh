#!/usr/bin/env bash
# install.sh — one-command setup for PortGhost.
#   curl -sSL https://raw.githubusercontent.com/YOURNAME/portghost/main/install.sh | bash
set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/YOURNAME/portghost/main"
PG_HOME="$HOME/.portghost"
LIB_DIR="/usr/local/lib/portghost"

echo "👻 Installing PortGhost..."

# --- 0. sanity: are we actually in WSL2? ---
if ! grep -qi microsoft /proc/version 2>/dev/null; then
	echo "⚠️  This doesn't look like WSL2. PortGhost v1.0 only targets WSL2 Ubuntu 22.04/24.04."
	echo "    Continuing anyway, but things may not work as expected."
fi

# --- 1. system deps ---
echo "→ checking dependencies..."
sudo apt-get update -qq

if ! command -v docker >/dev/null 2>&1; then
	echo "→ docker not found."
	echo "  Install Docker Desktop on Windows with WSL2 integration enabled for this"
	echo "  distro, OR run: curl -fsSL https://get.docker.com | sh"
	exit 1
fi

if ! docker version >/dev/null 2>&1; then
	echo "→ docker is installed but not responding."
	echo "  Make sure Docker Desktop is running and WSL integration is enabled for this distro."
	exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
	echo "→ installing jq..."
	sudo apt-get install -y -qq jq
fi

if ! command -v mkcert >/dev/null 2>&1; then
	echo "→ installing mkcert..."
	sudo apt-get install -y -qq libnss3-tools wget
	MKCERT_VERSION="v1.4.4"
	wget -q -O /tmp/mkcert \
		"https://github.com/FiloSottile/mkcert/releases/download/${MKCERT_VERSION}/mkcert-${MKCERT_VERSION}-linux-amd64"
	chmod +x /tmp/mkcert
	sudo mv /tmp/mkcert /usr/local/bin/mkcert
fi

if ! command -v dnsmasq >/dev/null 2>&1; then
	echo "→ installing dnsmasq (resolves *.local to 127.0.0.1)..."
	sudo apt-get install -y -qq dnsmasq
fi

# --- 2. directories ---
echo "→ setting up $PG_HOME..."
mkdir -p "$PG_HOME"/{certs,sites-enabled,logs/caddy}
[[ -f "$PG_HOME/state.json" ]] || echo '{}' > "$PG_HOME/state.json"

# --- 3. mkcert wildcard cert for *.local ---
echo "→ generating local CA + wildcard cert for *.local..."
mkcert -install
mkcert -cert-file "$PG_HOME/certs/wildcard.pem" \
       -key-file "$PG_HOME/certs/wildcard-key.pem" \
       "*.local" "local"

# --- 4. dnsmasq: make *.local resolve to 127.0.0.1 without editing /etc/hosts per project ---
echo "→ configuring dnsmasq for *.local..."
echo 'address=/.local/127.0.0.1' | sudo tee /etc/dnsmasq.d/portghost.conf >/dev/null
sudo service dnsmasq restart 2>/dev/null || sudo systemctl restart dnsmasq 2>/dev/null || true

# --- 5. docker network + Caddy container ---
echo "→ setting up docker network + Caddy..."
docker network create portghost >/dev/null 2>&1 || true

curl -sSL "$REPO_RAW/templates/Caddyfile" -o "$PG_HOME/Caddyfile" 2>/dev/null || true
# fallback if not fetched from a real repo yet (local testing)
if [[ ! -s "$PG_HOME/Caddyfile" ]]; then
	cp "$(dirname "$0")/templates/Caddyfile" "$PG_HOME/Caddyfile"
fi

docker rm -f portghost-caddy >/dev/null 2>&1 || true
docker run -d --name portghost-caddy --network portghost \
	-p 80:80 -p 443:443 -p 2019:2019 \
	-v "$PG_HOME/Caddyfile":/etc/caddy/Caddyfile:ro \
	-v "$PG_HOME/sites-enabled":/etc/caddy/sites-enabled \
	-v "$PG_HOME/certs":/certs:ro \
	-v "$PG_HOME/logs/caddy":/var/log/caddy \
	caddy:2-alpine >/dev/null

# --- 6. install the CLI ---
echo "→ installing portghost CLI..."
sudo mkdir -p "$LIB_DIR"
sudo cp "$(dirname "$0")/lib/detect.sh" "$LIB_DIR/detect.sh"
sudo cp "$(dirname "$0")/bin/portghost" /usr/local/bin/portghost
sudo chmod +x /usr/local/bin/portghost "$LIB_DIR/detect.sh"

cp "$(dirname "$0")/lib/janitor.sh" "$PG_HOME/janitor.sh"
chmod +x "$PG_HOME/janitor.sh"

# --- 7. cron: the janitor ---
echo "→ installing janitor cron job (runs every 5 min)..."
CRON_LINE="*/5 * * * * $PG_HOME/janitor.sh >> $PG_HOME/janitor.log 2>&1"
( crontab -l 2>/dev/null | grep -v 'janitor.sh' ; echo "$CRON_LINE" ) | crontab -

# is cron even running in this WSL2 session?
if ! service cron status >/dev/null 2>&1; then
	sudo service cron start >/dev/null 2>&1 || true
	echo "   note: WSL2 doesn't autostart cron on launch. Add this to your ~/.bashrc:"
	echo "     sudo service cron status >/dev/null || sudo service cron start"
fi

echo ""
echo "✅ PortGhost installed."
echo ""
echo "One manual step (WSL2-specific, one-time only):"
echo "  So Windows/WSL2 actually resolves *.local through dnsmasq instead of"
echo "  ignoring it, add to /etc/wsl.conf:"
echo ""
echo "    [network]"
echo "    generateResolvConf = false"
echo ""
echo "  then from PowerShell: wsl --shutdown, reopen your terminal, and run:"
echo "    echo 'nameserver 127.0.0.1' | sudo tee /etc/resolv.conf"
echo ""
echo "Try it now:"
echo "  cd ~/some-project && portghost up"
