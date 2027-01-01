#!/usr/bin/env bash
# ================================================================
# CodeReady v2.3.8
# Developer Environment Setup Tool (Linux/macOS)
# https://github.com/bayramkotan/CodeReady
#
#   ./codeready.sh                     interactive menu
#   ./codeready.sh --help              every option
#
# How the file is laid out:
#   1. Settings and shared state      7. Uninstalling
#   2. Output                         8. Version lookup
#   3. Platform and detection         9. System scan
#   4. Running commands              10. Interactive menus
#   5. Package manager helpers       11. JSON for the GUI
#   6. Installing                    12. Command line
# What can be installed, and under which name, is in definitions.sh.
# ================================================================
set -uo pipefail

# Requires bash 4+ for associative arrays (definitions.sh)
if ((BASH_VERSINFO[0] < 4)); then
    for _b in /opt/homebrew/bin/bash /usr/local/bin/bash; do
        [[ -x "$_b" ]] && exec "$_b" "$0" "$@"
    done
    echo "CodeReady needs bash 4 or newer. On macOS: brew install bash" >&2
    exit 1
fi

# Started with sudo: carry on as the person who typed it. Otherwise Rust, nvm and
# friends land in root's home folder, and Homebrew and the AUR refuse to work.
# Steps that need administrator rights ask for them one at a time.
# CODEREADY_AS_ROOT=1 keeps root.
if [[ $EUID -eq 0 && -n "${SUDO_USER:-}" && "$SUDO_USER" != root && -z "${CODEREADY_AS_ROOT:-}" ]]; then
    exec sudo -H -u "$SUDO_USER" -- env ${CODEREADY_LOG:+"CODEREADY_LOG=$CODEREADY_LOG"} bash "$0" "$@"
fi

# ================================================================
# 1. SETTINGS AND SHARED STATE
# ================================================================
VERSION="2.3.8"
LOG_FILE="${CODEREADY_LOG:-$HOME/codeready_install.log}"

INSTALLED=()        # finished in this run
SKIPPED=()          # were already there
UNINSTALLED=()
FAILED=()
LAST_ERROR=""       # why the current item failed, in one sentence

DRY_RUN=0           # --dry-run: print the commands, run nothing
STREAM=0            # --stream: live output plus "@@" progress lines (GUI)
ASSUME_YES=0        # --yes: do not ask for confirmation
INTERACTIVE=0       # somebody is there to answer questions
[[ -t 0 && -t 1 ]] && INTERACTIVE=1

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
if [[ ! -f "$SCRIPT_DIR/definitions.sh" ]]; then
    echo "definitions.sh is missing. It belongs next to codeready.sh in $SCRIPT_DIR" >&2
    exit 1
fi
# shellcheck source=definitions.sh
source "$SCRIPT_DIR/definitions.sh"

# One private folder for everything temporary, removed on exit.
WORK_DIR=""
work_dir() { [[ -n "$WORK_DIR" ]] || WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/codeready.XXXXXX")"; }
cleanup() { [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]] && rm -rf -- "$WORK_DIR"; }
trap cleanup EXIT
trap 'exit 130' INT TERM

# Programs installed for one user live in these folders. A window opened from
# the desktop, or a command sent over SSH, does not have them on its PATH.
add_user_paths() {
    local d
    local dirs=("$HOME/.local/bin" "$HOME/bin" "$HOME/.cargo/bin" "$HOME/go/bin" "$HOME/.dotnet" "$HOME/.dotnet/tools"
        "$HOME/.bun/bin" "$HOME/.deno/bin" "$HOME/.fly/bin" "$HOME/.ghcup/bin" "$HOME/.juliaup/bin" "$HOME/.nimble/bin"
        "$HOME/.wasmtime/bin" "$HOME/.wasmer/bin" "$HOME/.pyenv/bin" "$HOME/.local/share/swiftly/bin"
        "$HOME/.local/share/coursier/bin" "$HOME/yandex-cloud/bin" "$HOME/miniconda3/condabin"
        "$HOME/.local/opt/go/bin" /usr/local/go/bin /usr/local/bin /snap/bin /opt/homebrew/bin /home/linuxbrew/.linuxbrew/bin)
    for d in "$HOME"/.sdkman/candidates/*/current/bin; do dirs+=("$d"); done
    # the newest Node.js that nvm has
    d=$(printf '%s\n' "$HOME"/.nvm/versions/node/*/bin | sort -V | tail -1)
    [[ -d "$d" ]] && dirs=("$d" "${dirs[@]}")
    for d in "${dirs[@]}"; do
        [[ -d "$d" && ":$PATH:" != *":$d:"* ]] && PATH="$PATH:$d"
    done
    export PATH
    hash -r
}
add_user_paths

# ================================================================
# 2. OUTPUT
# ================================================================
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; GRAY='\033[0;90m'; NC='\033[0m'; BOLD='\033[1m'
if [[ ! -t 1 || -n "${NO_COLOR:-}" || "${TERM:-dumb}" == "dumb" ]]; then
    RED=''; GREEN=''; YELLOW=''; CYAN=''; GRAY=''; NC=''; BOLD=''
fi
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
    *[Uu][Tt][Ff]*) S_OK='✓'; S_NO='✗'; S_GO='›'; S_BAR='─' ;;
    *)              S_OK='+'; S_NO='x'; S_GO='>'; S_BAR='-' ;;
esac

log()     { [[ $STREAM -eq 1 || $DRY_RUN -eq 1 ]] || printf '%s\n' "$*" >> "$LOG_FILE" 2>/dev/null || true; }
step()    { echo -e "  ${CYAN}${S_GO}${NC} $1"; }
good()    { echo -e "  ${GREEN}${S_OK}${NC} $1"; log "[OK] $1"; }
bad()     { echo -e "  ${RED}${S_NO}${NC} $1"; log "[FAIL] $1"; }
info()    { echo -e "    ${GRAY}$1${NC}"; }
warn()    { echo -e "  ${YELLOW}!${NC} $1"; log "[WARN] $1"; }
emit()    { [[ $STREAM -eq 1 ]] && printf '@@ %s\n' "$*"; return 0; }
rule()    { local i line=""; for ((i = 0; i < ${1:-62}; i++)); do line+="$S_BAR"; done; echo -e "  ${GRAY}${line}${NC}"; }
section() { echo ""; echo -e "  ${BOLD}$1${NC}"; rule; }

print_banner() {
    [[ -t 1 ]] && clear
    echo ""
    echo -e "  ${CYAN}<${GREEN}${S_OK}${CYAN}>${NC} ${BOLD}CodeReady${NC} ${GRAY}${VERSION}${NC}"
    echo -e "      ${GRAY}Developer environment setup for Linux and macOS${NC}"
}

# ask "Question?" y|n   -> true for yes. Without a terminal the answer is "no",
# so nothing optional happens behind the user's back.
ask() {
    local default="${2:-y}" hint="[Y/n]" answer
    [[ $ASSUME_YES -eq 1 ]] && return 0
    [[ $INTERACTIVE -eq 1 ]] || return 1
    [[ "$default" == n ]] && hint="[y/N]"
    read -rp "  ? $1 $hint " answer || return 1
    [[ "${answer:-$default}" =~ ^[Yy] ]]
}

# ================================================================
# 3. PLATFORM AND DETECTION
# ================================================================
OS_TYPE=""; PKG=""; OS_LABEL=""
ARCH="$(uname -m)"; GOARCH="amd64"
case "$ARCH" in aarch64|arm64) ARCH="aarch64"; GOARCH="arm64" ;; esac

detect_os() {
    [[ -n "$OS_TYPE" ]] && return 0
    if [[ -n "${CODEREADY_TEST_OS:-}" ]]; then      # "arch:pacman", for tests/
        OS_TYPE="${CODEREADY_TEST_OS%%:*}"; PKG="${CODEREADY_TEST_OS##*:}"; OS_LABEL="$OS_TYPE"; return 0
    fi
    if [[ "$OSTYPE" == darwin* ]]; then
        OS_TYPE="macos"; PKG="brew"; OS_LABEL="macOS $(sw_vers -productVersion 2>/dev/null)"
        return 0
    fi
    if [[ ! -f /etc/os-release ]]; then echo "This system is not supported: /etc/os-release is missing." >&2; exit 1; fi
    local id like
    id=$(. /etc/os-release; echo "${ID:-}")
    like=$(. /etc/os-release; echo "${ID_LIKE:-}")
    OS_LABEL=$(. /etc/os-release; echo "${PRETTY_NAME:-${NAME:-Linux}}")
    case " $id $like " in
        *" arch "*|*" manjaro "*|*" endeavouros "*|*" cachyos "*|*" garuda "*|*" artix "*|*" arcolinux "*) OS_TYPE="arch"; PKG="pacman" ;;
        *" ubuntu "*|*" debian "*|*" pardus "*|*" raspbian "*|*" linuxmint "*|*" kali "*) OS_TYPE="debian"; PKG="apt" ;;
        *" rhel "*|*" centos "*|*" rocky "*|*" almalinux "*) OS_TYPE="rhel"; PKG="dnf" ;;
        *" fedora "*)           OS_TYPE="fedora"; PKG="dnf" ;;
        *suse*|*" sles "*)      OS_TYPE="suse"; PKG="zypper" ;;
        *" void "*)             OS_TYPE="void"; PKG="xbps" ;;
        *" alpine "*)           OS_TYPE="alpine"; PKG="apk" ;;
        *)                      OS_TYPE="linux"; PKG="unknown" ;;
    esac
}

is_cmd() { command -v "$1" &>/dev/null; }

# --- Catalog lookup ---------------------------------------------
declare -A CAT_INDEX=()
for _i in "${!CATALOG[@]}"; do IFS='|' read -r _ _k _ <<< "${CATALOG[$_i]}"; CAT_INDEX[$_k]=$_i; done

# load_item <key>  -> I_CAT I_KEY I_NAME I_CMDS I_FLAG I_SRC I_DESC
load_item() {
    local key="$1"
    [[ -n "$key" && -n "${CAT_INDEX[$key]:-}" ]] || return 1
    IFS='|' read -r I_CAT I_KEY I_NAME I_CMDS I_FLAG I_SRC I_DESC <<< "${CATALOG[${CAT_INDEX[$key]}]}"
}

# Is the loaded item meant for this system at all?
item_supported() {
    [[ "$I_CMDS" == *:windows ]] && return 1
    [[ "$I_CMDS" == *:linux && "$OSTYPE" == darwin* ]] && return 1
    return 0
}

# --- Package lists, read once per run ---------------------------
NPM_LIST=""; PIP_LIST=""; FLATPAK_LIST=""; SNAP_LIST=""; LISTS_READY=0
load_lists() {
    [[ $LISTS_READY -eq 1 ]] && return 0
    if is_cmd npm; then
        NPM_LIST=$( { npm ls -g --depth=0 --parseable; npm ls -g --prefix "$HOME/.local" --depth=0 --parseable; } 2>/dev/null </dev/null | sed -n 's#.*/node_modules/##p')
    fi
    if is_cmd python3; then
        PIP_LIST=$(python3 -m pip list --format=freeze --disable-pip-version-check 2>/dev/null </dev/null | sed 's/[ =@].*//' | tr 'A-Z_' 'a-z-')
    fi
    is_cmd flatpak && FLATPAK_LIST=$(flatpak list --app --columns=application 2>/dev/null </dev/null)
    is_cmd snap    && SNAP_LIST=$(snap list 2>/dev/null </dev/null | awk 'NR>1{print $1}')
    LISTS_READY=1
}
refresh_lists() { LISTS_READY=0; add_user_paths; load_lists; }
in_list() { grep -qxF -- "$2" <<< "$1"; }

# find_cmd "a,b"  -> first of these commands that exists
find_cmd() {
    local c names
    IFS=',' read -ra names <<< "${1%%:*}"
    for c in "${names[@]}"; do is_cmd "$c" && { echo "$c"; return 0; }; done
    return 1
}

# is_installed <key>. Sets FOUND_VIA: command, npm, pip, flatpak or snap.
FOUND_VIA=""
is_installed() {
    local I_CAT I_KEY I_NAME I_CMDS I_FLAG I_SRC I_DESC p list kind
    FOUND_VIA=""
    load_item "$1" || return 1
    item_supported || return 1
    # every Mac ships small "java", "git" and "swift" stand-ins that only ask to install the real one
    if [[ "$OSTYPE" == darwin* && "$1" == java ]] && ! /usr/libexec/java_home &>/dev/null; then return 1; fi
    if [[ -n "$I_CMDS" ]] && find_cmd "$I_CMDS" >/dev/null; then FOUND_VIA="command"; return 0; fi
    load_lists
    kind="${I_SRC%%:*}"
    if [[ "$kind" == npm || "$kind" == pip ]]; then
        list="$NPM_LIST"; [[ "$kind" == pip ]] && list="$PIP_LIST"
        IFS=',' read -ra p <<< "${I_SRC#*:}"
        [[ "$kind" == pip ]] && p=("${p[0]}")
        for p in "${p[@]}"; do in_list "$list" "$p" && { FOUND_VIA="$kind"; return 0; }; done
    fi
    [[ -n "${FLATPAK_MAP[$1]:-}" ]] && in_list "$FLATPAK_LIST" "${FLATPAK_MAP[$1]}" && { FOUND_VIA="flatpak"; return 0; }
    [[ -n "${SNAP_MAP[$1]:-}" ]] && in_list "$SNAP_LIST" "${SNAP_MAP[$1]}" && { FOUND_VIA="snap"; return 0; }
    return 1
}

# ================================================================
# 4. RUNNING COMMANDS
# ================================================================
# Every change to the system goes through run(), so --dry-run, the log file
# and the live output of the GUI all work in one place.
run() {
    if [[ $DRY_RUN -eq 1 ]]; then echo "    \$ $*"; return 0; fi
    if [[ $STREAM -eq 1 ]]; then
        echo "\$ $*"
        eval "$*" </dev/null 2>&1
    else
        log "\$ $*"
        eval "$*" </dev/null >> "$LOG_FILE" 2>&1
    fi
}

# sudo, wherever it is needed. The GUI hands the password over once; it is kept
# in a private file for the length of this run and read by sudo itself.
sudo() {
    if [[ $EUID -eq 0 ]]; then "$@"
    elif [[ -n "${SUDO_ASKPASS:-}" ]]; then command sudo -A "$@"
    elif [[ $INTERACTIVE -eq 1 ]]; then command sudo "$@"
    else command sudo -n "$@"; fi
}

use_sudo_password() {       # reads one line from stdin
    local pw
    IFS= read -r pw || true
    [[ -n "$pw" && $EUID -ne 0 ]] || return 0
    work_dir
    ( umask 077
      printf '%s\n' "$pw" > "$WORK_DIR/pw"
      printf '#!/bin/sh\ncat "%s/pw"\n' "$WORK_DIR" > "$WORK_DIR/askpass"
      chmod 700 "$WORK_DIR/askpass" )
    export SUDO_ASKPASS="$WORK_DIR/askpass"
    command sudo -k
    if ! command sudo -A -v 2>/dev/null; then
        emit "badsudo"
        bad "The administrator password was not accepted."
        exit 77
    fi
}

sudo_state() {
    if [[ $EUID -eq 0 || "$OSTYPE" == darwin* ]]; then echo none
    elif ! is_cmd sudo; then echo missing
    elif command sudo -n true 2>/dev/null; then echo none
    else echo password; fi
}

# fetch <url> <file>: fails on any HTTP error, never leaves half a file.
fetch() {
    [[ $DRY_RUN -eq 1 ]] && { echo "    \$ curl -fsSL $1"; return 0; }
    [[ $STREAM -eq 1 ]] && echo "\$ curl $1"
    curl -fsSL --retry 2 --connect-timeout 20 "$1" -o "$2" 2>>"$([[ $STREAM -eq 1 ]] && echo /dev/stderr || echo "$LOG_FILE")" \
        || { rm -f -- "$2"; LAST_ERROR="Could not download $1"; return 1; }
}

# run_script <url> [sh|bash|sudo bash] [arguments]
# Downloads the vendor's installer completely before starting it.
run_script() {
    local url="$1" shell="${2:-bash}"; shift; [[ $# -gt 0 ]] && shift
    work_dir
    fetch "$url" "$WORK_DIR/installer.sh" || return 1
    run "$shell '$WORK_DIR/installer.sh' $*" || { LAST_ERROR="The installer from ${url#https://} failed."; return 1; }
}

# Newest release tag of a GitHub repository, like v1.2.3.
gh_latest() {
    local url tag
    [[ $DRY_RUN -eq 1 ]] && { echo "vLATEST"; return 0; }
    url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" 2>/dev/null)
    [[ "$url" == */tag/* ]] && { echo "${url##*/tag/}"; return 0; }
    tag=$(git ls-remote --tags --refs "https://github.com/$1" 2>/dev/null | sed 's#.*refs/tags/##' \
        | grep -E '^v?[0-9]+(\.[0-9]+)+$' | sort -V | tail -1)
    [[ -n "$tag" ]] && { echo "$tag"; return 0; }
    LAST_ERROR="Could not find the latest version of $1."
    return 1
}

# install_archive <key> <url> <binary name...>
# Unpacks into ~/.local/opt/<key> and links the programs into ~/.local/bin.
# No administrator rights, and removal is deleting one folder.
install_archive() {
    local key="$1" url="$2" dest="$HOME/.local/opt/$1" file bin path; shift 2
    work_dir
    file="$WORK_DIR/${url##*/}"
    fetch "$url" "$file" || return 1
    [[ $DRY_RUN -eq 1 ]] && { echo "    unpack into $dest, link: $*"; return 0; }
    rm -rf -- "$WORK_DIR/unpack"; mkdir -p "$WORK_DIR/unpack" "$HOME/.local/bin" "$HOME/.local/opt"
    case "$file" in
        *.tar.gz|*.tgz|*.tar.xz) tar -xf "$file" -C "$WORK_DIR/unpack" ;;
        *.zip) if is_cmd unzip; then unzip -q "$file" -d "$WORK_DIR/unpack"; else python3 -m zipfile -e "$file" "$WORK_DIR/unpack"; fi ;;
        *.gz)  gzip -dc "$file" > "$WORK_DIR/unpack/$1" ;;
        *)     cp "$file" "$WORK_DIR/unpack/$1" ;;
    esac || { LAST_ERROR="The download could not be unpacked."; return 1; }
    rm -rf -- "$dest"; mv "$WORK_DIR/unpack" "$dest"
    for bin in "$@"; do
        path=$(find "$dest" \( -type f -o -type l \) -name "$bin" -not -name '*.d' | awk '{print length, $0}' | sort -n | head -1 | cut -d' ' -f2-)
        [[ -n "$path" ]] || { LAST_ERROR="$bin was not in the download."; rm -rf -- "$dest"; return 1; }
        chmod +x "$path"; ln -sf "$path" "$HOME/.local/bin/$bin"
    done
}

# Add a line to the shell start-up files that exist, once.
add_rc_line() {
    local line="$1" rc
    [[ $DRY_RUN -eq 1 ]] && { echo "    add to ~/.bashrc: $line"; return 0; }
    for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
        [[ -f "$rc" || "$rc" == *bashrc ]] && ! grep -qxF -- "$line" "$rc" 2>/dev/null && printf '%s\n' "$line" >> "$rc"
    done
    return 0
}

# ================================================================
# 5. PACKAGE MANAGER HELPERS
# ================================================================
PKG_REFRESHED=0
refresh_index() {       # package lists only, never a system upgrade
    [[ $PKG_REFRESHED -eq 1 ]] && return 0
    PKG_REFRESHED=1
    case "$PKG" in
        apt)    run "sudo apt-get update" ;;
        zypper) run "sudo zypper --non-interactive refresh" ;;
        apk)    run "sudo apk update" ;;
        xbps)   run "sudo xbps-install -S" ;;
    esac
    return 0
}

native_install() {      # native_install <package...>
    [[ "$PKG" == brew ]] || refresh_index
    case "$PKG" in
        apt)    run "sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y $*" ;;
        dnf)    run "sudo dnf install -y $*" ;;
        pacman) run "sudo pacman -S --needed --noconfirm $*" ;;
        zypper) run "sudo zypper --non-interactive install $*" ;;
        apk)    run "sudo apk add $*" ;;
        xbps)   run "sudo xbps-install -y $*" ;;
        brew)   is_cmd brew || [[ $DRY_RUN -eq 1 ]] || { LAST_ERROR="Homebrew is needed. See https://brew.sh"; return 1; }
                run "brew install $*" ;;
        *)      return 1 ;;
    esac && return 0
    LAST_ERROR="$PKG could not install: $*"
    [[ "$PKG" == pacman ]] && LAST_ERROR+=". If it says 404, update the system first: sudo pacman -Syu"
    return 1
}

native_name() { if [[ "$PKG" == brew ]]; then echo "${BREW_MAP[$1]:-}"; else echo "${PKG_MAP[$1:$PKG]:-}"; fi; }

find_aur_helper() {
    [[ $DRY_RUN -eq 1 && "$PKG" == pacman ]] && { AUR_HELPER=paru; return 0; }
    [[ "$PKG" == pacman && $EUID -ne 0 ]] || return 1
    AUR_HELPER=$(find_cmd "paru,yay") && return 0
    ask "This comes from the AUR and needs a helper. Install paru?" y || return 1
    work_dir
    native_install base-devel git && run "git clone --depth 1 https://aur.archlinux.org/paru-bin.git '$WORK_DIR/paru' && cd '$WORK_DIR/paru' && makepkg -si --noconfirm"
    AUR_HELPER=$(find_cmd "paru,yay")
}

setup_flatpak() {
    is_cmd flatpak || native_install flatpak || return 1
    run "sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo"
}

# AUR, then Flatpak, then Snap.
install_fallback() {
    local key="$1" tried=0
    if [[ "$PKG" == pacman && -n "${AUR_MAP[$key]:-}" ]] && find_aur_helper; then
        tried=1
        run "$AUR_HELPER -S --needed --noconfirm ${AUR_MAP[$key]}" && return 0
        LAST_ERROR="$AUR_HELPER could not build ${AUR_MAP[$key]}"
    fi
    if [[ -n "${FLATPAK_MAP[$key]:-}" && "$PKG" != brew ]]; then
        if ! is_cmd flatpak && ask "This comes from Flathub. Install Flatpak?" y; then setup_flatpak; fi
        if is_cmd flatpak; then
            tried=1
            run "flatpak install --user -y --noninteractive --or-update https://dl.flathub.org/repo/appstream/${FLATPAK_MAP[$key]}.flatpakref" \
                || run "sudo flatpak install -y --noninteractive flathub ${FLATPAK_MAP[$key]}" && return 0
            LAST_ERROR="Flatpak could not install ${FLATPAK_MAP[$key]}"
        fi
    fi
    if [[ -n "${SNAP_MAP[$key]:-}" ]] && is_cmd snap; then
        tried=1
        run "sudo snap install ${SNAP_MAP[$key]} --classic || sudo snap install ${SNAP_MAP[$key]}" && return 0
        LAST_ERROR="Snap could not install ${SNAP_MAP[$key]}"
    fi
    if [[ $tried -eq 0 ]]; then
        if [[ -n "${FLATPAK_MAP[$key]:-}" ]]; then LAST_ERROR="Needs Flatpak. Install Flatpak first, it is in the tools list."
        elif [[ "$PKG" == pacman && -n "${AUR_MAP[$key]:-}" ]]; then LAST_ERROR="Comes from the AUR and needs paru or yay."
        else LAST_ERROR="There is no automatic installer for $OS_LABEL yet."; fi
    fi
    return 1
}

install_mapped() {      # native package, then the fallbacks
    local names; names=$(native_name "$1")
    if [[ -n "$names" ]]; then native_install "$names" && return 0; fi
    install_fallback "$1"
}

# --- npm, pip, cargo --------------------------------------------
# A system-wide Node.js keeps its global folder root-only. Use ~/.local then,
# rather than running npm as root.
npm_global() {          # npm_global install|uninstall <package...>
    local action="$1" prefix; shift
    if ! is_cmd npm; then
        [[ $DRY_RUN -eq 1 ]] || { LAST_ERROR="Needs npm. Install Node.js first."; return 1; }
    fi
    prefix=$(npm prefix -g 2>/dev/null)
    if [[ -w "$prefix/lib/node_modules" || ( ! -e "$prefix/lib/node_modules" && -w "$prefix" ) ]]; then run "npm $action -g $*"
    else mkdir -p "$HOME/.local/lib"; run "npm $action -g --prefix '$HOME/.local' $*"; fi && return 0
    LAST_ERROR="npm could not $action $*"; return 1
}

ensure_pip() {
    python3 -m pip --version &>/dev/null && return 0
    case "$PKG" in
        apt|zypper|dnf) native_install python3-pip ;;
        pacman)         native_install python-pip ;;
        brew)           native_install python ;;
        *)              LAST_ERROR="Needs pip for Python 3."; return 1 ;;
    esac
}

pip_flags() {
    local flags=""
    [[ $EUID -ne 0 && -z "${VIRTUAL_ENV:-}" ]] && flags="--user"
    [[ "$(python3 -m pip install --help 2>/dev/null)" == *break-system-packages* ]] && flags+=" --break-system-packages"
    echo "$flags"
}

pip_install() {
    ensure_pip || return 1
    run "python3 -m pip install --disable-pip-version-check $(pip_flags) $*" && return 0
    LAST_ERROR="pip could not install $*"; return 1
}

install_from_source() { # the "source" column of the catalog
    local kind="${1%%:*}" names="${1#*:}"
    case "$kind" in
        npm)   npm_global install "${names%%,*}@latest" ;;
        pip)   pip_install "${names//,/ }" ;;
        cargo) if ! is_cmd cargo && [[ $DRY_RUN -eq 0 ]]; then LAST_ERROR="Needs Cargo. Install Rust first."; return 1; fi
               run "cargo install --locked $names" || { LAST_ERROR="Cargo could not build $names"; return 1; } ;;
        *)     return 1 ;;
    esac
}

# --- Vendor repositories ----------------------------------------
# Added, tried, and taken away again when the install fails, so that a broken
# repository never stays behind on the system.
apt_repo_install() {    # <id> <key url> <repository line without "deb [..]"> <package...>
    local id="$1" key_url="$2" repo="$3"; shift 3
    local keyring="/etc/apt/keyrings/$id.asc" list="/etc/apt/sources.list.d/$id.list"
    work_dir
    native_install ca-certificates curl gnupg || return 1
    fetch "$key_url" "$WORK_DIR/$id.key" || return 1
    if [[ $DRY_RUN -eq 0 ]]; then
        # apt reads .asc as text; some vendors publish the binary form
        grep -q 'BEGIN PGP' "$WORK_DIR/$id.key" 2>/dev/null || { gpg --enarmor < "$WORK_DIR/$id.key" 2>/dev/null | sed 's/ARMORED FILE/PUBLIC KEY BLOCK/' > "$WORK_DIR/$id.asc" && mv "$WORK_DIR/$id.asc" "$WORK_DIR/$id.key"; }
        echo "deb [arch=$GOARCH signed-by=$keyring] $repo" > "$WORK_DIR/$id.list"
    fi
    run "sudo install -D -m 644 '$WORK_DIR/$id.key' $keyring && sudo install -D -m 644 '$WORK_DIR/$id.list' $list"
    if run "sudo apt-get update" && native_install "$@"; then return 0; fi
    run "sudo rm -f $keyring $list; sudo apt-get update"
    LAST_ERROR="$* could not be installed from its own repository, which was removed again."
    return 1
}

dnf_repo_install() {    # <id> <base url> <key url> <package>
    work_dir
    [[ $DRY_RUN -eq 1 ]] || printf '[%s]\nname=%s\nbaseurl=%s\nenabled=1\ngpgcheck=1\ngpgkey=%s\n' "$1" "$1" "$2" "$3" > "$WORK_DIR/$1.repo"
    run "sudo rpm --import '$3' && sudo install -m 644 '$WORK_DIR/$1.repo' /etc/yum.repos.d/$1.repo"
    native_install "$4" && return 0
    run "sudo rm -f /etc/yum.repos.d/$1.repo"
    LAST_ERROR="$4 could not be installed from its own repository, which was removed again."
    return 1
}

# ================================================================
# 6. INSTALLING
# Only programs that need more than a package name have a function here.
# Everything else is installed straight from the tables in definitions.sh.
# Each function returns 0 when it worked and sets LAST_ERROR when it did not.
# $1 is the version, empty for the newest.
# ================================================================

declare -A VERSIONS=() VERSION_NOTE=()
for _i in "${VERSION_ROWS[@]}"; do
    IFS='|' read -r _k _v _n <<< "$_i"
    VERSIONS[$_k]="$_v"; read -ra _v <<< "$_v"; read -ra _n <<< "$_n"
    for _j in "${!_v[@]}"; do [[ "${_n[$_j]}" == - ]] || VERSION_NOTE[$_k:${_v[$_j]}]="${_n[$_j]}"; done
    unset _v _n
done

# --- Languages --------------------------------------------------
install_python() {
    local ver="${1:-}"
    if [[ -n "$ver" ]]; then
        is_cmd "python$ver" && return 0
        case "$PKG" in
            brew) native_install "python@$ver"; return ;;
            dnf)  native_install "python$ver" && return 0 ;;
            apt)  apt-cache show "python$ver" &>/dev/null && native_install "python$ver" "python$ver-venv" && return 0 ;;
        esac
        # any version, next to the system Python, without touching it
        if ! is_cmd uv; then install_uv && add_user_paths; fi
        run "uv python install $ver" || { LAST_ERROR="uv could not install Python $ver"; return 1; }
        return 0
    fi
    case "$PKG" in
        apt)    native_install python3 python3-pip python3-venv ;;
        pacman) native_install python python-pip ;;
        *)      native_install python3 python3-pip ;;
    esac
}

install_nodejs() {
    local ver="${1:-26}" tag
    [[ "$PKG" == brew ]] && { native_install "node@$ver" || native_install node; return; }
    if [[ ! -s "$HOME/.nvm/nvm.sh" ]]; then
        tag=$(gh_latest nvm-sh/nvm) || return 1
        run_script "https://raw.githubusercontent.com/nvm-sh/nvm/$tag/install.sh" || return 1
    fi
    # nvm is not written for "set -u", so it gets a shell of its own
    run "bash -c '. \"\$HOME/.nvm/nvm.sh\" && nvm install $ver && nvm alias default $ver'" \
        || { LAST_ERROR="nvm could not install Node.js $ver"; return 1; }
}

install_npm() {
    is_cmd node || { LAST_ERROR="npm comes with Node.js. Install Node.js."; return 1; }
    case "$PKG" in apt|dnf|pacman) native_install npm ;; zypper) native_install npm-default ;; *) return 1 ;; esac
}

install_java() {
    local ver="${1:-25}"
    case "$PKG" in
        brew)   native_install "--cask temurin@$ver" ;;
        apt)    native_install "openjdk-$ver-jdk" || native_install default-jdk ;;
        dnf)    native_install "java-$ver-openjdk-devel" || native_install java-latest-openjdk-devel ;;
        pacman) native_install "jdk$ver-openjdk" || native_install jdk-openjdk ;;
        zypper) native_install "java-$ver-openjdk-devel" ;;
        *)      native_install "openjdk$ver" ;;
    esac
}

install_csharp() {
    local ver="${1:-10}"
    if [[ -z "${1:-}" && -n "$(native_name csharp)" ]]; then native_install "$(native_name csharp)" && return 0; fi
    [[ "$PKG" == brew ]] && { native_install "--cask dotnet-sdk@$ver"; return; }
    [[ "$PKG" == dnf ]] && native_install "dotnet-sdk-$ver.0" && return 0
    run_script https://dot.net/v1/dotnet-install.sh bash --channel "$ver.0" || return 1
    add_rc_line 'export DOTNET_ROOT="$HOME/.dotnet"; export PATH="$PATH:$HOME/.dotnet:$HOME/.dotnet/tools"'
}

install_cpp() {
    [[ "$PKG" == brew ]] && { native_install gcc cmake; return; }
    native_install "$(native_name cpp)"
}

install_go() {
    [[ -n "$(native_name go)" ]] && { native_install "$(native_name go)"; return; }
    local ver="vLATEST"
    if [[ $DRY_RUN -eq 0 ]]; then
        ver=$(curl -fsSL 'https://go.dev/VERSION?m=text' 2>/dev/null | head -1)
        [[ "$ver" == go1* ]] || ver=$(git ls-remote --tags --refs https://github.com/golang/go 'go1.*' 2>/dev/null \
            | sed 's#.*/##' | grep -E '^go[0-9.]+$' | sort -V | tail -1)
        [[ "$ver" == go1* ]] || { LAST_ERROR="Could not find the latest Go version."; return 1; }
    fi
    install_archive go "https://go.dev/dl/$ver.linux-$GOARCH.tar.gz" go gofmt
}

install_rust() {
    run_script https://sh.rustup.rs sh -y
}

install_php()   { native_install "$(native_name php)"; }

install_kotlin() {
    [[ -n "$(native_name kotlin)" ]] && { native_install "$(native_name kotlin)"; return; }
    local tag; tag=$(gh_latest JetBrains/kotlin) || return 1
    install_archive kotlin "https://github.com/JetBrains/kotlin/releases/download/$tag/kotlin-compiler-${tag#v}.zip" kotlin kotlinc || return 1
    is_cmd java || info "Kotlin needs Java to run. Java (JDK) is in the languages list."
    return 0
}

install_flutter() {
    install_mapped flutter && return 0
    [[ "$PKG" == brew ]] && return 1
    is_cmd git || native_install git || return 1
    mkdir -p "$HOME/.local/opt" "$HOME/.local/bin"
    run "git clone --depth 1 -b stable https://github.com/flutter/flutter.git '$HOME/.local/opt/flutter' && ln -sf '$HOME/.local/opt/flutter/bin/flutter' '$HOME/.local/opt/flutter/bin/dart' '$HOME/.local/bin/'" \
        || { LAST_ERROR="The Flutter SDK could not be downloaded."; return 1; }
}

install_dart() {
    [[ -n "$(native_name dart)" ]] && { native_install "$(native_name dart)"; return; }
    local a=x64; [[ "$ARCH" == aarch64 ]] && a=arm64
    install_archive dart "https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-linux-$a-release.zip" dart
}

install_swift() {
    [[ "$PKG" == brew ]] && { LAST_ERROR="Swift comes with Xcode: xcode-select --install"; return 1; }
    install_archive swift "https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz" swiftly \
        && run "'$HOME/.local/bin/swiftly' init --assume-yes" && return 0
    LAST_ERROR="Swiftly could not install Swift."; return 1
}

install_zig() {
    [[ -n "$(native_name zig)" ]] && native_install "$(native_name zig)" && return 0
    local url="https://ziglang.org/download/LATEST/zig-$ARCH-linux.tar.xz"
    if [[ $DRY_RUN -eq 0 ]]; then
        url=$(curl -fsSL https://ziglang.org/download/index.json 2>/dev/null \
            | grep -oE "https://ziglang.org/download/[0-9.]+/zig-($ARCH-linux|linux-$ARCH)-[0-9.]+\.tar\.xz" | sort -V | tail -1)
        [[ -n "$url" ]] || { LAST_ERROR="Could not find the latest Zig version."; return 1; }
    fi
    install_archive zig "$url" zig
}

install_wasm() {
    [[ -n "$(native_name wasm)" ]] && { native_install "$(native_name wasm)"; return; }
    local tag; tag=$(gh_latest bytecodealliance/wasmtime) || return 1
    install_archive wasm "https://github.com/bytecodealliance/wasmtime/releases/download/$tag/wasmtime-$tag-$ARCH-linux.tar.xz" wasmtime
}

install_scala() {
    [[ "$PKG" == brew ]] && { native_install scala; return; }
    install_archive scala "https://github.com/coursier/coursier/releases/latest/download/cs-$ARCH-pc-linux.gz" cs || return 1
    run "'$HOME/.local/bin/cs' install --install-dir '$HOME/.local/bin' scala scalac scala-cli" && return 0
    LAST_ERROR="Coursier could not install Scala."; return 1
}

install_julia() {
    [[ "$PKG" == brew ]] && { native_install julia; return; }
    run_script https://install.julialang.org sh --yes && return 0
    install_fallback julia
}

install_haskell() {
    export BOOTSTRAP_HASKELL_NONINTERACTIVE=1 BOOTSTRAP_HASKELL_ADJUST_BASHRC=1
    run_script https://get-ghcup.haskell.org sh
}

install_nim() {
    [[ -n "$(native_name nim)" ]] && { native_install "$(native_name nim)"; return; }
    run_script https://nim-lang.org/choosenim/init.sh sh -y
}

install_gleam() {
    [[ -n "$(native_name gleam)" ]] && { native_install "$(native_name gleam)"; return; }
    local tag; tag=$(gh_latest gleam-lang/gleam) || return 1
    install_archive gleam "https://github.com/gleam-lang/gleam/releases/download/$tag/gleam-$tag-$ARCH-unknown-linux-musl.tar.gz" gleam
}

install_crystal() {
    [[ -n "$(native_name crystal)" ]] && { native_install "$(native_name crystal)"; return; }
    [[ "$ARCH" == x86_64 ]] || { LAST_ERROR="Crystal has no ready-made build for $ARCH."; return 1; }
    local tag; tag=$(gh_latest crystal-lang/crystal) || return 1; tag="${tag#v}"
    install_archive crystal "https://github.com/crystal-lang/crystal/releases/download/$tag/crystal-$tag-1-linux-x86_64.tar.gz" crystal shards
}

install_v() {
    [[ "$PKG" == brew ]] && { native_install vlang; return; }
    local a=linux; [[ "$ARCH" == aarch64 ]] && a=linux_arm64
    install_archive v "https://github.com/vlang/v/releases/latest/download/v_$a.zip" v
}

install_groovy() {
    [[ "$PKG" == brew ]] && { native_install groovy; return; }
    if [[ ! -s "$HOME/.sdkman/bin/sdkman-init.sh" ]]; then
        is_cmd zip && is_cmd unzip || native_install zip unzip || return 1
        run_script https://get.sdkman.io bash || return 1
    fi
    run "bash -c 'export sdkman_auto_answer=true; . \"\$HOME/.sdkman/bin/sdkman-init.sh\" && sdk install groovy'" \
        || { LAST_ERROR="SDKMAN could not install Groovy."; return 1; }
}

install_mojo() {
    pip_install mojo
}

install_objc() {
    [[ "$PKG" == brew ]] && { LAST_ERROR="Objective-C comes with Xcode: xcode-select --install"; return 1; }
    native_install "$(native_name objc)"
}

# --- Editors ----------------------------------------------------
install_vscode() {
    case "$PKG" in
        apt) apt_repo_install vscode https://packages.microsoft.com/keys/microsoft.asc "https://packages.microsoft.com/repos/code stable main" code ;;
        dnf) dnf_repo_install vscode https://packages.microsoft.com/yumrepos/vscode https://packages.microsoft.com/keys/microsoft.asc code ;;
        *)   install_mapped vscode ;;
    esac
}

install_vscodium() {
    local key=https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg
    case "$PKG" in
        apt) apt_repo_install vscodium "$key" "https://download.vscodium.com/debs vscodium main" codium ;;
        dnf) dnf_repo_install vscodium https://download.vscodium.com/rpms/ "$key" codium ;;
        *)   install_mapped vscodium ;;
    esac
}

install_sublime() {
    if [[ "$PKG" == apt ]]; then
        apt_repo_install sublime-text https://download.sublimetext.com/sublimehq-pub.gpg "https://download.sublimetext.com/ apt/stable/" sublime-text
    else install_mapped sublime; fi
}

install_windsurf() {
    local base=https://windsurf-stable.codeiumdata.com/wVxQEIWkwPUEAGf3
    case "$PKG" in
        apt) apt_repo_install windsurf "$base/windsurf.gpg" "$base/apt stable main" devin-desktop ;;
        dnf) dnf_repo_install windsurf "$base/yum/repo/" "$base/yum/RPM-GPG-KEY-windsurf" devin-desktop ;;
        *)   install_mapped windsurf ;;
    esac
}

install_cursor() {
    case "$PKG" in
        apt) apt_repo_install cursor https://downloads.cursor.com/keys/anysphere.asc "https://downloads.cursor.com/aptrepo stable main" cursor ;;
        dnf) dnf_repo_install cursor https://downloads.cursor.com/yumrepo https://downloads.cursor.com/keys/anysphere.asc cursor ;;
        *)   install_mapped cursor ;;
    esac
}

install_antigravity() {
    if [[ "$PKG" == apt ]]; then
        apt_repo_install antigravity https://us-central1-apt.pkg.dev/doc/repo-signing-key.gpg \
            "https://us-central1-apt.pkg.dev/projects/antigravity-auto-updater-dev/ antigravity-debian main" antigravity
    else install_mapped antigravity; fi
}

install_zed() {
    [[ -n "$(native_name zed)" ]] && { native_install "$(native_name zed)"; return; }
    run_script https://zed.dev/install.sh sh
}

# --- Tools ------------------------------------------------------
install_flatpak() { setup_flatpak; }

install_docker() {
    if [[ "$PKG" == apt ]]; then
        local id code base
        id=$(. /etc/os-release; echo "${ID:-}"); base=debian
        code=$(. /etc/os-release; echo "${VERSION_CODENAME:-}")
        [[ "$id" == ubuntu || -n "$(. /etc/os-release; echo "${UBUNTU_CODENAME:-}")" ]] && base=ubuntu
        # Mint, Pop!_OS and friends carry Ubuntu's or Debian's name separately
        [[ $base == ubuntu ]] && code=$(. /etc/os-release; echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
        [[ $base == debian ]] && code=$(. /etc/os-release; echo "${DEBIAN_CODENAME:-$VERSION_CODENAME}")
        apt_repo_install docker "https://download.docker.com/linux/$base/gpg" "https://download.docker.com/linux/$base $code stable" \
            docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return 1
    else
        native_install "$(native_name docker)" || return 1
    fi
    [[ "$PKG" == brew ]] && return 0
    is_cmd systemctl && { run "sudo systemctl enable --now docker" || warn "The Docker service did not start. Try: sudo systemctl start docker"; }
    if [[ $EUID -ne 0 ]]; then
        run "sudo usermod -aG docker '$(id -un)'" && info "Sign out and in again to use Docker without sudo."
    fi
    return 0
}

install_uv()     { [[ -n "$(native_name uv)" ]] && { native_install "$(native_name uv)"; return; }
                   local libc=gnu; [[ "$PKG" == apk ]] && libc=musl
                   install_archive uv "https://github.com/astral-sh/uv/releases/latest/download/uv-$ARCH-unknown-linux-$libc.tar.gz" uv uvx; }
install_bun()    { [[ -n "$(native_name bun)" ]] && { native_install "$(native_name bun)"; return; }
                   local a=x64; [[ "$ARCH" == aarch64 ]] && a=aarch64
                   install_archive bun "https://github.com/oven-sh/bun/releases/latest/download/bun-linux-$a.zip" bun; }
install_poetry() { [[ -n "$(native_name poetry)" ]] && { native_install "$(native_name poetry)"; return; }
                   run_script https://install.python-poetry.org python3; }
install_pyenv()  { [[ -n "$(native_name pyenv)" ]] && { native_install "$(native_name pyenv)"; return; }
                   run_script https://pyenv.run bash || return 1
                   add_rc_line 'export PYENV_ROOT="$HOME/.pyenv"; export PATH="$PYENV_ROOT/bin:$PATH"'; }

install_conda() {
    [[ "$PKG" == brew ]] && { native_install "$(native_name conda)"; return; }
    run_script "https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-$ARCH.sh" bash -b -p "'$HOME/miniconda3'"
}

install_kubectl() {
    [[ -n "$(native_name kubectl)" ]] && { native_install "$(native_name kubectl)"; return; }
    local tag=vLATEST
    [[ $DRY_RUN -eq 0 ]] && { tag=$(curl -fsSL https://dl.k8s.io/release/stable.txt) || { LAST_ERROR="Could not find the latest kubectl version."; return 1; }; }
    install_archive kubectl "https://dl.k8s.io/release/$tag/bin/linux/$GOARCH/kubectl" kubectl
}

install_helm() {
    [[ -n "$(native_name helm)" ]] && { native_install "$(native_name helm)"; return; }
    local tag; tag=$(gh_latest helm/helm) || return 1
    install_archive helm "https://get.helm.sh/helm-$tag-linux-$GOARCH.tar.gz" helm
}

install_terraform() {
    [[ -n "$(native_name terraform)" ]] && { native_install "$(native_name terraform)"; return; }
    local tag; tag=$(gh_latest hashicorp/terraform) || return 1; tag="${tag#v}"
    install_archive terraform "https://releases.hashicorp.com/terraform/$tag/terraform_${tag}_linux_$GOARCH.zip" terraform
}

install_efcore() {
    is_cmd dotnet || [[ $DRY_RUN -eq 1 ]] || { LAST_ERROR="Needs the .NET SDK. Install .NET SDK first."; return 1; }
    run "dotnet tool install --global dotnet-ef" || { LAST_ERROR="dotnet could not install dotnet-ef"; return 1; }
}

# --- Cloud command lines ----------------------------------------
install_awscli() {
    [[ "$PKG" != apt ]] && { install_mapped awscli; return; }
    work_dir
    is_cmd unzip || native_install unzip || return 1
    fetch "https://awscli.amazonaws.com/awscli-exe-linux-$ARCH.zip" "$WORK_DIR/aws.zip" || return 1
    run "unzip -oq '$WORK_DIR/aws.zip' -d '$WORK_DIR' && '$WORK_DIR/aws/install' --update -i '$HOME/.local/opt/awscli' -b '$HOME/.local/bin'" \
        || { LAST_ERROR="The AWS installer failed."; return 1; }
}

install_azurecli() {
    case "$PKG" in
        pacman|brew) native_install "$(native_name azurecli)" ;;
        apt) apt_repo_install azure-cli https://packages.microsoft.com/keys/microsoft.asc \
                 "https://packages.microsoft.com/repos/azure-cli/ $(. /etc/os-release; echo "${UBUNTU_CODENAME:-${DEBIAN_CODENAME:-${VERSION_CODENAME:-}}}") main" azure-cli ;;
        dnf) native_install azure-cli || pip_install azure-cli ;;
        *)   pip_install azure-cli ;;
    esac
}

install_gcloudcli() {
    if [[ "$PKG" == apt ]]; then
        apt_repo_install google-cloud https://packages.cloud.google.com/apt/doc/apt-key.gpg "https://packages.cloud.google.com/apt cloud-sdk main" google-cloud-cli && return 0
    fi
    install_mapped gcloudcli && return 0
    [[ "$PKG" == brew ]] && return 1
    local a=x86_64; [[ "$ARCH" == aarch64 ]] && a=arm
    install_archive gcloudcli "https://dl.google.com/dl/cloudsdk/channels/rapid/downloads/google-cloud-cli-linux-$a.tar.gz" gcloud gsutil bq
}

install_doctl() {
    [[ -n "$(native_name doctl)" ]] && { native_install "$(native_name doctl)"; return; }
    local tag; tag=$(gh_latest digitalocean/doctl) || return 1
    install_archive doctl "https://github.com/digitalocean/doctl/releases/download/$tag/doctl-${tag#v}-linux-$GOARCH.tar.gz" doctl
}

install_scwcli() {
    [[ "$PKG" == brew ]] && { native_install scw; return; }
    local tag; tag=$(gh_latest scaleway/scaleway-cli) || return 1
    install_archive scwcli "https://github.com/scaleway/scaleway-cli/releases/download/$tag/scaleway-cli_${tag#v}_linux_$GOARCH" scw
}

install_vultrcli() {
    [[ "$PKG" == brew ]] && { native_install vultr-cli; return; }
    local tag; tag=$(gh_latest vultr/vultr-cli) || return 1
    install_archive vultrcli "https://github.com/vultr/vultr-cli/releases/download/$tag/vultr-cli_${tag}_linux_$GOARCH.tar.gz" vultr-cli
}

install_aliyuncli() {
    [[ "$PKG" == brew ]] && { native_install aliyun-cli; return; }
    local tag; tag=$(gh_latest aliyun/aliyun-cli) || return 1
    install_archive aliyuncli "https://github.com/aliyun/aliyun-cli/releases/download/$tag/aliyun-cli-linux-${tag#v}-$GOARCH.tgz" aliyun
}

install_ibmcloudcli() {
    [[ "$PKG" == brew ]] && { native_install "$(native_name ibmcloudcli)"; return; }
    run_script https://clis.cloud.ibm.com/install/linux "sudo bash"
}

install_yccli() {
    [[ "$PKG" == brew ]] && { native_install "$(native_name yccli)"; return; }
    run_script https://storage.yandexcloud.net/yandexcloud-yc/install.sh bash -i "'$HOME/yandex-cloud'" -n
}

install_huaweicli() {
    run_script https://hwcloudcli.obs.cn-north-1.myhuaweicloud.com/cli/latest/hcloud_install.sh bash -y
}

install_flycli() {
    [[ -n "$(native_name flycli)" ]] && { native_install "$(native_name flycli)"; return; }
    run_script https://fly.io/install.sh sh
}

# --- The one way in ---------------------------------------------
# install_key <key>[@version], also "lang:key" as older versions wrote it.
# Returns 0 installed or already there, 1 failed.
install_key() {
    local spec="${1##*:}" key ver="" rc fn had_opt=0
    key="${spec%%@*}"; [[ "$spec" == *@* ]] && ver="${spec#*@}"
    LAST_ERROR=""
    if ! load_item "$key"; then
        LAST_ERROR="CodeReady does not know \"$key\"."; bad "$LAST_ERROR"; FAILED+=("$key"); emit "fail $key $LAST_ERROR"; return 1
    fi
    [[ "$ver" =~ ^[0-9A-Za-z.]*$ ]] || { LAST_ERROR="\"$ver\" is not a version."; bad "$LAST_ERROR"; FAILED+=("$I_NAME"); emit "fail $key $LAST_ERROR"; return 1; }
    local name="$I_NAME" src="$I_SRC"
    if [[ -n "$ver" && -z "${VERSIONS[$key]:-}" ]]; then info "$name has no choice of version here. Taking the newest."; ver=""; fi
    emit "start $key"
    if ! item_supported; then
        bad "$name does not exist for $OS_LABEL."; FAILED+=("$name"); emit "fail $key $name does not exist for $OS_LABEL."; return 1
    fi
    if [[ -z "$ver" && ( $DRY_RUN -eq 0 || "${CODEREADY_PLAN_ALL:-0}" != 1 ) ]] && is_installed "$key"; then
        good "$name is already installed."; SKIPPED+=("$name"); emit "skip $key"; return 0
    fi
    step "Installing $name${ver:+ $ver}"
    [[ -d "$HOME/.local/opt/$key" ]] && had_opt=1
    fn="install_${key//-/_}"
    if declare -F "$fn" >/dev/null; then "$fn" "$ver"; rc=$?
    elif [[ -n "$(native_name "$key")" ]]; then
        native_install "$(native_name "$key")" || { [[ -n "$src" ]] && install_from_source "$src"; } || install_fallback "$key"; rc=$?
    elif [[ -n "$src" ]]; then install_from_source "$src"; rc=$?
    else install_mapped "$key"; rc=$?; fi

    # "The installer finished" is not the same as "it is there". Look.
    if [[ $rc -eq 0 && $DRY_RUN -eq 0 ]]; then
        refresh_lists
        is_installed "$key" || { rc=1; LAST_ERROR="The installer finished, but $name cannot be found afterwards."; }
    fi
    if [[ $rc -eq 0 && $DRY_RUN -eq 1 ]]; then good "$name can be installed."; INSTALLED+=("$name"); return 0; fi
    if [[ $rc -eq 0 ]]; then good "$name installed."; INSTALLED+=("$name"); emit "ok $key"; return 0; fi
    : "${LAST_ERROR:=The installation failed.}"
    # leave nothing half-finished behind
    if [[ $DRY_RUN -eq 0 && $had_opt -eq 0 && -d "$HOME/.local/opt/$key" ]]; then
        for fn in "$HOME/.local/bin"/*; do [[ -L "$fn" && "$(readlink "$fn")" == "$HOME/.local/opt/$key/"* ]] && rm -f -- "$fn"; done
        rm -rf -- "$HOME/.local/opt/$key"
    fi
    bad "$name: $LAST_ERROR"; FAILED+=("$name"); emit "fail $key $LAST_ERROR"
    return 1
}

# ================================================================
# 7. UNINSTALLING
# ================================================================

# Never removed, whoever asks: the operating system itself runs on these.
PROTECTED='^(python|python3|python3\.[0-9]+(-minimal)?|libpython.*|perl|perl-base|perl-modules.*|gcc-libs|libgcc.*|base-devel|make|bash|coreutils|sudo)$'

pkg_present() {
    case "$PKG" in
        apt)        [[ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null)" == *"ok installed" ]] ;;
        pacman)     pacman -Qq "$1" &>/dev/null ;;
        dnf|zypper) rpm -q "$1" &>/dev/null ;;
        apk)        apk info -e "$1" &>/dev/null ;;
        xbps)       xbps-query "$1" &>/dev/null ;;
        brew)       brew list "${1##*/}" &>/dev/null ;;
        *)          return 1 ;;
    esac
}

pkg_owner() {           # which package put this file here?
    local f; f=$(readlink -f "$1" 2>/dev/null) || return 1
    case "$PKG" in
        apt)        dpkg -S "$f" 2>/dev/null | head -1 | cut -d: -f1 ;;
        pacman)     pacman -Qqo "$f" 2>/dev/null ;;
        dnf|zypper) rpm -qf --qf '%{NAME}\n' "$f" 2>/dev/null | grep -v ' ' | head -1 ;;
        apk)        apk info -qW "$f" 2>/dev/null | head -1 ;;
    esac
}

# Would removing these take other software along?
removal_side_effects() {
    case "$PKG" in
        apt) local p extra=""
             while read -r p; do [[ " $* " == *" ${p%%:*} "* ]] || extra+="${p%%:*} "; done < <(LC_ALL=C apt-get -s remove "$@" 2>/dev/null | awk '/^Remv/{print $2}')
             # packages that only came along with it do not count
             [[ -n "$extra" ]] && apt-mark showmanual $extra 2>/dev/null | tr '\n' ' ' ;;
        dnf|zypper) rpm -e --test "$@" 2>&1 | grep -oE '\) [^ ]+$' | awk '{print $2}' | sort -u | tr '\n' ' ' ;;
        # pacman refuses by itself when something else needs the package
    esac
}

native_remove() {       # native_remove <package...>
    local extra
    if [[ $DRY_RUN -eq 0 ]]; then
        extra=$(removal_side_effects "$@")
        if [[ -n "${extra// /}" ]]; then
            warn "This would also remove: $extra"
            if [[ $INTERACTIVE -ne 1 ]] || ! ask "Remove those as well?" n; then
                LAST_ERROR="Other software needs it: $(echo "$extra" | cut -d' ' -f1-6). Nothing was removed."; return 1
            fi
        fi
    fi
    case "$PKG" in
        apt)    run "sudo apt-get remove -y $*" ;;
        dnf)    run "sudo dnf remove -y --noautoremove $*" ;;
        pacman) run "sudo pacman -Rs --noconfirm $*" ;;
        zypper) run "sudo zypper --non-interactive remove $*" ;;
        apk)    run "sudo apk del $*" ;;
        xbps)   run "sudo xbps-remove -y $*" ;;
        brew)   run "brew uninstall $*" ;;
    esac && return 0
    LAST_ERROR="$PKG could not remove $*. Other software may need it."
    return 1
}

expand_home() { printf '%s' "${1/#\~/$HOME}"; }

remove_path() {
    local p="$1"
    # a folder from our own tables, below the home folder or /usr/local; nothing else
    [[ "$p" == "$HOME"/?* || "$p" == /usr/local/?* ]] || return 1
    [[ -e "$p" || -L "$p" ]] || return 0
    if [[ "$p" == /usr/local/* ]]; then run "sudo rm -rf -- '$p'"; else run "rm -rf -- '$p'"; fi
}

# Take the installer's lines out of the shell start-up files. A backup is kept,
# and a file that no longer parses afterwards is put back as it was.
clean_rc() {
    local pattern="$1" rc tmp
    [[ $DRY_RUN -eq 1 ]] && { echo "    remove lines matching /$pattern/ from the shell start-up files"; return 0; }
    work_dir
    for rc in .bashrc .bash_profile .zshrc .zprofile .zshenv .profile .config/fish/config.fish; do
        rc="$HOME/$rc"
        [[ -f "$rc" ]] && grep -qE -- "$pattern" "$rc" || continue
        cp -p -- "$rc" "$rc.codeready-backup"
        tmp="$WORK_DIR/rc"; grep -vE -- "$pattern" "$rc" > "$tmp"
        if [[ "$rc" == *bash* || "$rc" == *.profile ]] && bash -n "$rc" 2>/dev/null && ! bash -n "$tmp" 2>/dev/null; then
            warn "Left $rc alone: removing the lines would break it."; continue
        fi
        cat "$tmp" > "$rc"
        info "Cleaned ${rc/#$HOME/\~}. The old version is ${rc##*/}.codeready-backup"
    done
}

# Returns 0 when it is gone.
uninstall_key() {
    local spec="${1##*:}" key name src p owner cmd before did=0 pkgs=() rc=0
    key="${spec%%@*}"; LAST_ERROR=""
    if ! load_item "$key"; then
        LAST_ERROR="CodeReady does not know \"$key\"."; bad "$LAST_ERROR"; FAILED+=("$key"); emit "fail $key $LAST_ERROR"; return 1
    fi
    name="$I_NAME"; src="$I_SRC"
    emit "start $key"
    if ! is_installed "$key"; then info "$name is not installed."; SKIPPED+=("$name"); emit "skip $key"; return 0; fi
    step "Removing $name"

    # 1. npm, pip, cargo
    case "${src%%:*}" in
        npm) IFS=',' read -ra p <<< "${src#*:}"
             for p in "${p[@]}"; do in_list "$NPM_LIST" "$p" && { npm_global uninstall "$p" && did=1; }; done ;;
        pip) p="${src#*:}"; p="${p%%,*}"
             if in_list "$PIP_LIST" "$p"; then
                 before=""; [[ "$(python3 -m pip uninstall --help 2>/dev/null)" == *break-system-packages* ]] && before="--break-system-packages"
                 run "python3 -m pip uninstall -y $before $p" && did=1 || LAST_ERROR="pip could not remove $p"
             fi ;;
        cargo) is_cmd cargo && run "cargo uninstall ${src#*:}" && did=1 ;;
    esac
    [[ "$key" == efcore ]] && run "dotnet tool uninstall --global dotnet-ef" && did=1

    # 2. Flatpak and Snap
    p="${FLATPAK_MAP[$key]:-}"
    [[ -n "$p" ]] && in_list "$FLATPAK_LIST" "$p" && { run "flatpak uninstall -y --noninteractive $p" && did=1 || LAST_ERROR="Flatpak could not remove $p"; }
    p="${SNAP_MAP[$key]:-}"
    [[ -n "$p" ]] && in_list "$SNAP_LIST" "$p" && { run "sudo snap remove $p" && did=1 || LAST_ERROR="Snap could not remove $p"; }

    # 3. What an installer put into a folder of its own
    if [[ -d "$HOME/.local/opt/$key" ]]; then
        for p in "$HOME/.local/bin"/*; do [[ -L "$p" && "$(readlink "$p")" == "$HOME/.local/opt/$key/"* ]] && remove_path "$p"; done
        remove_path "$HOME/.local/opt/$key" && did=1
    fi
    for p in ${INSTALL_DIRS[$key]:-}; do
        p=$(expand_home "$p")
        [[ -e "$p" ]] && { remove_path "$p" && did=1; }
    done
    [[ -n "${RC_LINES[$key]:-}" ]] && clean_rc "${RC_LINES[$key]}"

    # 4. System packages: first the ones we know, then whoever owns what is
    # still there (an AUR build, another package's "lua", ...)
    for before in 1 2 3; do
        hash -r; pkgs=()
        cmd=$(find_cmd "$I_CMDS") || { [[ $before -eq 1 && $did -eq 0 ]] || break; cmd=""; }
        for p in $(native_name "$key"); do
            [[ "$p" == --* || "$p" =~ $PROTECTED || ( "$key" == cpp && "$p" == cmake ) ]] && continue
            pkg_present "$p" && pkgs+=("$p")
        done
        if [[ ${#pkgs[@]} -eq 0 && -n "$cmd" && "$PKG" != brew ]]; then
            owner=$(pkg_owner "$(command -v "$cmd")")
            if [[ "$owner" =~ $PROTECTED || "$key" == python ]]; then LAST_ERROR="$name is part of the operating system and stays."
            elif [[ -n "$owner" ]]; then pkgs=("$owner"); fi
        fi
        [[ ${#pkgs[@]} -gt 0 ]] && native_remove "${pkgs[@]}" && did=1 || break
        [[ $DRY_RUN -eq 1 ]] && break
    done

    refresh_lists
    if [[ $DRY_RUN -eq 0 ]] && is_installed "$key"; then
        rc=1; cmd=$(find_cmd "$I_CMDS") || cmd=""
        : "${LAST_ERROR:=Still found${cmd:+ at $(command -v "$cmd")}. It was not installed in a way CodeReady can undo.}"
    fi
    if [[ $rc -ne 0 ]]; then bad "$name: $LAST_ERROR"; FAILED+=("$name"); emit "fail $key $LAST_ERROR"; return 1; fi
    good "$name removed."; UNINSTALLED+=("$name"); emit "ok $key"
    offer_config_removal "$key" "$name"
    return 0
}

offer_config_removal() {
    local p found=()
    for p in ${CONFIG_MAP[$1]:-}; do p=$(expand_home "$p"); [[ -e "$p" ]] && found+=("$p"); done
    [[ ${#found[@]} -gt 0 ]] || return 0
    if [[ $INTERACTIVE -eq 1 && $ASSUME_YES -eq 0 ]] && ask "Also delete its settings and data? (${found[*]})" n; then
        for p in "${found[@]}"; do remove_path "$p" && info "Deleted $p"; done
    else
        info "Settings kept: ${found[*]}"
    fi
    return 0
}

# ================================================================
# 8. VERSION LOOKUP
# ================================================================
first_version() { [[ "$1" =~ [0-9]+\.[0-9]+[0-9.]* ]] && printf '%s' "${BASH_REMATCH[0]%.}"; }

# A program that hangs must not hang the scan.
with_timeout() { if is_cmd timeout; then timeout -k 1 "$@"; elif is_cmd gtimeout; then gtimeout "$@"; else shift; "$@"; fi; }

get_cmd_version() {
    local cmd="$1" flag="${2:---version}" ver
    is_cmd "$cmd" || { echo ""; return; }
    # shellcheck disable=SC2086
    # "Picked up JAVA_TOOL_OPTIONS: ..." may hold an IP address that looks like a version
    ver=$(first_version "$(with_timeout 10 "$cmd" $flag 2>&1 </dev/null | grep -vE '^(Picked up|Erlang)' | head -8)")
    echo "${ver:-found}"
}

# Query installed package version from the system package manager.
# Fast (no app launch) — used for GUI IDEs where running --version is slow
# or unreliable. Tries each candidate package name, returns first hit.
get_pkg_version() {
    local pkg v=""
    for pkg in "$@"; do
        v=""
        case "$PKG" in
            pacman) v=$(pacman -Q "$pkg" 2>/dev/null | awk '{print $2}') ;;
            apt)    v=$(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null) ;;
            dnf|zypper)
                    rpm -q "$pkg" &>/dev/null && v=$(rpm -q --qf '%{VERSION}' "$pkg" 2>/dev/null) ;;
            brew)   v=$(brew list --versions "$pkg" 2>/dev/null | awk '{print $2}') ;;
        esac
        # Clean display: strip epoch prefix (1:2.43.0 -> 2.43.0) and release suffix (2025.1-2 -> 2025.1)
        v="${v#*:}"
        v="${v%%-*}"
        [[ -n "$v" ]] && { echo "$v"; return 0; }
    done
    echo ""
}

# Presence + package-manager version for GUI apps: prints version if the
# package manager knows it, "installed" if only the command exists, "" if absent.
gui_app_ver() {
    local cmd="$1"; shift
    command -v "$cmd" &>/dev/null || { echo ""; return; }
    local v
    v=$(get_pkg_version "$@")
    [[ -n "$v" ]] && echo "$v" || echo "installed"
}

# ================================================================
# 9. SYSTEM SCAN - what is installed, on the screen
# ================================================================
system_scan() {
    section "System Scan"
    echo -e "  ${GRAY}Scanning your system for installed software...${NC}"
    echo ""

    # Detect languages
    local py_ver=$(get_cmd_version python3)
    [[ -z "$py_ver" ]] && py_ver=$(get_cmd_version python)
    local node_ver=""
    if [[ -s "$HOME/.nvm/nvm.sh" ]]; then
        source "$HOME/.nvm/nvm.sh" 2>/dev/null
        node_ver=$(get_cmd_version node "-v" | sed 's/^v//')
    else
        node_ver=$(get_cmd_version node "-v" | sed 's/^v//')
    fi
    local java_ver=$(java -version 2>&1 | head -1 | grep -oP '\d+[\.\d]*' | head -1)
    local dotnet_ver=$(get_cmd_version dotnet "--version")
    local gcc_ver=$(get_cmd_version gcc "--version")
    local go_ver=$(get_cmd_version go "version" | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    [[ -z "$go_ver" ]] && go_ver=$(go version 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local rust_ver=""
    [[ -s "$HOME/.cargo/env" ]] && source "$HOME/.cargo/env" 2>/dev/null
    rust_ver=$(get_cmd_version rustc "--version")
    local php_ver=$(get_cmd_version php "--version")
    local ruby_ver=$(get_cmd_version ruby "--version")
    local kotlin_ver=$(get_cmd_version kotlin "-version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local dart_ver=$(get_cmd_version dart "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local zig_ver=$(get_cmd_version zig "version")
    local ts_ver=$(get_cmd_version tsc "--version")
    local elixir_ver=$(get_cmd_version elixir "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local scala_ver=$(get_cmd_version scala "-version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local julia_ver=$(get_cmd_version julia "--version")
    local swift_ver=$(get_cmd_version swift "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local mojo_ver=$(get_cmd_version mojo "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local flutter_ver=$(get_cmd_version flutter "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local wasmtime_ver=$(get_cmd_version wasmtime "--version")
    local wasmer_ver=$(get_cmd_version wasmer "--version")
    local r_ver=$(get_cmd_version R "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local lua_ver=$(get_cmd_version lua "-v" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local ghc_ver=$(get_cmd_version ghc "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local perl_ver=$(get_cmd_version perl "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local erlang_ver=$(erl -eval 'erlang:display(erlang:system_info(otp_release)), halt().' -noshell 2>/dev/null | tr -d '"')
    local ocaml_ver=$(get_cmd_version ocaml "--version")
    local gfortran_ver=$(get_cmd_version gfortran "--version")
    local dmd_ver=$(get_cmd_version ldc2 "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local nim_ver=$(get_cmd_version nim "--version")
    local crystal_ver=$(get_cmd_version crystal "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local vlang_ver=$(get_cmd_version v "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local gleam_ver=$(get_cmd_version gleam "--version")
    local solc_ver=$(get_cmd_version solcjs "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local groovy_ver=$(get_cmd_version groovy "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local gnat_ver=$(get_cmd_version gnat "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local cobc_ver=$(get_cmd_version cobc "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local sbcl_ver=$(get_cmd_version sbcl "--version")
    local racket_ver=$(get_cmd_version racket "--version" 2>&1 | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local objc_ver=""
    if command -v gobjc &>/dev/null; then
        objc_ver=$(get_cmd_version gobjc "--version")
    elif command -v clang &>/dev/null; then
        local _clang_v
        _clang_v=$(get_cmd_version clang "--version")
        [[ -n "$_clang_v" && "$_clang_v" != "found" ]] && objc_ver="via clang $_clang_v" || objc_ver="via clang"
    fi

    # Detect IDEs/Editors
    local code_ver=$(get_cmd_version code "--version" 2>/dev/null | head -1)
    local codium_ver=$(get_cmd_version codium "--version" 2>/dev/null | head -1)
    local nvim_ver=$(get_cmd_version nvim "--version")
    local vim_ver=$(get_cmd_version vim "--version" 2>&1 | grep -oP '\d+\.\d+' | head -1)
    local cursor_ver=$(gui_app_ver cursor cursor cursor-bin cursor-editor)
    local sublime_ver=$(gui_app_ver subl sublime-text sublime-text-4 sublime-text-bin)
    local emacs_ver=$(get_cmd_version emacs "--version")
    local zed_ver=$(gui_app_ver zed zed zed-editor)
    local windsurf_ver=$(gui_app_ver windsurf windsurf windsurf-bin)
    local antigravity_ver=$(gui_app_ver antigravity antigravity antigravity-bin)
    local fleet_ver=$(gui_app_ver fleet jetbrains-fleet fleet)
    local idea_ver=$(gui_app_ver idea intellij-idea-community-edition intellij-idea-ce intellij-idea-community)
    [[ -z "$idea_ver" ]] && idea_ver=$(gui_app_ver intellij-idea-community intellij-idea-community-edition intellij-idea-ce intellij-idea-community)
    local pycharm_ver=$(gui_app_ver pycharm pycharm-community-edition pycharm-community pycharm-ce)
    local webstorm_ver=$(gui_app_ver webstorm webstorm)
    local goland_ver=$(gui_app_ver goland goland)
    local clion_ver=$(gui_app_ver clion clion)
    local rider_ver=$(gui_app_ver rider rider)
    local rustrover_ver=$(gui_app_ver rustrover rustrover)
    local eclipse_ver=$(gui_app_ver eclipse eclipse-java eclipse-jee eclipse)
    local netbeans_ver=$(gui_app_ver netbeans netbeans apache-netbeans)
    local android_ver=$(gui_app_ver studio android-studio)
    [[ -z "$android_ver" ]] && android_ver=$(gui_app_ver android-studio android-studio)
    local notepadpp_ver=$(gui_app_ver notepad++ notepad-plus-plus notepadpp)

    # Detect tools
    local git_ver=$(get_cmd_version git "--version")
    local docker_ver=$(get_cmd_version docker "--version")
    local cmake_ver=$(get_cmd_version cmake "--version")
    local gh_ver=$(get_cmd_version gh "--version")

    # Cloud CLIs (v2.3.3)
    local az_ver=$(get_cmd_version az "--version")
    local aws_ver=$(get_cmd_version aws "--version")
    local gcloud_ver=$(get_cmd_version gcloud "--version")
    local aliyun_ver=$(get_cmd_version aliyun "version")
    local oci_ver=$(get_cmd_version oci "--version")
    local doctl_ver=$(get_cmd_version doctl "version")
    local hcloud_ver=$(get_cmd_version hcloud "version")
    local yc_ver=$(get_cmd_version yc "version")
    local ibmcloud_ver=$(get_cmd_version ibmcloud "--version")
    local wrangler_ver=$(get_cmd_version wrangler "--version")
    local vultr_ver=$(get_cmd_version vultr-cli "version")
    local linode_ver=$(get_cmd_version linode-cli "--version")
    local scw_ver=$(get_cmd_version scw "version")
    local tccli_ver=$(get_cmd_version tccli "--version")
    local heroku_ver=$(get_cmd_version heroku "--version")
    local fly_ver=$(get_cmd_version flyctl "version")
    [[ -z "$fly_ver" ]] && fly_ver=$(get_cmd_version fly "version")

    # Detect package managers / frameworks
    local npm_ver=$(get_cmd_version npm "--version")
    local yarn_ver=$(get_cmd_version yarn "--version")
    local pnpm_ver=$(get_cmd_version pnpm "--version")
    local bun_ver=$(get_cmd_version bun "--version")
    local uv_ver=$(get_cmd_version uv "--version")
    local poetry_ver=$(get_cmd_version poetry "--version")
    local pipx_ver=$(get_cmd_version pipx "--version")
    local conda_ver=$(get_cmd_version conda "--version")
    local pip_ver=$(get_cmd_version pip3 "--version")
    [[ -z "$pip_ver" ]] && pip_ver=$(get_cmd_version pip "--version")
    local terraform_ver=$(get_cmd_version terraform "--version")
    local kubectl_ver=$(get_cmd_version kubectl "version --client --short" 2>/dev/null | grep -oP '\d+\.\d+[\.\d]*' | head -1)
    local helm_ver=$(get_cmd_version helm "version --short" 2>/dev/null | grep -oP '\d+\.\d+[\.\d]*' | head -1)

    # Latest versions (our recommendations)
    declare -A LATEST=(
        [python]="latest" [nodejs]="latest" [java]="latest" [dotnet]="latest" [gcc]="—"
        [go]="latest" [rust]="latest" [php]="latest" [ruby]="latest" [kotlin]="latest"
        [dart]="latest" [zig]="latest" [typescript]="latest" [elixir]="latest"
        [scala]="latest" [julia]="latest" [swift]="latest"
        [vscode]="latest" [nvim]="latest" [git]="latest" [docker]="latest"
        [cmake]="latest" [gh]="latest"
        [npm]="latest" [yarn]="latest" [pnpm]="latest" [bun]="latest"
        [uv]="latest" [poetry]="latest" [conda]="latest"
        [terraform]="latest" [kubectl]="latest" [helm]="latest"
    )

    # Display function
    show_item() {
        local name="$1" current="$2" recommended="$3" width=16
        local padded
        padded=$(printf "%-${width}s" "$name")
        if [[ -z "$current" ]]; then
            echo -e "    ${GRAY}${padded}${NC}  ${GRAY}—  not installed${NC}"
        elif [[ "$current" == "installed" || "$current" == "found" ]]; then
            echo -e "    ${GREEN}${padded}${NC}  ${GREEN}yes${NC}"
        elif [[ "$recommended" == "latest" || "$recommended" == "—" ]]; then
            echo -e "    ${GREEN}${padded}${NC}  ${GREEN}${current}${NC}"
        elif [[ "$current" == "$recommended"* ]]; then
            echo -e "    ${GREEN}${padded}${NC}  ${GREEN}${current}${NC}  ${GREEN}up to date${NC}"
        else
            echo -e "    ${YELLOW}${padded}${NC}  ${YELLOW}${current}${NC}  ${CYAN}⬆ ${recommended} available${NC}"
        fi
    }

    # Print scan results
    echo -e "  ${BOLD}${CYAN}Languages and Runtimes:${NC}"
    show_item "Python"     "$py_ver"     "${LATEST[python]}"
    show_item "Node.js"    "$node_ver"   "${LATEST[nodejs]}"
    show_item "Java (JDK)" "$java_ver"   "${LATEST[java]}"
    show_item ".NET SDK"   "$dotnet_ver" "${LATEST[dotnet]}"
    show_item "C/C++ (GCC)" "$gcc_ver"   "${LATEST[gcc]}"
    show_item "Go"         "$go_ver"     "${LATEST[go]}"
    show_item "Rust"       "$rust_ver"   "${LATEST[rust]}"
    show_item "PHP"        "$php_ver"    "${LATEST[php]}"
    show_item "Ruby"       "$ruby_ver"   "${LATEST[ruby]}"
    show_item "Kotlin"     "$kotlin_ver" "${LATEST[kotlin]}"
    show_item "Dart"       "$dart_ver"   "${LATEST[dart]}"
    show_item "Swift"      "$swift_ver"  "${LATEST[swift]}"
    show_item "Zig"        "$zig_ver"    "${LATEST[zig]}"
    show_item "Mojo"       "$mojo_ver"   "latest"
    show_item "TypeScript" "$ts_ver"     "${LATEST[typescript]}"
    show_item "Elixir"     "$elixir_ver" "${LATEST[elixir]}"
    show_item "Scala"      "$scala_ver"  "${LATEST[scala]}"
    show_item "Julia"      "$julia_ver"  "${LATEST[julia]}"
    local wasm_label=""
    [[ -n "$wasmtime_ver" ]] && wasm_label="wasmtime $wasmtime_ver"
    [[ -n "$wasmer_ver" ]] && wasm_label="${wasm_label:+$wasm_label, }wasmer $wasmer_ver"
    show_item "WebAssembly" "$wasm_label" "latest"
    show_item "Flutter"    "$flutter_ver" "latest"
    show_item "R"          "$r_ver"       "latest"
    show_item "Lua"        "$lua_ver"     "latest"
    show_item "Haskell"    "$ghc_ver"     "latest"
    show_item "Perl"       "$perl_ver"    "latest"
    show_item "Erlang"     "$erlang_ver"  "latest"
    show_item "OCaml"      "$ocaml_ver"   "latest"
    show_item "Fortran"    "$gfortran_ver" "latest"
    show_item "D (LDC)"    "$dmd_ver"     "latest"
    show_item "Nim"        "$nim_ver"     "latest"
    show_item "Crystal"    "$crystal_ver" "latest"
    show_item "V"          "$vlang_ver"   "latest"
    show_item "Gleam"      "$gleam_ver"   "latest"
    show_item "Solidity"   "$solc_ver"    "latest"
    show_item "Groovy"     "$groovy_ver"  "latest"
    show_item "Ada (GNAT)" "$gnat_ver"    "latest"
    show_item "COBOL"      "$cobc_ver"    "latest"
    show_item "Lisp (SBCL)" "$sbcl_ver"  "latest"
    show_item "Racket"     "$racket_ver"  "latest"
    show_item "Obj-C"      "$objc_ver"    "latest"
    echo ""

    echo -e "  ${BOLD}${CYAN}IDEs and Editors:${NC}"
    show_item "VS Code"      "$code_ver"        "latest"
    show_item "VSCodium"     "$codium_ver"      "latest"
    show_item "Antigravity"  "$antigravity_ver" "latest"
    show_item "Cursor"       "$cursor_ver"      "latest"
    show_item "Zed"          "$zed_ver"         "latest"
    show_item "Windsurf"     "$windsurf_ver"    "latest"
    show_item "Sublime"      "$sublime_ver"     "latest"
    show_item "Vim"          "$vim_ver"         "latest"
    show_item "Neovim"       "$nvim_ver"        "latest"
    show_item "GNU Emacs"    "$emacs_ver"       "latest"
    show_item "IntelliJ"     "$idea_ver"        "latest"
    show_item "PyCharm"      "$pycharm_ver"     "latest"
    show_item "WebStorm"     "$webstorm_ver"    "latest"
    show_item "GoLand"       "$goland_ver"      "latest"
    show_item "CLion"        "$clion_ver"       "latest"
    show_item "Rider"        "$rider_ver"       "latest"
    show_item "RustRover"    "$rustrover_ver"   "latest"
    show_item "Fleet"        "$fleet_ver"       "latest"
    show_item "Eclipse"      "$eclipse_ver"     "latest"
    show_item "NetBeans"     "$netbeans_ver"    "latest"
    show_item "Android St."  "$android_ver"     "latest"
    show_item "Notepad++"    "$notepadpp_ver"   "latest"
    echo ""

    echo -e "  ${BOLD}${CYAN}Developer Tools:${NC}"
    show_item "Git"        "$git_ver"    "${LATEST[git]}"
    show_item "Docker"     "$docker_ver" "${LATEST[docker]}"
    show_item "CMake"      "$cmake_ver"  "${LATEST[cmake]}"
    show_item "GitHub CLI" "$gh_ver"     "${LATEST[gh]}"
    echo ""

    echo -e "  ${BOLD}${CYAN}Cloud CLIs:${NC}"
    show_item "Azure CLI"    "$az_ver"     "latest"
    show_item "AWS CLI"      "$aws_ver"    "latest"
    show_item "Google Cloud" "$gcloud_ver" "latest"
    show_item "Alibaba"      "$aliyun_ver" "latest"
    show_item "Oracle OCI"   "$oci_ver"    "latest"
    show_item "DigitalOcean" "$doctl_ver"  "latest"
    show_item "hcloud"       "$hcloud_ver" "latest"
    show_item "Yandex Cloud" "$yc_ver"     "latest"
    show_item "IBM Cloud"    "$ibmcloud_ver" "latest"
    show_item "Cloudflare"   "$wrangler_ver" "latest"
    show_item "Vultr"        "$vultr_ver"  "latest"
    show_item "Linode"       "$linode_ver" "latest"
    show_item "Scaleway"     "$scw_ver"    "latest"
    show_item "Tencent"      "$tccli_ver"  "latest"
    show_item "Heroku"       "$heroku_ver" "latest"
    show_item "Fly.io"       "$fly_ver"    "latest"
    echo ""

    echo -e "  ${BOLD}${CYAN}Package Managers:${NC}"
    show_item "npm"        "$npm_ver"    "${LATEST[npm]}"
    show_item "Yarn"       "$yarn_ver"   "${LATEST[yarn]}"
    show_item "pnpm"       "$pnpm_ver"   "${LATEST[pnpm]}"
    show_item "Bun"        "$bun_ver"    "${LATEST[bun]}"
    show_item "uv"         "$uv_ver"     "${LATEST[uv]}"
    show_item "Poetry"     "$poetry_ver" "${LATEST[poetry]}"
    show_item "pipx"       "$pipx_ver"   "latest"
    show_item "Conda"      "$conda_ver"  "${LATEST[conda]}"
    show_item "Terraform"  "$terraform_ver" "${LATEST[terraform]}"
    show_item "kubectl"    "$kubectl_ver" "${LATEST[kubectl]}"
    show_item "Helm"       "$helm_ver"   "${LATEST[helm]}"
    echo ""

    # Frameworks — npm globals
    echo -e "  ${BOLD}${CYAN}Frameworks (npm global):${NC}"
    local npm_globals=""
    if command -v npm &>/dev/null; then
        # Strip tree prefixes — npm may print unicode (├── └──) or ASCII (+-- `--)
        npm_globals=$(npm list -g --depth=0 2>/dev/null | tail -n +2 | sed -E 's/^[^@A-Za-z0-9]+//')
    fi

    check_npm_fw() {
        local name="$1" pkg="$2"
        local line ver=""
        line=$(echo "$npm_globals" | grep -i -- "^${pkg}@" | head -1)
        if [[ -n "$line" ]]; then
            ver="${line##*@}"      # version after the last @ (handles @scope/pkg@x.y.z)
            ver="${ver%% *}"       # strip trailing "-> path" for linked packages
            [[ -z "$ver" ]] && ver="found"
        fi
        show_item "$name" "$ver" "latest"
    }

    check_npm_fw "React (CRA)"    "create-react-app"
    check_npm_fw "Next.js"        "create-next-app"
    check_npm_fw "Vue CLI"        "@vue/cli"
    check_npm_fw "Nuxt (nuxi)"    "nuxi"
    check_npm_fw "Angular CLI"    "@angular/cli"
    check_npm_fw "SvelteKit"      "create-svelte"
    check_npm_fw "Vite"           "create-vite"
    check_npm_fw "Astro"          "create-astro"
    check_npm_fw "Remix"          "create-remix"
    check_npm_fw "Express"        "express-generator"
    check_npm_fw "NestJS"         "@nestjs/cli"
    check_npm_fw "Tailwind CSS"   "tailwindcss"
    check_npm_fw "Bootstrap"      "bootstrap"
    check_npm_fw "React Native"   "react-native-cli"
    check_npm_fw "Expo"           "expo-cli"
    check_npm_fw "Ionic CLI"      "@ionic/cli"
    check_npm_fw "Electron"       "electron"
    echo ""

    # Frameworks — pip packages
    echo -e "  ${BOLD}${CYAN}Frameworks (pip):${NC}"
    local pip_list=""
    if command -v pip3 &>/dev/null; then
        pip_list=$(pip3 list --format=columns 2>/dev/null | tail -n +3 | awk '{print tolower($1)" "$2}')
    elif command -v pip &>/dev/null; then
        pip_list=$(pip list --format=columns 2>/dev/null | tail -n +3 | awk '{print tolower($1)" "$2}')
    fi

    check_pip_fw() {
        local name="$1" pkg="$2"
        local ver=""
        ver=$(echo "$pip_list" | awk -v p="$pkg" '$1 == p {print $2; exit}')
        show_item "$name" "$ver" "latest"
    }

    check_pip_fw "VenvStudio"   "venvstudio"
    check_pip_fw "Django"       "django"
    check_pip_fw "Flask"        "flask"
    check_pip_fw "FastAPI"      "fastapi"
    check_pip_fw "Streamlit"    "streamlit"
    check_pip_fw "Flet"         "flet"
    check_pip_fw "CustomTkinter" "customtkinter"
    echo ""

    # Frameworks — cargo (Rust) tools
    echo -e "  ${BOLD}${CYAN}Frameworks (cargo):${NC}"
    local cargo_list=""
    if command -v cargo &>/dev/null; then
        cargo_list=$(cargo install --list 2>/dev/null | awk '/^[A-Za-z0-9_-]+ v[0-9]/ {gsub(/[v:]/,"",$2); print $1" "$2}')
    fi

    check_cargo_fw() {
        local name="$1" pkg="$2" ver=""
        ver=$(echo "$cargo_list" | awk -v p="$pkg" '$1 == p {print $2; exit}')
        show_item "$name" "$ver" "latest"
    }

    check_cargo_fw "cargo-watch" "cargo-watch"
    check_cargo_fw "wasm-pack"   "wasm-pack"
    check_cargo_fw "Tauri CLI"   "tauri-cli"
    echo ""

    # Frameworks — .NET (Blazor ships inside the SDK; MAUI is a workload)
    echo -e "  ${BOLD}${CYAN}Frameworks (.NET):${NC}"
    local blazor_status="" maui_status=""
    if [[ -n "$dotnet_ver" ]]; then
        blazor_status="via .NET $dotnet_ver"
        local dotnet_workloads
        dotnet_workloads=$(dotnet workload list 2>/dev/null)
        if echo "$dotnet_workloads" | grep -qiw "maui"; then
            maui_status=$(echo "$dotnet_workloads" | awk 'tolower($1) ~ /^maui/ {print $2; exit}')
            [[ -z "$maui_status" ]] && maui_status="installed"
        fi
    fi
    local aspnet_status="" efcore_status=""
    if [[ -n "$dotnet_ver" ]]; then
        aspnet_status=$(dotnet --list-runtimes 2>/dev/null | awk '$1 == "Microsoft.AspNetCore.App" {print $2}' | sort -V | tail -1)
        efcore_status=$(dotnet tool list --global 2>/dev/null | awk 'tolower($1) == "dotnet-ef" {print $2; exit}')
    fi
    show_item "Blazor"     "$blazor_status" "latest"
    show_item "ASP.NET"    "$aspnet_status" "latest"
    show_item ".NET MAUI"  "$maui_status"   "latest"
    show_item "EF Core"    "$efcore_status" "latest"
    echo ""

    # Count stats
    local installed_count=0 update_count=0 missing_count=0
    for v in "$py_ver" "$node_ver" "$java_ver" "$dotnet_ver" "$gcc_ver" "$go_ver" "$rust_ver" "$php_ver" "$ruby_ver" "$git_ver" "$docker_ver" "$code_ver" "$npm_ver"; do
        if [[ -n "$v" ]]; then
            ((installed_count++))
        else
            ((missing_count++))
        fi
    done

    echo -e "  ${BOLD}────────────────────────────────────────${NC}"
    echo -e "  ${GREEN}✓ ${installed_count} installed${NC}  ${GRAY}|${NC}  ${GRAY}— ${missing_count} not found${NC}"
    echo ""

    # Offer auto-upgrade
    read -rp "  Continue to profile selection? (Y/n): " scan_choice
    [[ "$scan_choice" == "n" || "$scan_choice" == "N" ]] && { info "Exited."; exit 0; }
    echo ""
}

# ================================================================
# 10. INTERACTIVE MENUS
# ================================================================
keys_of() {             # keys_of <category...>: catalog keys that fit this system
    local c line I_CAT I_KEY I_NAME I_CMDS I_FLAG I_SRC I_DESC
    for c in "$@"; do
        for line in "${CATALOG[@]}"; do
            IFS='|' read -r I_CAT I_KEY I_NAME I_CMDS I_FLAG I_SRC I_DESC <<< "$line"
            [[ "$I_CAT" == "$c" ]] && item_supported && echo "$I_KEY"
        done
    done
}

key_names() {           # "nodejs git" -> "Node.js, Git"
    local k out=""
    for k in "$@"; do load_item "$k" && item_supported && out+="${out:+, }$I_NAME"; done
    echo "$out"
}

add_unique() {          # add_unique <array name> <item...>
    local -n _au_list=$1; shift
    local _au_item
    for _au_item in "$@"; do [[ " ${_au_list[*]} " == *" $_au_item "* ]] || _au_list+=("$_au_item"); done
    return 0
}

# expand_choice "1 3-5 a" <count>  -> 1 3 4 5
expand_choice() {
    local token i
    for token in ${1//,/ }; do
        if [[ "$token" == [aA] ]]; then seq 1 "$2"
        elif [[ "$token" =~ ^([0-9]{1,3})-([0-9]{1,3})$ ]]; then
            for ((i = 10#${BASH_REMATCH[1]}; i <= 10#${BASH_REMATCH[2]} && i <= $2; i++)); do ((i >= 1)) && echo "$i"; done
        elif [[ "$token" =~ ^[0-9]{1,3}$ ]] && ((10#$token >= 1 && 10#$token <= $2)); then echo "$((10#$token))"
        fi
    done | sort -nu
}

# The menus add what was chosen to PICKED. (Passing an array by name breaks as
# soon as the function has a variable with the same name.)
PICKED=()

# pick_items <title> <key...>
pick_items() {
    local title="$1"; shift
    local keys=("$@") i choice n mark
    section "$title"
    for i in "${!keys[@]}"; do
        load_item "${keys[$i]}"; mark=" "
        is_installed "${keys[$i]}" && mark="${GREEN}${S_OK}${NC}"
        printf "  ${CYAN}%3d${NC} %b %-18s ${GRAY}%s${NC}\n" "$((i + 1))" "$mark" "$I_NAME" "$I_DESC"
    done
    echo ""
    read -rp "  Numbers (1 4 7-9), a for all, Enter for none: " choice || choice=""
    for n in $(expand_choice "$choice" "${#keys[@]}"); do add_unique PICKED "${keys[$((n - 1))]}"; done
    return 0
}

profile_keys() {        # profile_keys <id>
    local line id en tr keys
    for line in "${PROFILES[@]}"; do
        IFS='|' read -r id en tr keys <<< "$line"
        [[ "$id" == "$1" ]] && { echo "$keys"; return 0; }
    done
    return 1
}

# Sets PICK_CUSTOM / PICK_ALL for the two special entries.
PICK_CUSTOM=0; PICK_ALL=0
pick_profiles() {
    local line id en tr keys choice n
    section "Profiles"
    for line in "${PROFILES[@]}"; do
        IFS='|' read -r id en tr keys <<< "$line"
        # shellcheck disable=SC2086
        printf "  ${CYAN}%3d${NC} ${BOLD}%-24s${NC} ${GRAY}%s${NC}\n" "$id" "$en" "$(key_names $keys)"
    done
    echo ""
    printf "  ${CYAN}%3d${NC} ${BOLD}%-24s${NC} ${GRAY}%s${NC}\n" 16 "Choose yourself" "Pick languages, editors, frameworks and tools one by one"
    printf "  ${CYAN}%3d${NC} ${BOLD}%-24s${NC} ${GRAY}%s${NC}\n" 17 "Everything" "All of it, 30 to 50 GB"
    echo ""
    read -rp "  Numbers, several are fine (1 5 9): " choice || choice=""
    for n in $(expand_choice "$choice" 17); do
        case "$n" in
            16) PICK_CUSTOM=1 ;;
            17) PICK_ALL=1 ;;
            *)  # shellcheck disable=SC2046
                add_unique PICKED $(profile_keys "$n") ;;
        esac
    done
}

ask_version() {         # prints key or key@version
    local key="$1" list choice i
    read -ra list <<< "${VERSIONS[$key]}"
    load_item "$key"
    { echo ""; echo -e "  ${BOLD}$I_NAME${NC}"
      for i in "${!list[@]}"; do echo -e "  ${CYAN}$(printf %3d $((i + 1)))${NC} ${list[$i]} ${GRAY}${VERSION_NOTE[$key:${list[$i]}]:-}${NC}"; done; } >&2
    read -rp "  Version [1]: " choice || choice=""
    [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#list[@]})) || choice=1
    # the distribution's own Python is the better default on Linux
    if [[ "$key" == python && "$choice" == 1 && "$PKG" != brew ]]; then echo python; else echo "$key@${list[$((choice - 1))]}"; fi
}

summary() {
    section "Summary"
    [[ ${#INSTALLED[@]}   -gt 0 ]] && echo -e "  ${GREEN}$([[ $DRY_RUN -eq 1 ]] && echo "Would install" || echo "Installed    ")${NC}    $(printf '%s, ' "${INSTALLED[@]}" | sed 's/, $//')"
    [[ ${#UNINSTALLED[@]} -gt 0 ]] && echo -e "  ${GREEN}Removed${NC}          $(printf '%s, ' "${UNINSTALLED[@]}" | sed 's/, $//')"
    [[ ${#SKIPPED[@]}     -gt 0 ]] && echo -e "  ${GRAY}Nothing to do${NC}    $(printf '%s, ' "${SKIPPED[@]}" | sed 's/, $//')"
    [[ ${#FAILED[@]}      -gt 0 ]] && echo -e "  ${RED}Did not work${NC}     $(printf '%s, ' "${FAILED[@]}" | sed 's/, $//')"
    [[ ${#FAILED[@]} -gt 0 && $STREAM -eq 0 && $DRY_RUN -eq 0 ]] && echo -e "  ${GRAY}The full output is in $LOG_FILE${NC}"
    [[ ${#INSTALLED[@]} -gt 0 && $STREAM -eq 0 && $DRY_RUN -eq 0 ]] && echo -e "  ${GRAY}Open a new terminal to use what was installed.${NC}"
    echo ""
}

run_keys() {            # run_keys install|uninstall <key...>
    local action="$1" k total i=0; shift
    total=$#
    for k in "$@"; do
        # the GUI creates this file when "Stop" is pressed
        [[ -n "${CODEREADY_STOP:-}" && -e "$CODEREADY_STOP" ]] && { emit stopped; break; }
        i=$((i + 1))
        [[ $total -gt 1 ]] && echo -e "  ${GRAY}$i of $total${NC}"
        "${action}_key" "$k"
    done
    summary
    [[ ${#FAILED[@]} -eq 0 ]]
}

uninstall_flow() {
    local keys=() all=() k choice
    # shellcheck disable=SC2046
    for k in $(keys_of language ide framework tool cloud); do is_installed "$k" && all+=("$k"); done
    [[ ${#all[@]} -gt 0 ]] || { info "Nothing that CodeReady knows is installed."; return 0; }
    section "Remove"
    echo -e "  ${CYAN}  1${NC} Pick from what is installed"
    echo -e "  ${CYAN}  2${NC} Everything a profile contains"
    echo ""
    read -rp "  Choice [1]: " choice || choice=""
    if [[ "$choice" == 2 ]]; then
        pick_profiles
        [[ $PICK_ALL -eq 1 ]] && PICKED=("${all[@]}")
        for k in "${PICKED[@]}"; do [[ " ${all[*]} " == *" $k "* ]] && keys+=("$k"); done
    else
        pick_items "Installed software" "${all[@]}"; keys=("${PICKED[@]}")
    fi
    [[ ${#keys[@]} -gt 0 ]] || { info "Nothing selected."; return 0; }
    echo ""; echo -e "  This removes: ${BOLD}$(key_names "${keys[@]}")${NC}"
    ask "Go ahead?" n || { info "Nothing was removed."; return 0; }
    LAST_ERROR=""
    run_keys uninstall "${keys[@]}"
}

install_flow() {
    local keys=() final=() k
    pick_profiles
    if [[ $PICK_ALL -eq 1 ]]; then
        warn "This installs every program in the list. Expect 30 to 50 GB and an hour or more."
        read -rp "  Type YES to continue: " k || k=""
        [[ "$k" == YES ]] || { info "Cancelled."; return 0; }
        # shellcheck disable=SC2046
        PICKED=($(keys_of language ide framework tool cloud))
    elif [[ $PICK_CUSTOM -eq 1 ]]; then
        # shellcheck disable=SC2046
        { pick_items "Languages" $(keys_of language)
          pick_items "Editors" $(keys_of ide)
          pick_items "Tools" $(keys_of tool)
          pick_items "Frameworks" $(keys_of framework)
          pick_items "Cloud command lines" $(keys_of cloud); }
    fi
    keys=("${PICKED[@]}")
    for k in "${keys[@]}"; do load_item "$k" && item_supported && ! is_installed "$k" && final+=("$k"); done
    if [[ ${#final[@]} -eq 0 ]]; then
        [[ ${#keys[@]} -gt 0 ]] && good "All of it is installed already." || info "Nothing selected."
        return 0
    fi
    for k in "${!final[@]}"; do [[ -n "${VERSIONS[${final[$k]}]:-}" ]] && final[k]=$(ask_version "${final[$k]}"); done
    section "Ready to install"
    echo -e "  $(key_names "${final[@]%%@*}")"
    echo ""
    ask "Start?" y || { info "Cancelled."; return 0; }
    # one password question now instead of one in the middle of the work
    [[ "$(sudo_state)" == password ]] && command sudo -v
    run_keys install "${final[@]}"
}

main() {
    local choice
    print_banner
    printf 'CodeReady %s log, %s\n' "$VERSION" "$(date)" > "$LOG_FILE"

    if [[ $HAS_REMOTE -eq 1 && "${REMOTE_MODE:-false}" != true ]]; then
        select_target
        if [[ "$REMOTE_MODE" == true ]]; then remote_interactive; exit $?; fi
    fi

    detect_os
    section "This machine"
    echo -e "  $OS_LABEL ${GRAY}packages with $PKG${NC}"
    system_scan

    section "What would you like to do?"
    echo -e "  ${CYAN}  1${NC} Install"
    echo -e "  ${CYAN}  2${NC} Remove"
    echo -e "  ${CYAN}  3${NC} Exit"
    echo ""
    read -rp "  Choice [1]: " choice || choice=3
    case "$choice" in
        2) uninstall_flow ;;
        3|q|Q) return 0 ;;
        *) install_flow ;;
    esac
}

# ================================================================
# 11. JSON FOR THE GUI
# ================================================================
export_scan_json() {
    local i line n=0 found=0 out="" ver helper=""
    detect_os; load_lists; work_dir
    # Version commands are slow one after another (the JVM ones above all),
    # so every program gets its own process.
    for i in "${!CATALOG[@]}"; do
        (
            IFS='|' read -r I_CAT I_KEY I_NAME I_CMDS I_FLAG I_SRC I_DESC <<< "${CATALOG[$i]}"
            item_supported || exit 0
            ver=null; inst=false
            if is_installed "$I_KEY"; then
                inst=true
                if [[ "$FOUND_VIA" == command && -n "$I_FLAG" && "$I_FLAG" != "-" ]]; then
                    v=$(get_cmd_version "$(find_cmd "$I_CMDS")" "$I_FLAG"); [[ "$v" != found ]] && ver="\"$v\""
                fi
            else FOUND_VIA=""; fi
            printf '{"key":"%s","name":"%s","category":"%s","version":%s,"installed":%s,"via":"%s","desc":"%s"}' \
                "$I_KEY" "$I_NAME" "$I_CAT" "$ver" "$inst" "$FOUND_VIA" "$I_DESC" > "$WORK_DIR/scan.$i"
        ) &
    done
    wait
    for i in "${!CATALOG[@]}"; do
        [[ -s "$WORK_DIR/scan.$i" ]] || continue
        line=$(< "$WORK_DIR/scan.$i"); out+="${out:+,}$line"; n=$((n + 1))
        [[ "$line" == *'"installed":true'* ]] && found=$((found + 1))
    done
    [[ "$PKG" == pacman ]] && helper=$(find_cmd "paru,yay")
    printf '{"version":"%s","system":"%s","manager":"%s","aur":"%s","flatpak":%s,"snap":%s,"sudo":"%s","items":[%s],"total":%d,"installed_count":%d,"missing_count":%d}\n' \
        "$VERSION" "${OS_LABEL//\"/}" "$PKG" "$helper" "$(is_cmd flatpak && echo true || echo false)" "$(is_cmd snap && echo true || echo false)" \
        "$(sudo_state)" "$out" "$n" "$found" "$((n - found))"
}

# ================================================================
# 12. COMMAND LINE
# ================================================================
usage() {
    cat <<USAGE
CodeReady $VERSION: developer environment setup for Linux and macOS

  ./codeready.sh                          interactive menu
  ./codeready.sh --list                   everything that can be installed, and its key
  ./codeready.sh --install go zed docker  install by key
  ./codeready.sh --install python@3.14    a particular version (Python, Node.js, Java, .NET)
  ./codeready.sh --profile 1 9            install profiles, numbered as in the menu
  ./codeready.sh --uninstall heroku       remove by key
  ./codeready.sh --scan-json              what is installed, as JSON

  --dry-run      show the commands without running them
  --yes, -y      answer yes to every question
  --version, --help

Another machine, over SSH:
  --remote HOST             the machine, or a name from ~/.ssh/config
  --remote-user NAME        default: your own user name
  --remote-port PORT        default: 22
  --remote-key FILE         private key
  --remote-ask-pass         ask for the password
  --remote-jump USER@HOST   go through a jump host
  --remote-strict           refuse hosts that are not in known_hosts yet
  --remote-scan             scan it and print JSON
  --remote-run              open the menu on that machine
  Without --remote-scan or --remote-run, --install, --uninstall and --profile
  run on that machine.

Output goes to $LOG_FILE (change it with CODEREADY_LOG).
USAGE
}

list_keys() {
    local c k
    for c in language ide framework tool cloud; do
        case "$c" in language) section Languages ;; ide) section Editors ;; framework) section Frameworks ;; tool) section Tools ;; *) section "Cloud command lines" ;; esac
        for k in $(keys_of "$c"); do load_item "$k"; printf "  ${CYAN}%-14s${NC} %-18s ${GRAY}%s${NC}\n" "$k" "$I_NAME" "$I_DESC"; done
    done
    section Profiles
    for c in "${PROFILES[@]}"; do IFS='|' read -r k c _ <<< "$c"; printf "  ${CYAN}%-14s${NC} %s\n" "$k" "$c"; done
    echo ""
}

# --- SSH module (optional, a lone codeready.sh still works) ------
HAS_REMOTE=0; REMOTE_MODE=false
if [[ -f "$SCRIPT_DIR/ssh_remote_module.sh" ]]; then
    # shellcheck source=ssh_remote_module.sh
    source "$SCRIPT_DIR/ssh_remote_module.sh"
    HAS_REMOTE=1
fi

need_value() { [[ $# -ge 2 && "$2" != --* ]] || { echo "$1 needs a value. See --help." >&2; exit 2; }; }

ACTION=""; ACTION_KEYS=(); READ_SUDO=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --help|-h)    usage; exit 0 ;;
        --version|-V) echo "$VERSION"; exit 0 ;;
        --list)       ACTION=list; shift ;;
        --scan-json)  ACTION=scan; shift ;;
        --install|--install-one|--uninstall|--uninstall-one|--profile)
            case "$1" in --uninstall*) ACTION=uninstall ;; --profile) ACTION=profile ;; *) ACTION=install ;; esac
            need_value "$@"; shift
            while [[ $# -gt 0 && "$1" != -* ]]; do ACTION_KEYS+=("$1"); shift; done ;;
        --dry-run)    DRY_RUN=1; shift ;;
        --yes|-y)     ASSUME_YES=1; shift ;;
        --stream)     STREAM=1; INTERACTIVE=0; shift ;;
        --sudo-stdin) READ_SUDO=1; shift ;;
        --remote|--remote-user|--remote-port|--remote-key|--remote-jump)
            [[ $HAS_REMOTE -eq 1 ]] || { echo "ssh_remote_module.sh is missing next to codeready.sh." >&2; exit 2; }
            need_value "$@"; remote_option "$1" "$2"; shift 2 ;;
        --remote-ask-pass|--remote-strict|--remote-scan|--remote-run)
            [[ $HAS_REMOTE -eq 1 ]] || { echo "ssh_remote_module.sh is missing next to codeready.sh." >&2; exit 2; }
            remote_option "$1"; shift ;;
        *) echo "Unknown option: $1. See --help." >&2; exit 2 ;;
    esac
done

if [[ "$REMOTE_MODE" == true ]]; then
    remote_cli "$ACTION" "${ACTION_KEYS[@]}"
    exit $?
fi

[[ $READ_SUDO -eq 1 ]] && use_sudo_password
case "$ACTION" in
    list) detect_os; list_keys ;;
    scan) export_scan_json ;;
    install|uninstall|profile)
        detect_os
        [[ $STREAM -eq 1 || $DRY_RUN -eq 1 ]] || printf 'CodeReady %s log, %s\n' "$VERSION" "$(date)" > "$LOG_FILE"
        if [[ "$ACTION" == profile ]]; then
            _keys=()
            for _p in "${ACTION_KEYS[@]}"; do
                # shellcheck disable=SC2046
                profile_keys "$_p" >/dev/null && add_unique _keys $(profile_keys "$_p") || { echo "There is no profile $_p. See --list." >&2; exit 2; }
            done
            ACTION_KEYS=()
            for _p in "${_keys[@]}"; do load_item "$_p" && item_supported && ACTION_KEYS+=("$_p"); done
            ACTION=install
        fi
        run_keys "$ACTION" "${ACTION_KEYS[@]}" ;;
    "") if [[ $INTERACTIVE -eq 1 ]]; then main; else usage; exit 2; fi ;;
esac
