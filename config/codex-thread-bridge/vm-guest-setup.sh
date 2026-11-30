#!/bin/sh
# Run inside the isolated Ubuntu ARM64 guest, never on the macOS host.
set -eu
[ "$(uname -s)" = Linux ] && [ "$(uname -m)" = aarch64 ] || {
    echo "This bootstrap requires an isolated Linux ARM64 guest" >&2
    exit 1
}
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:/usr/local/bin:/usr/bin:/bin"
config_dir="${DOTFILES:-$HOME/.dotfiles}/config/codex-thread-bridge"
mkdir -p "$HOME/.local/bin"
if [ ! -x "$HOME/.local/bin/mise" ]; then
    temporary="$(mktemp -d)"
    trap 'rm -r "$temporary"' EXIT
    curl --fail --location --retry 3 \
        https://github.com/jdx/mise/releases/download/v2026.8.3/mise-v2026.8.3-linux-arm64.tar.xz \
        --output "$temporary/mise.tar.xz"
    printf '%s  %s\n' 3a6f03a30168c68a384c366d023f6b0daacdb11bfafeebe18caa0f1870616a91 \
        "$temporary/mise.tar.xz" | sha256sum --check
    tar -xJf "$temporary/mise.tar.xz" -C "$temporary" mise/bin/mise
    install -m 755 "$temporary/mise/bin/mise" "$HOME/.local/bin/mise"
fi
mise trust "$config_dir/mise.toml"
mise -C "$config_dir" install
mise use --global --fuzzy codex@latest
codex="$(command -v codex)"
primary="${CODEX_THREAD_BRIDGE_DEFAULT_HOME:-$HOME/.codex-personal}"
# A preallocated filesystem keeps login refresh writes working when the root disk fills.
image=/var/lib/codex-protected/codex-personal.img
if ! mountpoint -q "$primary"; then
    if [ -d "$primary" ] && [ -n "$(ls -A "$primary")" ]; then
        echo "$primary has files but is not mounted from $image; move them onto the image first" >&2
        exit 1
    fi
    if ! sudo test -e "$image"; then
        sudo install -d -m 700 "$(dirname "$image")"
        sudo dd if=/dev/zero of="$image" bs=1M count=1024 conv=fsync status=none
        sudo chmod 600 "$image"
        sudo mkfs.ext4 -q -m 0 -E nodiscard -L codex-personal "$image"
        # mkfs punches holes while zeroing inode tables.
        sudo fallocate -l 1GiB "$image"
    fi
    if ! grep -qF " $primary ext4 " /etc/fstab; then
        echo "$image $primary ext4 loop,nodiscard,noatime,nofail,X-fstrim.notrim,x-systemd.before=user@$(id -u).service 0 2" \
            | sudo tee -a /etc/fstab >/dev/null
        sudo systemctl daemon-reload
    fi
    mkdir -p "$primary"
    sudo mount "$primary"
    sudo chown "$(id -u):$(id -g)" "$primary"
fi
mkdir -p "$primary"
chmod 700 "$primary"
if [ ! -e "$primary/config.toml" ]; then
    (umask 077; printf 'cli_auth_credentials_store = "file"\n' > "$primary/config.toml")
fi
CODEX_THREAD_BRIDGE_DEFAULT_HOME="$primary" CODEX_THREAD_BRIDGE_CODEX="$codex" \
    "$config_dir/../../bin/codex-bridge-setup" --service --no-remote --project "$HOME/.dotfiles"
if CODEX_HOME="$primary" "$codex" login status >/dev/null 2>&1; then
    echo "Personal source is already authenticated."
else
    echo "Authenticate with: CODEX_HOME=\"$primary\" \"$codex\" login --device-auth"
fi
echo "Then run: ~/.local/bin/codex-bridge enable-remote"
