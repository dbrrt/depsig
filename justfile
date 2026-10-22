# Local tasks for depsig. Zig 0.17.0 is required.

export PATH := env_var("HOME") / ".local/zig/0.17.0" + ":" + env_var("PATH")

# Start the API and the projects UI under process-compose.
# The first boot stores `token` as the operator credential. Later boots keep that file.
# process-compose itself listens on 127.0.0.1:8090 (8080 is already taken).
# Attach the TUI with: process-compose attach --address 127.0.0.1 -p 8090
dev db="depsig.sqlite" listen="127.0.0.1:9999" token="operator-token-for-local-run" ui_port="3000":
    #!/usr/bin/env bash
    set -euo pipefail
    ver="$(zig version)"
    if [ "$ver" != "0.17.0" ]; then
        echo "depsig needs Zig 0.17.0, found ${ver}" >&2
        exit 1
    fi
    listen="{{listen}}"
    host="${listen%:*}"
    port="${listen##*:}"
    if [ "$host" = "0.0.0.0" ]; then host="127.0.0.1"; fi
    echo "DB   {{db}}"
    echo "API  http://${host}:${port}"
    echo "UI   http://127.0.0.1:{{ui_port}}"
    echo "PC   http://127.0.0.1:8090"
    export DEPSIG_DB="{{db}}"
    export DEPSIG_LISTEN="${host}:${port}"
    export DEPSIG_API_PORT="${port}"
    export DEPSIG_OPERATOR_TOKEN="{{token}}"
    export DEPSIG_API="http://${host}:${port}"
    export DEPSIG_UI_PORT="{{ui_port}}"
    exec process-compose up --address 127.0.0.1 --port 8090 -t=false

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
