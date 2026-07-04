#!/usr/bin/env bash
# lib/detect.sh — sniffs the current directory and decides how to run it.
# Sets globals: STACK IMAGE INSTALL_CMD START_CMD PORT
# Called by `bin/portghost up` from inside the target project directory.

detect_stack() {
	STACK="" IMAGE="" INSTALL_CMD="" START_CMD="" PORT=""

	# --- Dockerfile wins outright: the user already told us exactly how to build/run.
	if [[ -f Dockerfile ]]; then
		STACK="docker"
		PORT="$(grep -iE '^[[:space:]]*EXPOSE' Dockerfile | head -1 | awk '{print $2}' | cut -d/ -f1)"
		PORT="${PORT:-3000}"
		return 0
	fi

	# --- Node.js
	if [[ -f package.json ]]; then
		STACK="node"
		IMAGE="node:20-alpine"

		if [[ -f pnpm-lock.yaml ]]; then
			INSTALL_CMD="corepack enable && pnpm install"
			HAS_DEV=$(grep -c '"dev"' package.json || true)
			START_CMD=$([[ "$HAS_DEV" -gt 0 ]] && echo "pnpm dev -- --host" || echo "pnpm start")
		elif [[ -f yarn.lock ]]; then
			INSTALL_CMD="yarn install"
			HAS_DEV=$(grep -c '"dev"' package.json || true)
			START_CMD=$([[ "$HAS_DEV" -gt 0 ]] && echo "yarn dev --host" || echo "yarn start")
		else
			INSTALL_CMD="npm install"
			HAS_DEV=$(grep -c '"dev"' package.json || true)
			START_CMD=$([[ "$HAS_DEV" -gt 0 ]] && echo "npm run dev -- --host" || echo "npm start")
		fi

		if grep -q '"next"' package.json; then PORT=3000
		elif grep -q '"vite"' package.json; then PORT=5173
		elif grep -q '"@sveltejs/kit"' package.json; then PORT=5173
		elif grep -q '"nuxt"' package.json; then PORT=3000
		else PORT=3000
		fi
		return 0
	fi

	# --- Django (checked before generic python, manage.py is a strong signal)
	if [[ -f manage.py ]]; then
		STACK="django"
		IMAGE="python:3.12-slim"
		INSTALL_CMD="pip install -q -r requirements.txt 2>/dev/null || true"
		START_CMD="python manage.py runserver 0.0.0.0:8000"
		PORT=8000
		return 0
	fi

	# --- Generic Python (Flask / FastAPI / plain script)
	if [[ -f requirements.txt || -f pyproject.toml ]]; then
		STACK="python"
		IMAGE="python:3.12-slim"
		if [[ -f pyproject.toml ]]; then
			INSTALL_CMD="pip install -q ."
		else
			INSTALL_CMD="pip install -q -r requirements.txt"
		fi

		if grep -rqE 'uvicorn|fastapi' requirements.txt pyproject.toml 2>/dev/null; then
			ENTRY_FILE=$(ls main.py app.py 2>/dev/null | head -1)
			ENTRY="${ENTRY_FILE%.py}"
			ENTRY="${ENTRY:-main}"
			START_CMD="pip install -q uvicorn fastapi >/dev/null 2>&1; uvicorn ${ENTRY}:app --host 0.0.0.0 --port 8000"
			PORT=8000
		elif grep -rqE 'flask' requirements.txt pyproject.toml 2>/dev/null; then
			ENTRY_FILE=$(ls app.py main.py 2>/dev/null | head -1)
			ENTRY_FILE="${ENTRY_FILE:-app.py}"
			START_CMD="flask --app ${ENTRY_FILE} run --host 0.0.0.0 --port 5000"
			PORT=5000
		else
			ENTRY_FILE=$(ls main.py app.py 2>/dev/null | head -1)
			ENTRY_FILE="${ENTRY_FILE:-main.py}"
			START_CMD="python ${ENTRY_FILE}"
			PORT=8000
		fi
		return 0
	fi

	# --- Ruby / Rails
	if [[ -f Gemfile ]]; then
		STACK="ruby"
		IMAGE="ruby:3.3-slim"
		INSTALL_CMD="bundle install --quiet"
		if grep -q 'rails' Gemfile; then
			START_CMD="bundle exec rails server -b 0.0.0.0 -p 3000"
			PORT=3000
		else
			START_CMD="bundle exec ruby app.rb -o 0.0.0.0 -p 4567"
			PORT=4567
		fi
		return 0
	fi

	# --- Go
	if [[ -f go.mod ]]; then
		STACK="go"
		IMAGE="golang:1.22-alpine"
		INSTALL_CMD="go mod download"
		START_CMD="go run ."
		PORT=8080
		return 0
	fi

	echo "portghost: could not detect a stack in $(pwd)" >&2
	echo "portghost: looked for Dockerfile, package.json, manage.py, requirements.txt/pyproject.toml, Gemfile, go.mod" >&2
	return 1
}
