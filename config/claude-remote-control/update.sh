#!/bin/bash
set -euo pipefail
unit=com.dotfiles.claude-remote-control.service

# Sessions are children of the server. Check again after the download
# in case a session started meanwhile.
check_idle() {
    local result
    pid=$(systemctl --user show "$unit" --property=MainPID --value)
    if [[ "$pid" == 0 ]]; then return; fi
    if pgrep -P "$pid" >/dev/null; then
        echo 'Remote Control has child processes. Deferring until the next check.'
        exit 0
    else
        # Only a "no matches" result is safe to treat as idle.
        result=$?
        if [[ "$result" != 1 ]]; then exit "$result"; fi
    fi
}

update_cli() {
    "$1" update || return $?
    "$1" --version
}

update_server() {
    local binary=$1 pid
    check_idle
    update_cli "$binary" || return $?
    check_idle
    if [[ "$pid" != 0 && ! "/proc/$pid/exe" -ef "$binary" ]]; then
        systemctl --user try-restart "$unit"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    update_server "$HOME/.local/bin/claude"
fi
