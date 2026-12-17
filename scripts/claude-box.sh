#!/usr/bin/env bash
#
# claude-box: run claude-code in a docker container that can only see the
# current directory.
#
# Set up (symlinks this script to ~/.local/bin/claude-box):
#     ./scripts/claude-box.sh install
#
# Then, from any directory you want claude-code to have access to:
#     claude-box
#
# Run `claude-box help` for all commands.

set -euo pipefail

# --- Configuration -----------------------------------------------------------

IMAGE="claude-box"
VOLUME="claude-config"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
LINK="$BIN_DIR/claude-box"

MARK_START="# >>> claude-box >>>"
MARK_END="# <<< claude-box <<<"

# Find the real location of this script, following symlinks (such as the one
# in ~/.local/bin), so we can find the Dockerfile in the repo root. This loop
# is used instead of `readlink -f`, which older macOS versions don't have.
resolve_script() {
    local src="${BASH_SOURCE[0]}" dir
    while [ -L "$src" ]; do
        dir="$(cd -P "$(dirname "$src")" && pwd)"
        src="$(readlink "$src")"
        case "$src" in /*) ;; *) src="$dir/$src" ;; esac
    done
    echo "$(cd -P "$(dirname "$src")" && pwd)/$(basename "$src")"
}
SCRIPT="$(resolve_script)"
REPO_DIR="$(cd "$(dirname "$SCRIPT")/.." && pwd -P)"

# --- Commands ----------------------------------------------------------------

usage() {
    cat <<EOF
Usage: claude-box [command] [claude args...]

Starts claude-code in a container with access to only the current directory.
The image is built automatically the first time you run it.

Commands:
  (none)              Start claude-code in the current directory. Any extra
                      arguments are passed to claude (e.g. claude-box --continue)
  rebuild, update     Rebuild the image to get the latest claude-code version
  install             Add the claude-box command to $BIN_DIR
  uninstall [--purge] Remove the image and the claude-box command.
                      --purge also deletes the '$VOLUME' volume
                      (your login, settings and history)
  help                Show this message

Use 'claude-box -- <args>' to pass arguments that match a command name above
straight to claude (e.g. claude-box -- --help).
EOF
}

run() {
    require_docker

    # Mounting / or your home directory defeats the purpose of the sandbox.
    # Compare resolved paths so a symlink to / or $HOME doesn't slip past.
    local real_pwd real_home
    real_pwd="$(pwd -P)"
    real_home="$(cd "$HOME" 2>/dev/null && pwd -P || echo "$HOME")"
    if [ "$real_pwd" = "/" ]; then
        cat >&2 <<EOF
claude-box: WARNING: the current directory is the root of your file system (/).
claude-box: Continuing will mount your ENTIRE file system into the container,
claude-box: giving claude-code access to every file on this computer. That
claude-box: defeats the whole point of claude-box, which exists to keep
claude-box: claude-code away from files outside your project.
EOF
        confirm "Mount your entire file system anyway?" || die "aborted"
    elif [ "$real_pwd" = "$real_home" ]; then
        confirm "You are about to give claude-code access to your whole home directory ('$PWD'). Continue?" || die "aborted"
    fi

    if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
        echo "claude-box: image '$IMAGE' not found, building it (only needed once)..."
        build || die "build failed"
    fi

    # Mount at /workspace/<dir name> instead of plain /workspace. claude-code
    # keys its per-project memory and history on the working directory, so
    # this keeps each project's chats separate instead of all sharing one.
    local name
    name="$(basename "$PWD")"
    [ "$PWD" = "/" ] && name="root"
    local workdir="/workspace/$name"

    # exec replaces this script with docker so signals and exit codes pass
    # straight through.
    exec docker run -it --rm \
        --cap-drop=ALL \
        --security-opt no-new-privileges \
        -v "$VOLUME":/home/dev/.claude \
        -v "$PWD":"$workdir" \
        -w "$workdir" \
        -e CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
        "$IMAGE" claude "$@"
}

rebuild() {
    require_docker

    local old_id new_id
    old_id="$(docker image inspect -f '{{.Id}}' "$IMAGE" 2>/dev/null || true)"

    # --no-cache is required: otherwise docker reuses the cached layer that
    # downloaded claude-code and you get the same version again.
    echo "claude-box: rebuilding image '$IMAGE' with the latest claude-code..."
    build --pull --no-cache || die "build failed"

    # Remove the old, now untagged image so they don't pile up.
    new_id="$(docker image inspect -f '{{.Id}}' "$IMAGE" 2>/dev/null || true)"
    if [ -n "$old_id" ] && [ "$old_id" != "$new_id" ]; then
        docker rmi "$old_id" >/dev/null 2>&1 ||
            echo "claude-box: could not remove the old image (still in use?). Run 'docker image prune' later."
    fi
    echo "claude-box: done"
}

install() {
    mkdir -p "$BIN_DIR"

    if [ -L "$LINK" ] && [ "$(readlink "$LINK")" = "$SCRIPT" ]; then
        echo "claude-box: already installed at $LINK"
    elif [ -e "$LINK" ] || [ -L "$LINK" ]; then
        die "$LINK already exists and is not a link to this script. Remove it and run install again."
    else
        ln -s "$SCRIPT" "$LINK"
        echo "claude-box: installed $LINK -> $SCRIPT"
    fi

    # Make sure the bin directory is on PATH.
    case ":$PATH:" in
        *":$BIN_DIR:"*)
            echo "Run 'claude-box' from any directory to start."
            return
            ;;
    esac

    local rc
    rc="$(rc_file)"
    if [ -z "$rc" ]; then
        echo "claude-box: $BIN_DIR is not on your PATH. Add it in your shell's config, e.g. for fish:"
        echo "    fish_add_path $BIN_DIR"
        return
    fi

    if ! { [ -f "$rc" ] && grep -qF "$MARK_START" "$rc"; }; then
        {
            echo ""
            echo "$MARK_START"
            printf 'export PATH=%q:"$PATH"\n' "$BIN_DIR"
            echo "$MARK_END"
        } >>"$rc" || die "could not write to $rc"
        echo "claude-box: added $BIN_DIR to your PATH in $rc"
    fi
    echo "Open a new terminal, then run 'claude-box' from any directory to start."
}

uninstall() {
    local purge=0
    case "${1:-}" in
        "") ;;
        --purge) purge=1 ;;
        *) die "unknown option '$1'" ;;
    esac

    # Remove the image.
    if command -v docker >/dev/null 2>&1; then
        if docker image inspect "$IMAGE" >/dev/null 2>&1; then
            docker rmi "$IMAGE" >/dev/null ||
                die "could not remove image '$IMAGE'. Is a claude-box container still running?"
            echo "claude-box: removed image '$IMAGE'"
        fi

        if [ "$purge" -eq 1 ] && docker volume inspect "$VOLUME" >/dev/null 2>&1; then
            if docker volume rm "$VOLUME" >/dev/null; then
                echo "claude-box: removed volume '$VOLUME'"
            else
                echo "claude-box: could not remove volume '$VOLUME'" >&2
            fi
        fi
    else
        echo "claude-box: docker not found, skipping image removal" >&2
    fi

    # Remove the symlink, but only if it is ours.
    if [ -L "$LINK" ] && [ "$(readlink "$LINK")" = "$SCRIPT" ]; then
        rm -f "$LINK"
        echo "claude-box: removed $LINK"
    fi

    # Remove the PATH line, if install added one.
    local rc
    for rc in "$HOME/.bashrc" "${ZDOTDIR:-$HOME}/.zshrc"; do
        remove_rc_block "$rc"
    done

    if [ "$purge" -eq 0 ]; then
        echo "claude-box: kept volume '$VOLUME' (login, settings, history)."
        echo "            Use 'claude-box uninstall --purge' or 'docker volume rm $VOLUME' to delete it."
    fi
    echo "claude-box: uninstalled. You can now delete $REPO_DIR if you no longer need it."
}

# --- Helpers -----------------------------------------------------------------

# Build the image. The container user gets your UID/GID so files claude
# creates in your project are owned by you on the host. Extra arguments are
# passed to `docker build`.
build() {
    local uid gid
    uid="$(id -u)"
    gid="$(id -g)"
    # Never create a root-equivalent user in the container.
    if [ "$uid" -eq 0 ]; then
        uid=1000
        gid=1000
    fi
    docker build "$@" \
        --build-arg UID="$uid" \
        --build-arg GID="$gid" \
        -t "$IMAGE" "$REPO_DIR"
}

# RC file for the user's login shell, or nothing for unsupported shells.
rc_file() {
    case "$(basename "${SHELL:-bash}")" in
        bash) echo "$HOME/.bashrc" ;;
        zsh)  echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    esac
}

# Delete the claude-box block from an RC file, leaving everything else as is.
remove_rc_block() {
    local rc="$1" tmp
    { [ -f "$rc" ] && grep -qF "$MARK_START" "$rc"; } || return 0

    tmp="$(mktemp)"
    # Also drop the blank line that install puts before the block.
    awk -v start="$MARK_START" -v end="$MARK_END" '
        $0 == start { skip = 1; blank = 0; next }
        $0 == end   { skip = 0; next }
        skip        { next }
        /^$/        { blank++; next }
        { while (blank > 0) { print ""; blank-- } print }
        END { if (!skip) while (blank > 0) { print ""; blank-- } }
    ' "$rc" >"$tmp"
    cat "$tmp" >"$rc" # write in place so symlinks/permissions are kept
    rm -f "$tmp"
    echo "claude-box: removed PATH entry from $rc"
}

require_docker() {
    command -v docker >/dev/null 2>&1 || die "docker is not installed or not in your PATH"
}

confirm() {
    local reply
    read -r -p "$1 [y/N] " reply || return 1
    case "$reply" in
        [yY] | [yY][eE][sS]) return 0 ;;
        *) return 1 ;;
    esac
}

die() {
    echo "claude-box: $*" >&2
    exit 1
}

# --- Main --------------------------------------------------------------------

case "${1:-}" in
    help | -h | --help) usage ;;
    install)            install ;;
    uninstall)          shift; uninstall "$@" ;;
    rebuild | update)   rebuild ;;
    --)                 shift; run "$@" ;;
    *)                  run "$@" ;;
esac
