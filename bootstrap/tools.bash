inject_bashrc() {
    local bashrc_init="$HOME/.bashrc.d/init.sh"
    local bashrc="$HOME/.bashrc"
    
    grep -q "\. $bashrc_init" "$bashrc" || {
        echo ". $bashrc_init" >> "$bashrc"
        echo "Added . $bashrc_init to the end of .bashrc"
    }
}

inject_zshrc() {
    local bashrc_init="$HOME/.bashrc.d/init.sh"
    local zshrc="$HOME/.zshrc"

    grep -q "\. $bashrc_init" "$zshrc" || {
        echo ". $bashrc_init" >> "$zshrc"
        echo "Added . $bashrc_init to the end of .zshrc"
    }
}

matches_any() {
    local target="$1"
    shift
    printf '%s\n' "$@" | grep -Fxq "$target"
}

_slink_count=0

slink() {
    local target="$1"
    local link_name="$2"

    # Refuse to create broken symlinks
    if [[ ! -e "$target" ]]; then
        warn "slink: target does not exist, skipping: $target"
        return 1
    fi

    mkdir -p "$(dirname "$link_name")"

    # Already correct: symlink pointing to the right place, or hardlink (same inode)
    if [[ -L "$link_name" && "$(readlink -f "$link_name")" == "$(readlink -f "$target")" ]]; then
        _slink_count=$((_slink_count + 1))
        return 0
    fi
    if [[ -f "$link_name" && ! -L "$link_name" && -f "$target" && ! -L "$target" ]]; then
        if [[ "$(stat -c %i "$link_name")" == "$(stat -c %i "$target")" ]]; then
            _slink_count=$((_slink_count + 1))
            return 0
        fi
    fi

    # Back up existing regular files/dirs (not symlinks) before overwriting.
    #
    # Only warn if the move actually happened. It does NOT always happen, and
    # that is by design: callers may pass a directory link_name with a trailing
    # slash (e.g. `slink "$P/ghostty" "$HOME/.config/"`), relying on `ln -s`
    # putting the link *inside* that directory. For those, $backup lands under
    # $link_name itself and mv correctly refuses — "cannot move to a
    # subdirectory of itself". Reporting a backup there is a false success.
    #
    # Do NOT "fix" this by stripping the trailing slash. That would make the mv
    # succeed and quietly relocate the caller's whole ~/.config. The slash is
    # load-bearing.
    if [[ -e "$link_name" && ! -L "$link_name" ]]; then
        local backup="${link_name}.bak.$(date +%s)"
        if mv "$link_name" "$backup" 2>/dev/null; then
            warn "slink: backed up $link_name → $backup"
        fi
    fi

    ln -sfn "$target" "$link_name"
    _slink_count=$((_slink_count + 1))
}

slink_reset() { _slink_count=0; }

# spoint TARGET DEST — install a hyprlang pointer file (`source = TARGET`) at
# DEST instead of a symlink. Omarchy's refresh/migrations `cp -f` stock files
# over ~/.config/hypr/*; through a symlink that write lands IN THE REPO. With a
# pointer only the pointer is lost (repo stays safe), and the next bootstrap
# (hai-os runs one after every omarchy-update) restores it. Same idea as the
# tmux pointer in slinks.bash. Only for files Hyprland itself sources.
spoint() {
    local target="$1"
    local dest="$2"

    if [[ ! -f "$target" ]]; then
        warn "spoint: target does not exist, skipping: $target"
        return 1
    fi
    mkdir -p "$(dirname "$dest")"

    # Never write through an existing link — drop it first.
    [[ -L "$dest" ]] && rm -f "$dest"
    if [[ -f "$dest" ]] && ! grep -q '^# dotfiles-managed pointer' "$dest"; then
        cp -a "$dest" "$dest.bak.$(date +%s)"
    fi
    {
        echo "# dotfiles-managed pointer — real config lives in the repo."
        echo "# Omarchy may overwrite THIS file (repo stays safe); re-run bootstrap to restore."
        echo "source = $target"
    } > "$dest"
    _slink_count=$((_slink_count + 1))
}

# release_link DEST — dotfiles no longer owns DEST. If it is still a symlink
# into the dotfiles tree, replace it with a plain copy of what it pointed at, so
# nothing changes on screen but the next writer (Omarchy, hai-os) writes a
# local file instead of the repo.
release_link() {
    local dest="$1"
    [[ -L "$dest" ]] || return 0
    local real
    real="$(readlink -f "$dest")"
    [[ "$real" == "$DOTFILES"/* && -f "$real" ]] || return 0
    rm -f "$dest" && cp "$real" "$dest"
}

copy_root () {
    local source="$1"
    local dest="$2"
    sudo mkdir -p "$dest"
    sudo cp "$source" "$dest"
    sudo chown root:root "$dest"
    sudo chmod 644 "$dest"
}
