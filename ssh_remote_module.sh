#!/usr/bin/env bash
# ================================================================
# CodeReady - running on another machine over SSH
# ================================================================
# Sourced by codeready.sh, not standalone. Uses the system's own ssh, so
# ~/.ssh/config, known_hosts, the agent and hardware keys all work.
# The scripts travel with each connection, run on the other machine, and are
# deleted there when it ends. Nothing has to be installed on it beforehand
# except bash 4 and sudo.
# ================================================================

REMOTE_MODE=false
REMOTE_HOST=""; REMOTE_USER=""; REMOTE_PORT=""; REMOTE_KEY=""
REMOTE_JUMP=""; REMOTE_STRICT=0
REMOTE_AUTH="key"           # key | agent | password
REMOTE_TODO=""              # scan | menu, from the command line
SSH_OPTS=()

CR_CONFIG_DIR="$HOME/.codeready"
CR_HOSTS_FILE="$CR_CONFIG_DIR/remote-hosts.json"   # shared with the GUI

remote_option() {
    case "$1" in
        --remote)          REMOTE_MODE=true; REMOTE_HOST="$2"
                           [[ "$2" == *@* ]] && { REMOTE_USER="${2%@*}"; REMOTE_HOST="${2##*@}"; } ;;
        --remote-user)     REMOTE_USER="$2" ;;
        --remote-port)     REMOTE_PORT="$2" ;;
        --remote-key)      REMOTE_KEY="$2"; REMOTE_AUTH="key" ;;
        --remote-jump)     REMOTE_JUMP="$2" ;;
        --remote-strict)   REMOTE_STRICT=1 ;;
        --remote-ask-pass) REMOTE_AUTH="password" ;;
        --remote-scan)     REMOTE_TODO="scan" ;;
        --remote-run)      REMOTE_TODO="menu" ;;
    esac
}

# A host called "-oProxyCommand=..." would be read by ssh as an option.
valid_name() { [[ "$1" =~ ^[A-Za-z0-9_.:%-]+$ && "$1" != -* ]]; }
remote_check() {
    valid_name "$REMOTE_HOST" || { bad "\"$REMOTE_HOST\" is not a host name."; return 1; }
    [[ -z "$REMOTE_USER" ]] || valid_name "$REMOTE_USER" || { bad "\"$REMOTE_USER\" is not a user name."; return 1; }
    [[ -z "$REMOTE_PORT" ]] || { [[ "$REMOTE_PORT" =~ ^[0-9]{1,5}$ ]] && ((10#$REMOTE_PORT >= 1 && 10#$REMOTE_PORT <= 65535)); } || { bad "\"$REMOTE_PORT\" is not a port."; return 1; }
    [[ -z "$REMOTE_JUMP" ]] || [[ "$REMOTE_JUMP" =~ ^[A-Za-z0-9_.@:,%-]+$ && "$REMOTE_JUMP" != -* ]] || { bad "\"$REMOTE_JUMP\" is not a jump host."; return 1; }
    is_cmd ssh || { bad "The ssh program is missing. Install the OpenSSH client."; return 1; }
}

remote_target() { echo "${REMOTE_USER:+$REMOTE_USER@}$REMOTE_HOST"; }

build_ssh_opts() {
    work_dir
    SSH_OPTS=(-o ConnectTimeout=12 -o ServerAliveInterval=30 -o ServerAliveCountMax=3
              -o "StrictHostKeyChecking=$([[ "$REMOTE_STRICT" == 1 ]] && echo yes || echo accept-new)"
              # one connection for everything, so you sign in once
              -o ControlMaster=auto -o "ControlPath=$WORK_DIR/cm-%C" -o ControlPersist=120)
    [[ -n "$REMOTE_PORT" ]] && SSH_OPTS+=(-p "$REMOTE_PORT")
    [[ -n "$REMOTE_JUMP" ]] && SSH_OPTS+=(-J "$REMOTE_JUMP")
    [[ "$REMOTE_AUTH" == key && -n "$REMOTE_KEY" ]] && SSH_OPTS+=(-i "${REMOTE_KEY/#\~/$HOME}" -o IdentitiesOnly=yes)
    [[ "$REMOTE_AUTH" == password ]] && SSH_OPTS+=(-o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive)
    return 0
}

explain_ssh_error() {
    case "$1" in
        *"REMOTE HOST IDENTIFICATION HAS CHANGED"*) echo "The machine's identity changed since last time. If you reinstalled it, run: ssh-keygen -R $REMOTE_HOST" ;;
        *"ost key verification failed"*) echo "This machine is not in known_hosts yet. Connect once with ssh, or leave out --remote-strict." ;;
        *"ermission denied"*)       echo "Sign-in refused. Check the user name and the key or password." ;;
        *"onnection refused"*)      echo "Nothing answers on that port. Is the SSH server running?" ;;
        *"imed out"*)               echo "No answer. The machine is off, unreachable, or behind a firewall." ;;
        *"ould not resolve"*|*"not known"*) echo "That host name does not exist." ;;
        *"o route to host"*)        echo "There is no route to that machine from this network." ;;
        *)                          echo "${1:-The SSH connection failed.}" | tail -1 ;;
    esac
}

# Connects (asking for a password if needed) and checks what is at the other end.
remote_connect() {
    local out err
    remote_check || return 1
    build_ssh_opts
    step "Connecting to $(remote_target)"
    # </dev/tty is where ssh asks; stdout stays clean for the answer
    if ! out=$(ssh "${SSH_OPTS[@]}" -- "$(remote_target)" 'echo CR_OK; uname -s' 2>"$WORK_DIR/ssh.err"); then
        err=$(< "$WORK_DIR/ssh.err"); bad "$(explain_ssh_error "$err")"; return 1
    fi
    case "$out" in
        *CR_OK*Linux*|*CR_OK*Darwin*) good "Connected"; return 0 ;;
        *) bad "Only Linux and macOS can be managed over SSH."; return 1 ;;
    esac
}

# The command that runs over there. Single quotes on purpose: nothing of it is
# expanded here. Works whatever the login shell is (fish, zsh, sh).
# shellcheck disable=SC2016
REMOTE_BOOT='d=$(mktemp -d "${TMPDIR:-/tmp}/codeready.XXXXXX") || exit 70; trap "rm -rf \"$d\"" EXIT; tar -xf "$CR_TAR" -C "$d" || exit 71; rm -f "$CR_TAR"; b=bash; for x in /opt/homebrew/bin/bash /usr/local/bin/bash; do [ -x "$x" ] && b=$x && break; done; CODEREADY_LOG="$HOME/codeready_install.log" "$b" "$d/codeready.sh" "$@"'

# remote_codeready <tty 0|1> <arguments...>
remote_codeready() {
    local tty="$1" tar q="" a; shift
    tar=$(tar -C "$SCRIPT_DIR" -cf - codeready.sh definitions.sh \
        | ssh "${SSH_OPTS[@]}" -- "$(remote_target)" 'sh -c '\''f=$(mktemp) && cat > "$f" && echo "$f"'\' | tail -1)
    [[ "$tar" == /* ]] || { bad "The scripts could not be copied to the other machine."; return 1; }
    for a in "$@"; do q+=" $(printf '%q' "$a")"; done
    local flag=-T; [[ "$tty" == 1 ]] && flag=-tt
    # shellcheck disable=SC2029
    ssh $flag "${SSH_OPTS[@]}" -- "$(remote_target)" "env CR_TAR=$(printf '%q' "$tar") TERM=${TERM:-xterm} bash -c '$REMOTE_BOOT' codeready$q"
}

remote_interactive() { remote_codeready 1; }

remote_cli() {          # remote_cli <action> <key...>
    local action="$1" k; shift
    if [[ "$REMOTE_TODO" == scan || "$action" == scan ]]; then
        remote_connect >&2 || return 1
        remote_codeready 0 --scan-json; return
    fi
    remote_connect || return 1
    for k in "$@"; do [[ "$k" =~ ^[A-Za-z0-9_.@:-]+$ ]] || { bad "\"$k\" is not a key. See --list."; return 2; }; done
    case "$action" in
        install|uninstall|profile)
            local extra=(); [[ $DRY_RUN -eq 1 ]] && extra+=(--dry-run); [[ $ASSUME_YES -eq 1 ]] && extra+=(--yes)
            remote_codeready "$INTERACTIVE" "--$action" "$@" "${extra[@]}" ;;
        list) remote_codeready 0 --list ;;
        *)    remote_interactive ;;
    esac
}

# --- Saved machines. Never the password. ------------------------
hosts_py() {
    is_cmd python3 || return 1
    HF="$CR_HOSTS_FILE" R_HOST="$REMOTE_HOST" R_USER="$REMOTE_USER" R_PORT="${REMOTE_PORT:-22}" R_KEY="$REMOTE_KEY" \
    R_AUTH="$REMOTE_AUTH" R_JUMP="$REMOTE_JUMP" R_STRICT="$REMOTE_STRICT" python3 - "$@" <<'PY'
import json, os, sys
hf = os.environ["HF"]
try:
    hosts = json.load(open(hf, encoding="utf-8"))
    if isinstance(hosts, dict): hosts = [hosts]      # written by an old Windows version
except (OSError, ValueError):
    hosts = []
e = os.environ.get
def write():
    os.makedirs(os.path.dirname(hf), mode=0o700, exist_ok=True)
    with open(hf + ".new", "w", encoding="utf-8") as f: json.dump(hosts, f, indent=2, ensure_ascii=False)
    os.chmod(hf + ".new", 0o600); os.replace(hf + ".new", hf)
cmd = sys.argv[1]
if cmd == "list":
    for h in hosts: print("\t".join([h.get("label") or h["host"], (h.get("user") or "") + "@" + h["host"]]))
elif cmd == "load":
    h = hosts[int(sys.argv[2]) - 1]
    for v in (h["host"], h.get("user", ""), h.get("port", 22), h.get("key", ""), h.get("auth", "key"), h.get("jump", ""), int(bool(h.get("strict", 0)))): print(v)
elif cmd == "save":
    port = int(e("R_PORT"))
    hosts = [h for h in hosts if (h["host"], h.get("user", ""), h.get("port", 22)) != (e("R_HOST"), e("R_USER"), port)]
    hosts.append({"label": sys.argv[2], "host": e("R_HOST"), "user": e("R_USER"), "port": port, "key": e("R_KEY"),
                  "auth": e("R_AUTH"), "jump": e("R_JUMP"), "strict": e("R_STRICT") == "1"})
    write()
elif cmd == "delete":
    del hosts[int(sys.argv[2]) - 1]; write()
PY
}

ask_new_host() {
    local answer
    section "New machine"
    read -rp "  Host name or IP address: " REMOTE_HOST || return 1
    [[ -n "$REMOTE_HOST" ]] || return 1
    read -rp "  User name [$(id -un)]: " REMOTE_USER; REMOTE_USER="${REMOTE_USER:-$(id -un)}"
    read -rp "  Port [22]: " REMOTE_PORT; REMOTE_PORT="${REMOTE_PORT:-22}"
    echo -e "  ${CYAN}  1${NC} SSH key   ${CYAN}2${NC} SSH agent   ${CYAN}3${NC} Password"
    read -rp "  Sign in with [1]: " answer
    case "$answer" in
        2) REMOTE_AUTH="agent"; [[ -n "${SSH_AUTH_SOCK:-}" ]] || warn "No SSH agent is running. Start one with: eval \$(ssh-agent) && ssh-add" ;;
        3) REMOTE_AUTH="password" ;;
        *) REMOTE_AUTH="key"
           local key="$HOME/.ssh/id_ed25519"; [[ -f "$key" ]] || key="$HOME/.ssh/id_rsa"
           read -rp "  Key file [${key/#$HOME/\~}]: " REMOTE_KEY; REMOTE_KEY="${REMOTE_KEY:-$key}"
           [[ -f "${REMOTE_KEY/#\~/$HOME}" ]] || { bad "There is no key at $REMOTE_KEY"; return 1; } ;;
    esac
    read -rp "  Jump host, if you need one (user@host): " REMOTE_JUMP
    remote_connect || return 1
    if ask "Remember this machine? The password is never saved." y; then
        read -rp "  Name [$REMOTE_HOST]: " answer
        hosts_py save "${answer:-$REMOTE_HOST}" && good "Saved"
    fi
}

select_target() {
    local names=() line choice n
    while IFS= read -r line; do [[ -n "$line" ]] && names+=("$line"); done < <(hosts_py list)
    section "Which machine?"
    echo -e "  ${CYAN}  1${NC} This one"
    for n in "${!names[@]}"; do echo -e "  ${CYAN}$(printf %3d $((n + 2)))${NC} ${names[$n]%%$'\t'*} ${GRAY}${names[$n]#*$'\t'}${NC}"; done
    echo -e "  ${CYAN}  n${NC} Another one, over SSH"
    [[ ${#names[@]} -gt 0 ]] && echo -e "  ${CYAN}  d${NC} Forget a saved one"
    echo ""
    read -rp "  Choice [1]: " choice || choice=1
    REMOTE_MODE=false
    case "$choice" in
        n|N) ask_new_host && REMOTE_MODE=true ;;
        d|D) read -rp "  Which number? " n
             [[ "$n" =~ ^[0-9]+$ ]] && ((n >= 2 && n <= ${#names[@]} + 1)) && hosts_py delete $((n - 1)) && good "Forgotten"
             select_target; return ;;
        *)   if [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 2 && choice <= ${#names[@]} + 1)); then
                 { read -r REMOTE_HOST; read -r REMOTE_USER; read -r REMOTE_PORT; read -r REMOTE_KEY; read -r REMOTE_AUTH; read -r REMOTE_JUMP; read -r REMOTE_STRICT; } < <(hosts_py load $((choice - 1)))
                 remote_connect && REMOTE_MODE=true
             else return 0; fi ;;
    esac
    [[ "$REMOTE_MODE" == true ]] || { ask "Continue on this machine instead?" n || exit 1; }
}
