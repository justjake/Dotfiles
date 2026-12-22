#!/bin/bash
set -euo pipefail
unit=com.dotfiles.claude-remote-control.service

# Worktree sessions are children of the server. Keep their CLI on disk
# and check again after the download in case a session started meanwhile.
check_idle() {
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

check_idle
mise upgrade --global claude-code
binary=$(mise which claude)
"$binary" --version
check_idle
if [[ "$pid" != 0 && ! "/proc/$pid/exe" -ef "$binary" ]]; then
    systemctl --user try-restart "$unit"
fi
