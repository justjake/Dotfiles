#!/usr/bin/env zsh
####
# Dotfiles/meta/install.sh
# simple script to link my dotfiles into $HOME
# @author Jake Teton-Landis <just.1.jake@gmail.com>
#
# Usage:
# ~/.dotfiles/meta/install.sh [EXTRAS...]
# where "extras" is any installation function defined here:
#   - dotfiles:       the base dotfiles & ~/.config
#   - submodules:     get all git submodules
#   - ssh-config:     link my ssh-config into ~/.ssh/config
#   - agent-skills:   link skills into ~/.codex/skills and ~/.claude/skills
  - rea-setup:      install REA via mise and register its MCP server with Codex and Claude Code
#   - codex-bridge:   install the isolated Codex worker server configuration
####

set -e

# where the dotfiles git repo is checked out to
DOTFILES_DIR="$HOME/.dotfiles"
BUNDLES_DIR="$HOME/bundles"
# list of files to link into homedir
DOTFILES=(
config
zshrc
zsh

gitconfig
gitignore_global

hgrc

bin
tmux.conf
screenrc

vim
vimrc

tmux.conf
tmux

editrc
)

# hide command output
alias -g no-output=">/dev/null 2>&1"

# same semantics as ln -s
# creates a new symlink at $2 that points to $1
# if $2 exists, then it is backed up using mv
function link-into-place () {
    local src="$1"
    local dst="$2"

    if [[ -e "$dst" ]]; then
        # file exists, move it out of the way by timestamp
        local ts=$(date +%Y-%m-%d.%H:%M:%S)
        local backup="$dst.bak-${ts}"

        echo "target $dst: Moving existing file '$dst' to '$backup'"
        mv "$dst" "$backup"
    fi

    echo "target $dst: Linking '$src' --> '$dst'"
    ln -sv "$src" "$dst"
}

# ssh
function ssh-config () {
    mkdir -p "$HOME/.ssh/"
    link-into-place "$DOTFILES_DIR/ssh_config" "$HOME/.ssh/config"
    chmod 0600 "$DOTFILES_DIR/ssh_config"
}

# git
function submodules () {
    if which git no-output; then
        pushd "$DOTFILES_DIR" no-output
        git submodule update --init --recursive
        popd no-output
    else
        echo "Cannot get submodules -- git not found"
    fi
}

function agent-skills () {
    local dir
    for dir in "$HOME/.codex/skills" "$HOME/.claude/skills"; do
        mkdir -p "$dir"
        for skill in "$DOTFILES_DIR"/skills/*(/N); do
            local target="$dir/${skill:t}"
            if [[ -e "$target" && "${target:A}" == "${skill:A}" ]]; then
                continue
            fi
            link-into-place "$skill" "$target"
        done
    done
}

# REA: install the mise-managed CLI, register its MCP server with Codex and
# Claude Code, and refresh the bundled skill. Provider tools such as Ghidra are
# picked up from the GHIDRA_INSTALL_DIR and JAVA_HOME [env] entries in
# config/mise/config.toml.
function rea-setup () {
    local rea_mise_dir="$DOTFILES_DIR/config/mise"
    mise -C "$rea_mise_dir" install
    mise -C "$rea_mise_dir" exec -- rea setup --yes --client codex --client claude_code
}

function codex-bridge () {
    "$DOTFILES_DIR/bin/codex-bridge-setup"
}

# desktop config
# DEPRECATED: just link the whole fucking thing
function desktop-config () {
    local desktop_config_dir="$HOME/.dotfiles/config"
    mkdir -p "$HOME/.config"

    pushd "$HOME" no-output
    for file_fullname in "$desktop_config_dir"/* ; do
	local file="$(basename "$file_fullname")"
        if [ ! -e "$HOME/.config/${file}" ]; then
            echo "Linked .dotfiles/config/${file} -> ~/.config/${file}"
            ln -s "$file_fullname" ".config/${file}"
        else
            echo "skipped because path exists: ~/.config/${file}"
        fi
    done
    popd no-output
}



# link basic files
dotfiles() {
    pushd "$HOME" no-output
    for file in "${DOTFILES[@]}"; do
        link-into-place ".dotfiles/${file}" ".${file}"
    done

    # bundles dir is defaulty sourced in zshrc.d/02_bundles.zsh
    mkdir -p -v "$BUNDLES_DIR"

    # link in node bundles on sytems with JS support
    link-into-place ".dotfiles/dotfiles-node" "$BUNDLES_DIR/dotfiles-node"
    agent-skills
    popd no-output
}

function js () {
}

function linuxbrew () {
    git clone "https://github.com/Homebrew/linuxbrew" "$BUNDLES_DIR/linuxbrew"
}

function vscode () {
  if [[ "$(uname)" =~ "Darwin" ]]; then
    link-into-place "$HOME/.dotfiles/config/Code/User" "$HOME/Library/Application Support/Code/User"
  fi
}


# make sure we param ok?
if [ -z "$*" ]; then
    echo "$0 - error.
Usage:
~/.dotfiles/meta/install.sh [MODULE...]
where 'MODULE' is any installation function defined here:
  - dotfiles:       the base dotfiles
  - submodules:     get all git submodules
  - ssh-config:     link my ssh-config into ~/.ssh/config
  - agent-skills:   link skills into ~/.codex/skills and ~/.claude/skills
  - rea-setup:      install REA via mise and register its MCP server with Codex and Claude Code
  - codex-bridge:   install the isolated Codex worker server configuration
  - desktop-config: links in XDG_DESKTOP settings in ~/.config
  - vscode:         links VS Code settings as appropriate
  - linuxbrew:      install linuxhomebrew"
    exit 1
fi

# and whatever else the user requests
for cmd in "$@"; do
    $cmd
done
