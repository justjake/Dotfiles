#!/bin/bash
# Run the updater against shell functions so no live unit or install changes.
set -euo pipefail
cd "$(dirname "$0")"
source ./update.sh
systemctl() {
    case "$*" in
        "--user show $unit --property=MainPID --value") echo "$server" ;;
        "--user try-restart $unit") echo restarted ;;
        *) return 2 ;;
    esac
}
pgrep() {
    [[ "$*" == "-P $server" ]] || return 2
    [[ "$busy" == yes ]]
}
update_cli() {
    [[ "$1" == "$candidate" ]] || return 2
    echo checked
    busy=$after_download
    return "$upgrade_status"
}
expect() {
    local actual
    actual=$(update_server "$candidate")
    if [[ "$actual" != "$1" ]]; then
        echo "Expected '$1', got '$actual'" >&2
        exit 1
    fi
}
server=$$
busy=no
after_download=no
upgrade_status=0
# The running Bash process stands in for a server on the current binary.
candidate=/bin/bash
expect "checked"
candidate=/bin/true
expect "checked
restarted"
server=0
expect "checked"
server=$$
deferred='Remote Control has child processes. Deferring until the next check.'
busy=yes
expect "$deferred"
busy=no
after_download=yes
expect "checked
$deferred"
after_download=no
upgrade_status=42
set +e
(update_server "$candidate") >/dev/null
status=$?
set -e
[[ "$status" == 42 ]]
