#!/usr/bin/env bash
# Checks the Linux/macOS script without installing anything.
# Runs in the release workflow. By hand: bash tests/run.sh
cd "$(dirname "$0")/.." || exit 1
fails=0
check() { if [[ "$2" == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1"; echo "        expected: $3"; echo "        got:      $2"; fails=$((fails + 1)); fi; }
TMP=$(mktemp -d); trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"

for f in codeready.sh definitions.sh ssh_remote_module.sh; do
    bash -n "$f"; check "$f parses" $? 0
    check "$f has Unix line endings" "$(grep -c $'\r' "$f")" 0
done

# --- One version everywhere ---
v=$(./codeready.sh --version)
check "codeready.ps1 version"   "$(sed -n 's/^\$script:Version = "\(.*\)".*/\1/p' codeready.ps1)" "$v"
check "package.json version"    "$(sed -n 's/.*"version": "\(.*\)".*/\1/p' gui/package.json | head -1)" "$v"
check "tauri.conf.json version" "$(sed -n 's/.*"version": "\(.*\)".*/\1/p' gui/src-tauri/tauri.conf.json | head -1)" "$v"
check "Cargo.toml version"      "$(sed -n 's/^version = "\(.*\)"/\1/p' gui/src-tauri/Cargo.toml | head -1)" "$v"

# --- The catalog ---
source definitions.sh
keys=(); for row in "${CATALOG[@]}"; do check_fields="${row//[^|]/}"; [[ ${#check_fields} -eq 6 ]] || check "seven fields: $row" bad ok; IFS='|' read -r _ k _ <<< "$row"; keys+=("$k"); done
check "no key appears twice" "$(printf '%s\n' "${keys[@]}" | sort | uniq -d)" ""
unknown=""
for row in "${PROFILES[@]}"; do IFS='|' read -r _ _ _ ks <<< "$row"; for k in $ks; do [[ " ${keys[*]} " == *" $k "* ]] || unknown+="$k "; done; done
for m in PKG_MAP BREW_MAP AUR_MAP FLATPAK_MAP SNAP_MAP INSTALL_DIRS RC_LINES CONFIG_MAP; do
    declare -n map=$m; for k in "${!map[@]}"; do [[ " ${keys[*]} " == *" ${k%%:*} "* ]] || unknown+="$m:$k "; done
done
check "profiles and package tables only use catalog keys" "$unknown" ""

# --- Every program can be planned on every system ---
# These have no automatic installer there; anything else is a mistake.
declare -A NONE=([arch:pacman]="" [debian:apt]="" [fedora:dnf]="antigravity" [suse:zypper]="antigravity cursor windsurf" [macos:brew]="ada objc swift npm")
all=(); for row in "${CATALOG[@]}"; do IFS='|' read -r _ k _ c _ <<< "$row"; [[ "$c" == *:windows || "$c" == *:linux ]] || all+=("$k"); done
for os in "${!NONE[@]}"; do
    out=$(CODEREADY_TEST_OS=$os CODEREADY_PLAN_ALL=1 LC_ALL=C ./codeready.sh --dry-run --install "${all[@]}" 2>&1)
    check "$os: no script errors" "$(grep -E 'unbound|syntax error|command not found|line [0-9]+:' <<< "$out")" ""
    got=$(grep -E '^  x ' <<< "$out" | sed 's/^  x \([^:]*\): .*/\1/' | while read -r n; do for row in "${CATALOG[@]}"; do IFS='|' read -r _ k name _ <<< "$row"; [[ "$name" == "$n" ]] && echo "$k"; done; done | sort | tr '\n' ' ')
    check "$os: what cannot be installed" "${got% }" "$(tr ' ' '\n' <<< "${NONE[$os]}" | sort | tr '\n' ' ' | sed 's/ *$//;s/^ *//')"
done

# --- Command line ---
./codeready.sh --install nonsense >/dev/null 2>&1; check "unknown key fails" $? 1
./codeready.sh --nonsense >/dev/null 2>&1;         check "unknown option is refused" $? 2
./codeready.sh --install >/dev/null 2>&1;          check "--install without a key is refused" $? 2
out=$(./codeready.sh --dry-run --install 'python@3;id' 2>&1); check "a version cannot carry a command" "$([[ $out == *"is not a version"* ]] && echo ok)" ok
out=$(./codeready.sh --remote=-x 2>&1; ./codeready.sh --remote -oProxyCommand=id --remote-scan 2>&1); check "a host cannot be an ssh option" "$([[ $out == *"is not a host name"* || $out == *"needs a value"* ]] && echo ok)" ok

# --- Cleaning shell start-up files must never break them ---
cat > "$HOME/.bashrc" <<'RC'
if ! shopt -oq posix; then
  if [ -f /usr/share/bash-completion/bash_completion ]; then
    . /usr/share/bash-completion/bash_completion
  fi
fi
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
RC
mkdir -p "$HOME/.nvm/versions/node/v1.0.0/bin"; printf '#!/bin/sh\necho v1.0.0\n' > "$HOME/.nvm/versions/node/v1.0.0/bin/node"; chmod +x "$HOME/.nvm/versions/node/v1.0.0/bin/node"
CODEREADY_TEST_OS=linux:unknown PATH=/usr/bin:/bin ./codeready.sh --uninstall nodejs >/dev/null 2>&1
bash -n "$HOME/.bashrc"; check ".bashrc still parses after removing Node.js" $? 0
check "nvm lines are gone" "$(grep -c NVM_DIR "$HOME/.bashrc")" 0
check "bash completion is still there" "$(grep -c bash_completion "$HOME/.bashrc")" 2
check "a backup was kept" "$([[ -f $HOME/.bashrc.codeready-backup ]] && echo yes)" yes
check "the nvm folder is gone" "$([[ -d $HOME/.nvm ]] || echo yes)" yes

# --- JSON for the GUI ---
./codeready.sh --scan-json > "$TMP/scan.json"
check "the scan is valid JSON" "$(python3 - "$TMP/scan.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
keys = [i["key"] for i in d["items"]]
assert len(keys) == len(set(keys)) == d["total"] and d["installed_count"] + d["missing_count"] == d["total"]
assert all(set(i) == {"key", "name", "category", "version", "installed", "via", "desc"} for i in d["items"])
print("ok")
PY
)" ok

echo; if [[ $fails -eq 0 ]]; then echo "All good."; else echo "$fails failed."; exit 1; fi
