#!/bin/bash
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")" && pwd)
cd "$root"

port=18766
import_legacy=0
no_browser=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --port)
            if [[ $# -lt 2 ]]; then
                printf 'Missing value for --port.\n' >&2
                exit 2
            fi
            port="$2"
            shift 2
            ;;
        --port=*)
            port="${1#--port=}"
            shift
            ;;
        --import-legacy)
            import_legacy=1
            shift
            ;;
        --no-browser)
            no_browser=1
            shift
            ;;
        *)
            printf 'Usage: %s [--port N] [--import-legacy] [--no-browser]\n' "$0" >&2
            exit 2
            ;;
    esac
done

node_cmd=${GOOFY_NODE:-node}
if ! command -v "$node_cmd" >/dev/null 2>&1; then
    printf 'Install Node.js 22+ or set GOOFY_NODE to its executable.\n' >&2
    exit 1
fi

if [[ ! -d node_modules ]]; then
    npm ci --no-fund --no-audit
fi
if [[ ! -f apps/api/dist/index.js ]]; then
    npm run build:prod
fi
if [[ "$import_legacy" -eq 1 ]]; then
    npm run import:legacy
fi

export APP_MODE=local
export HOST=127.0.0.1
export PORT="$port"

"$node_cmd" apps/api/dist/index.js &
server_pid=$!

cleanup() {
    if kill -0 "$server_pid" >/dev/null 2>&1; then
        kill -TERM "$server_pid" >/dev/null 2>&1 || true
        wait "$server_pid" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT INT TERM

url="http://127.0.0.1:${port}/"
ready=0
for _ in $(seq 1 150); do
    if ! kill -0 "$server_pid" >/dev/null 2>&1; then
        wait "$server_pid"
        exit $?
    fi
    if "$node_cmd" -e "fetch('http://127.0.0.1:${port}/readyz').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))" >/dev/null 2>&1; then
        ready=1
        break
    fi
    sleep 0.2
done

if [[ "$ready" -ne 1 ]]; then
    printf 'Timed out waiting for %sreadyz\n' "$url" >&2
    exit 1
fi

printf 'Goofy Mendeleev Prod ready at %s\n' "$url"
if [[ "$no_browser" -eq 0 ]] && [[ $(uname -s) == Darwin ]]; then
    open "$url"
fi

wait "$server_pid"
