# Claude Code Remote Control for x70view

This optional service runs in the [personal Linux VM](../codex-thread-bridge/README.md#dedicated-linux-vm-on-macos).
It uses the VM user's own Claude subscription login. Keep Claude's credentials,
settings and workspace trust on the VM and out of dotfiles.

## Setup

Setup installs [Anthropic's native Claude Code](https://code.claude.com/docs/en/setup)
in `~/.local/bin` on the latest channel. The x70view checkout still uses mise
for its own tools. Have curl, a working `~/src/x70view` checkout and a GitHub
CLI login available. Include
`bin` and `config/claude-remote-control` in a sparse dotfiles checkout.
Run from a terminal in the VM as the user who owns the checkout.

```sh
~/.dotfiles/bin/claude-remote-setup
```

On first use, sign in through Claude.ai, review the workspace trust and
Remote Control prompts, then press Ctrl+C once the foreground server connects.
Setup hands it off to user systemd. Lingering keeps the service available
across logout and reboot while the VM is running. If the host requires
administrator privileges for lingering, enable it during VM provisioning
as described in the VM guide.

For provisioning before login, `--install-only` installs the CLI, units and
update timer. Repeat setup after provisioning to finish sign-in and start
the server. Repeating setup leaves a running server in place. Restart it
when idle to pick up changes to the service definition.

## Use and maintenance

Open the Code tab in Claude or [Claude Code on the web](https://claude.ai/code)
and select the VM's x70view folder under Remote Control. Sessions start on
demand directly in `~/src/x70view`. They share the checkout, including its
current branch and local edits. The service creates no conversation at boot.
New sessions use Opus 5.6 with high effort and
`bypassPermissions`. They can edit files and run commands with the VM user's
access without routine approval prompts. These defaults apply to this
Remote Control server only. Keep the installed settings outside the project.
Restart the idle server after changing the settings file, since Claude reads
it once at startup.

Claude's built-in automatic updates are enabled. A running server needs a
restart to pick up a new binary. Every six hours, the timer runs the native
`claude update` command when idle. It checks for sessions again before
restarting and only restarts a running server whose executable differs from
the native launcher target. A stopped server stays stopped.

```sh
~/.local/bin/claude doctor
systemctl --user status com.dotfiles.claude-remote-control.service
systemctl --user list-timers 'com.dotfiles.claude*'
systemctl --user start com.dotfiles.claude-remote-control-update.service
bash ~/.dotfiles/config/claude-remote-control/test-update.sh
```

To disable both startup and updates, stop the units when sessions are idle.

```sh
systemctl --user disable --now com.dotfiles.claude-remote-control.service com.dotfiles.claude-remote-control-update.timer
```
