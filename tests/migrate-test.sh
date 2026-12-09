#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
CC_LIBEXEC="$H/root/usr/local/mavergreen/claude-code/libexec/claude-code"
. "$CC_LIBEXEC/lib.sh"
. "$CC_LIBEXEC/prune.sh"
. "$CC_LIBEXEC/migrate.sh"
mkdir -p "$H/root/usr/local/mavergreen/claude-code/bin"
cc_init "$H/root/usr/local/mavergreen/claude-code/bin/claude"

# platform: policy fixtures need no open files; a shim reports a path holding "held" as open, the way lsof does
printf '#!/bin/sh\ncase "$*" in *held*) echo 4242; exit 0 ;; esac\nexit 1\n' > "$H/lsof-shim"
chmod +x "$H/lsof-shim"
CC_LSOF="$H/lsof-shim"; export CC_LSOF
OLDS="$HOME/Library/Application Support/dev.mavergreen.claude-code"
OLDC="$HOME/Library/Caches/dev.mavergreen.claude-code"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- nothing old: silent, and it creates nothing
out="$(cc_migrate 2>&1)"
h_assert_eq "" "$out" "nothing to move: silent"
h_assert_fails test -e "$CC_STATE"
h_assert_fails test -e "$HOME/Library"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- old state and cache, no new state
mkdir -p "$OLDS/verified" "$OLDS/rendered" "$OLDC/2.1.300-abc"
printf 'old-current\n' > "$OLDS/current"
printf 'sum\n' > "$OLDS/verified/2.1.300"
printf 'r\n' > "$OLDS/rendered/recipe"
printf 'hidden\n' > "$OLDS/.hidden"
printf 'x\n' > "$OLDS/with space"
: > "$OLDC/2.1.300-abc/claude"
out="$(cc_migrate 2>&1)"
h_assert_contains "$out" "$HOME/.local/share/claude-code" "it says where the files went"
h_assert_eq "old-current" "$(cat "$CC_STATE/current")" "old state moved"
h_assert_eq "sum" "$(cat "$CC_STATE/verified/2.1.300")" "a directory moved whole"
h_assert_eq "r" "$(cat "$CC_STATE/rendered/recipe")" "rendered moved"
h_assert_eq "hidden" "$(cat "$CC_STATE/.hidden")" "a dotfile moved"
h_assert_eq "x" "$(cat "$CC_STATE/with space")" "a name with a space moved"
h_assert_fails test -e "$OLDS"
h_assert_fails test -e "$OLDC"
h_assert_eq "" "$(cc_migrate 2>&1)" "second run: silent"
h_assert_eq "old-current" "$(cat "$CC_STATE/current")" "second run changes nothing"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- state/ already exists: newer files win, the rest move, the old cache still goes
mkdir -p "$OLDS/verified" "$OLDC/2.1.301-abc" "$CC_STATE/verified"
printf 'older\n' > "$OLDS/current"
printf 'only-old\n' > "$OLDS/intent"
printf 'olddir\n' > "$OLDS/verified/2.1.301"
printf 'newer\n' > "$CC_STATE/current"
printf 'newer-sum\n' > "$CC_STATE/verified/2.1.301"
cc_migrate >/dev/null 2>&1
h_assert_eq "newer" "$(cat "$CC_STATE/current")" "an existing newer file is not overwritten"
h_assert_eq "only-old" "$(cat "$CC_STATE/intent")" "a name not yet there moves in"
h_assert_eq "newer-sum" "$(cat "$CC_STATE/verified/2.1.301")" "an existing directory is kept as it is"
h_assert_fails test -e "$OLDS"
h_assert_fails test -e "$OLDC"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- only an old cache
mkdir -p "$OLDC/x"
out="$(cc_migrate 2>&1)"
h_assert_fails test -e "$OLDC"
h_assert_eq "newer" "$(cat "$CC_STATE/current")" "an old cache alone leaves state alone"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- a symlink with the old name is removed, not followed
mkdir -p "$H/target" "$HOME/Library/Caches"
: > "$H/target/keep"
ln -s "$H/target" "$OLDC"
cc_migrate >/dev/null 2>&1
h_assert_fails test -L "$OLDC"
h_assert_ok test -f "$H/target/keep"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- an entry whose move fails is never deleted from the old dir
mkdir -p "$OLDS/keepdir" "$OLDC"
printf 'precious\n' > "$OLDS/keepdir/data"
printf 'precious2\n' > "$OLDS/fresh"
mkdir "$H/shim"
printf '#!/bin/sh\ncase "$*" in *fresh*) mkdir -p "$2"; echo partial > "$2/partial"; exit 1 ;; esac\nexec /bin/mv "$@"\n' > "$H/shim/mv"
printf '#!/bin/sh\nfor d; do :; done\ncase "$*" in *fresh*) mkdir -p "$d"; echo partial > "$d/partial"; exit 1 ;; esac\nexec /bin/cp "$@"\n' > "$H/shim/cp"
chmod +x "$H/shim/mv" "$H/shim/cp"
_path="$PATH"; PATH="$H/shim:$PATH"
cc_migrate >/dev/null 2>&1
PATH="$_path"
h_assert_eq "precious2" "$(cat "$OLDS/fresh")" "a failed move leaves the original in the old dir"
h_assert_eq "precious" "$(cat "$CC_STATE/keepdir/data")" "while the others still move"
h_assert_fails test -e "$CC_STATE/fresh"
h_assert_fails test -e "$CC_STATE/.migrating.fresh"
h_assert_ok test -d "$OLDS"
cc_migrate >/dev/null 2>&1
h_assert_eq "precious2" "$(cat "$CC_STATE/fresh")" "the next launch moves it"
h_assert_fails test -e "$OLDS"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- an old cache entry a running session holds open waits for a later launch
mkdir -p "$OLDC/2.1.1-held" "$OLDC/2.1.2-free"
: > "$OLDC/2.1.1-held/claude"; : > "$OLDC/2.1.2-free/claude"
cc_migrate >/dev/null 2>&1
h_assert_ok test -d "$OLDC/2.1.1-held"
h_assert_fails test -e "$OLDC/2.1.2-free"
CC_LSOF="$H/none"
cc_migrate >/dev/null 2>&1
h_assert_ok test -d "$OLDC/2.1.1-held"
CC_LSOF="$H/lsof-shim"
printf '#!/bin/sh\nexit 1\n' > "$H/lsof-free"; chmod +x "$H/lsof-free"
CC_LSOF="$H/lsof-free"
cc_migrate >/dev/null 2>&1
h_assert_fails test -e "$OLDC"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- a leftover temporary from an interrupted run is partial or redundant, never the only copy
mkdir -p "$CC_STATE"
mkdir "$CC_STATE/.migrating.x"; printf 'whole\n' > "$CC_STATE/.migrating.x/data"
mkdir -p "$OLDS"
cc_migrate >/dev/null 2>&1
h_assert_fails test -e "$CC_STATE/x"
h_assert_eq "whole" "$(cat "$CC_STATE/.migrating.x/data")" "with the source missing a leftover temporary is left alone, and nothing in state is lost"
mkdir -p "$OLDS/x"; printf 'full\n' > "$OLDS/x/data"; printf 'more\n' > "$OLDS/x/more"
rm -rf "$CC_STATE/.migrating.x"; mkdir "$CC_STATE/.migrating.x"; printf 'par' > "$CC_STATE/.migrating.x/data"
cc_migrate >/dev/null 2>&1
h_assert_eq "full" "$(cat "$CC_STATE/x/data")" "a partial temporary does not stop the full source from landing"
h_assert_eq "more" "$(cat "$CC_STATE/x/more")" "all of it"
h_assert_fails test -e "$CC_STATE/.migrating.x"
h_assert_fails test -e "$OLDS"

# platform: state/current may be a symlink, and cp -pPR (BSD and GNU) keeps it one
mkdir -p "$OLDS"
ln -s claude-code-9.9 "$OLDS/sl"
cc_migrate >/dev/null 2>&1
h_assert_eq "claude-code-9.9" "$(readlink "$CC_STATE/sl")" "a symlink moves as a symlink"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- XDG_DATA_HOME is honoured
XDG_DATA_HOME="$H/xdg"; export XDG_DATA_HOME
cc_init "$H/root/usr/local/mavergreen/claude-code/bin/claude"
mkdir -p "$OLDS"; printf 'z\n' > "$OLDS/current"
cc_migrate >/dev/null 2>&1
h_assert_eq "z" "$(cat "$H/xdg/claude-code/state/current")" "state goes under XDG_DATA_HOME"
unset XDG_DATA_HOME

h_done
