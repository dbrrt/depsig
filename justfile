# Local tasks for depsig. Zig 0.17.0 is required.

export PATH := env_var("HOME") / ".local/zig/0.17.0" + ":" + env_var("PATH")

# Start the API and the projects UI.
# The first boot stores `token` as the operator credential. Later boots keep that file.
dev db="depsig.sqlite" listen="127.0.0.1:9999" token="operator-token-for-local-run" ui_port="3000":
    #!/usr/bin/env bash
    set -euo pipefail
    ver="$(zig version)"
    if [ "$ver" != "0.17.0" ]; then
        echo "depsig needs Zig 0.17.0, found ${ver}" >&2
        exit 1
    fi
    set -m
    echo "DB   {{db}}"
    echo "API  http://{{listen}}"
    echo "UI   http://127.0.0.1:{{ui_port}}"
    DEPSIG_DB="{{db}}" DEPSIG_LISTEN="{{listen}}" DEPSIG_OPERATOR_TOKEN="{{token}}" zig build run &
    api_pid=$!
    cleanup() {
        kill -- -"$api_pid" 2>/dev/null || kill "$api_pid" 2>/dev/null || true
        wait "$api_pid" 2>/dev/null || true
    }
    trap cleanup EXIT INT TERM
    listen="{{listen}}"
    host="${listen%:*}"
    port="${listen##*:}"
    if [ "$host" = "0.0.0.0" ]; then host="127.0.0.1"; fi
    for _ in $(seq 1 50); do
        if (echo >/dev/tcp/"$host"/"$port") >/dev/null 2>&1; then
            break
        fi
        if ! kill -0 "$api_pid" 2>/dev/null; then
            echo "API failed to start" >&2
            exit 1
        fi
        sleep 0.2
    done
    cd web
    DEPSIG_API="http://{{listen}}" pnpm dev --host 127.0.0.1 --port "{{ui_port}}"

# Start the projects UI. The API stays on 127.0.0.1:9999.
ui port="3000":
    #!/usr/bin/env bash
    set -euo pipefail
    cd web
    DEPSIG_API="${DEPSIG_API:-http://127.0.0.1:9999}" pnpm dev --host 127.0.0.1 --port {{port}}

# Print CycloneDX JSON for a manifest. `-` reads stdin: just import -- -
import file:
    zig build run -- import {{file}}

# Run the test suite.
test:
    #!/usr/bin/env bash
    set -euo pipefail
    ver="$(zig version)"
    if [ "$ver" != "0.17.0" ]; then
        echo "depsig needs Zig 0.17.0, found ${ver}" >&2
        exit 1
    fi
    zig build test
