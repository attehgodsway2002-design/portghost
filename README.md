# 👻 PortGhost v1.0

Zero-config local dev for WSL2. `portghost up` = `https://my-app.local`

Tired of `EADDRINUSE: Port 3000 already in use`? PortGhost gives every
project its own `.local` domain. No YAML. No ports. Auto-HTTPS.
Auto-cleanup of containers you forgot were running.

## What it actually does

- **No port collisions**: your project containers never bind to a host
  port at all. They live on a private Docker network, and one Caddy
  container routes `<folder-name>.local` → `container:port`. Run five
  Node apps at once; none of them ever fight over `:3000`.
- **No config files**: `portghost up` reads your repo (`Dockerfile`,
  `package.json`, `manage.py`, `requirements.txt`, `Gemfile`, `go.mod`)
  and figures out how to build and run it.
- **Real HTTPS**: a single `mkcert`-issued wildcard cert for `*.local`
  covers every project, trusted by your local browser, no warnings.
- **Zombie containers can't happen**: a cron job checks Caddy's own
  access logs every 5 minutes. No real HTTP traffic to a domain for 60
  minutes → the container is killed and the route is torn down.

## Architecture

```
 browser --https://myapp.local--> Caddy (only thing bound to 80/443)
                                     |
                         docker network "portghost"
                                     |
                          portghost-myapp:3000
```

State lives in `~/.portghost/state.json`. Per-project Caddy routes live in
`~/.portghost/sites-enabled/*.caddy` and are hot-reloaded — no downtime for
other projects when you start or stop one.

## Requirements

- WSL2 on Windows, Ubuntu 22.04 or 24.04
- Docker Desktop with WSL2 integration enabled for this distro
- `bash` (PortGhost itself is a Bash-only tool in v1.0)

## Getting started

1. Open your Ubuntu WSL terminal.
2. Confirm Docker works:

```bash
command -v docker >/dev/null && docker version >/dev/null
```

3. Install PortGhost:

```bash
curl -sSL https://raw.githubusercontent.com/USERNAME/portghost/main/install.sh | bash
```

> Replace `USERNAME` with your GitHub username if you host this project in your own repository.

4. Apply the one-time WSL network fix:

```bash
sudo tee /etc/wsl.conf <<'EOF'
[network]
generateResolvConf = false
EOF

wsl --shutdown
```

Then reopen your terminal and run:

```bash
echo 'nameserver 127.0.0.1' | sudo tee /etc/resolv.conf
```

## 1-Command Install

```bash
curl -sSL https://raw.githubusercontent.com/USERNAME/portghost/main/install.sh | bash
```

This installs `jq`, `mkcert`, and `dnsmasq` if missing, generates a trusted
wildcard cert, starts the Caddy router, and registers the janitor cron job.
It prints one manual, one-time WSL2 networking step at the end, because
Windows requires `wsl --shutdown` to pick up the `*.local` DNS config.

## Usage

```bash
cd ~/projects/my-app
portghost up
# ✅ my-app -> https://my-app.local

portghost ls
# NAME       DOMAIN            STATUS    IDLE
# my-app     my-app.local      running   2m

portghost logs my-app
portghost down my-app
portghost doctor      # sanity-check the whole install
```

## Running from source

If you want to try PortGhost directly from this repo without installing it system-wide:

```bash
cd /path/to/portghost
./bin/portghost help
```

If the CLI cannot find `lib/detect.sh`, install PortGhost or set:

```bash
export PORTGHOST_LIB_DIR="$(pwd)/lib"
```

Walk away for an hour without touching `my-app.local` in a browser, and the
janitor removes the container and its route automatically. Come back and
run `portghost up` again — it's back in seconds.

## Supported stacks (v1.0 auto-detection)

| Signal file(s)                    | Runs as                          |
|-----------------------------------|-----------------------------------|
| `Dockerfile`                      | `docker build` + `docker run`     |
| `package.json`                    | Node 20 (`npm`/`yarn`/`pnpm`)     |
| `manage.py`                       | Django dev server                 |
| `requirements.txt` / `pyproject.toml` | Flask / FastAPI / plain Python |
| `Gemfile`                         | Rails or plain Ruby               |
| `go.mod`                          | `go run .`                        |

## Uninstall

```bash
curl -sSL https://raw.githubusercontent.com/YOURNAME/portghost/main/uninstall.sh | bash
```

## Known limitations (v1.0)

- `.local` is technically reserved for mDNS/Bonjour — this works fine in
  practice for local dev on WSL2, but don't ship it near a real mDNS setup.
- Stack detection is heuristic; multi-service repos (e.g. separate
  frontend/backend folders) need `portghost up` run in each folder.
- Bash + Docker only. No native Windows or macOS support in v1.0.

## License

MIT — see [LICENSE](LICENSE).
