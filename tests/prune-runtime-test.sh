#!/bin/sh
# platform: macOS-only -- validates the real Mavericks lsof process-name and open-file behavior
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
CC_LIBEXEC="$H/root/usr/local/mavergreen/claude-code/libexec/claude-code"
. "$CC_LIBEXEC/lib.sh"
. "$CC_LIBEXEC/select.sh"
. "$CC_LIBEXEC/patch.sh"
. "$CC_LIBEXEC/prune.sh"
mkdir -p "$H/root/usr/local/mavergreen/claude-code/bin"
cc_init "$H/root/usr/local/mavergreen/claude-code/bin/claude"

h_fake_drydock
ID="pkg-$(cc_recipe_key)"
OLD="pkg-0123456789abcdef"

reset() {
  rm -rf "$CC_VERSIONS" "$CC_CACHE" "$CC_STATE/verified"
  mkdir -p "$CC_VERSIONS" "$CC_CACHE" "$CC_STATE/verified"
  for v in "$@"; do
    printf '%064d\n' 0 > "$CC_STATE/verified/$v"
    printf '#!/bin/sh\n' > "$CC_VERSIONS/$v"
    chmod +x "$CC_VERSIONS/$v"
    mkdir -p "$CC_CACHE/$v-$ID"
    : > "$CC_CACHE/$v-$ID/claude"
  done
}
vlist() { ls "$CC_VERSIONS" | tr '\n' ' '; }
clist() { ls "$CC_CACHE" | tr '\n' ' '; }

reset 2.1.284 2.1.286 2.1.288 2.1.289
mkdir "$H/hold"
cp /bin/sleep "$H/hold/claude"
( exec 3<"$CC_CACHE/2.1.286-$ID/claude"; exec "$H/hold/claude" 30 ) &
hp=$!
trap '_p_rc=$?; kill "$hp" 2>/dev/null; h_teardown "$_p_rc"' EXIT
n=0
until case "$(ps -p "$hp" -o comm= 2>/dev/null)" in claude|*/claude) true ;; *) false ;; esac || [ "$n" -ge 30 ]; do sleep 1; n=$((n+1)); done
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.286-$ID 2.1.288-$ID 2.1.289-$ID " "$(clist)" "an entry a process holds open survives; an unheld one goes"
kill "$hp"
{ wait "$hp"; } 2>/dev/null || :
trap h_teardown EXIT
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.288-$ID 2.1.289-$ID " "$(clist)" "released, it is pruned"

h_done
