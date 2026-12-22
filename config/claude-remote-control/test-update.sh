#!/bin/bash
# Run the updater against shell functions so no live unit or install changes.
set -euo pipefail
cd "$(dirname "$0")"
unit_name=com.dotfiles.claude-remote-control.service
systemctl() {
    case "$*" in
        "--user show $unit_name --property=MainPID --value") echo "$server" ;;
        "--user try-restart $unit_name") echo restarted ;;
        *) return 2 ;;
    esac
}
pgrep() {
    [[ "$*" == "-P $server" ]] || return 2
    [[ "$busy" == yes ]]
}
mise() {
    case "$*" in
        "upgrade --global claude-code")
            echo checked
            busy=$after_download
            return "$upgrade_status" ;;
        "which claude") echo "$candidate" ;;
        *) return 2 ;;
    esac
}
expect() {
    local actual
    actual=$(source ./update.sh)
    if [[ "$actual" != "$1" ]]; then
        echo "Expected '$1', got '$actual'" >&2
        exit 1
    fi
}
server=$$
busy=no
after_download=no
upgrade_status=0
candidate=/bin/bash
# A running Bash process stands in for a server already on the current binary.
expect "checked
$(/bin/bash --version)"
candidate=/bin/true
version=$(/bin/true --version)
expect "checked
$version
restarted"
server=0
expect "checked
$version"
server=$$
deferred='Remote Control has child processes. Deferring until the next check.'
busy=yes
expect "$deferred"
busy=no
after_download=yes
expect "checked
$version
$deferred"
after_download=no
upgrade_status=42
set +e
(source ./update.sh) >/dev/null
status=$?
set -e
[[ "$status" == 42 ]]
