#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
PK="$H_REPO/packaging"
UN="$H_REPO/tree/libexec/mavergreen/pre-uninstall"
MFRG=7f7640eedc1dd6dcc04d6ebb34733622cf982e8121c3e0cc68f86b49606fdb07
V="$H/vol"
LOG="$V/usr/local/mavergreen/var/claude-code/removed-mavericks-forever"
unset MF_RG_SHA256 || true

fresh() {
  rm -rf "$V"
  mkdir -p "$V/usr/local/bin"
}
post() {
  _rc=0
  ROOT="$V" sh "$PK/postinstall-hook.sh" || _rc=$?
  return "$_rc"
}
listed() { sed '/^#/d' "$LOG"; }

fresh
printf '#!/bin/sh\nMF_GEN=3\nexec true\n' > "$V/usr/local/bin/claude"
printf 'rg bytes\n' > "$V/usr/local/bin/rg"
h_assert_ok post
h_assert_fails test -e "$V/usr/local/bin/claude"
h_assert_ok test -f "$V/usr/local/bin/rg"
h_assert_eq "/usr/local/bin/claude" "$(listed)" "only the removed wrapper is recorded"
h_assert_eq "1" "$(grep -c '^# ' "$LOG")" "under one stamp line"

fresh
printf 'MF_GEN=3\n' > "$V/usr/local/bin/claude"
printf 'keep rg\n' > "$V/usr/local/bin/rg"
mkdir -p "$(dirname "$LOG")"
ln "$V/usr/local/bin/rg" "$LOG"
h_assert_ok post
h_assert_eq "keep rg" "$(cat "$V/usr/local/bin/rg")" "replacing a hard-linked log leaves rg intact"
h_assert_eq "/usr/local/bin/claude" "$(listed)" "records only the wrapper removal"

fresh
printf 'MF_GEN=3\n' > "$V/usr/local/bin/claude"
mkdir -p "$LOG"
out="$(post 2>&1)"
h_assert_contains "$out" "cannot prepare" "the hook explains why the wrapper stays"
h_assert_ok test -f "$V/usr/local/bin/claude"
h_assert_eq "" "$(ls -A "$LOG")" "a directory in place of the log stays empty"

fresh
printf 'MF_GEN=3\n' > "$V/usr/local/bin/claude"
mkdir -p "$(dirname "$LOG")"
mkfifo "$LOG"
out="$(post 2>&1)"
h_assert_ok test -p "$LOG"
h_assert_ok test -f "$V/usr/local/bin/claude"

fresh
printf '#!/bin/sh\nexec true\n' > "$V/usr/local/bin/claude"
h_assert_ok post
h_assert_ok test -f "$V/usr/local/bin/claude"
h_assert_fails test -s "$LOG"
h_assert_ok test -d "$V/usr/local/mavergreen/var/claude-code"

fresh
printf '#!/bin/sh\n# MF_GEN=3 in a comment\nexec true\n' > "$V/usr/local/bin/claude"
h_assert_ok post
h_assert_ok test -f "$V/usr/local/bin/claude"

fresh
printf 'x\nMF_GEN=3\n' > "$H/elsewhere"
ln -s "$H/elsewhere" "$V/usr/local/bin/claude"
h_assert_ok post
h_assert_ok test -L "$V/usr/local/bin/claude"
h_assert_ok test -f "$H/elsewhere"

fresh
mkdir "$V/usr/local/bin/claude"
printf 'MF_GEN=3\n' > "$V/usr/local/bin/claude/inner"
h_assert_ok post
h_assert_ok test -f "$V/usr/local/bin/claude/inner"

fresh
printf 'ripgrep fixture\n' > "$H/rgreal"
ln -s "$H/rgreal" "$V/usr/local/bin/rg"
h_assert_ok post
h_assert_ok test -L "$V/usr/local/bin/rg"
h_assert_fails test -s "$LOG"

fresh
printf 'stand-in for ripgrep 13.0.0\n' > "$V/usr/local/bin/rg"
cat > "$H/bin/shasum" <<SHA
#!/bin/sh
for f in "\$@"; do :; done
if grep -q 'stand-in for ripgrep 13.0.0' "\$f"; then echo "$MFRG  \$f"; else exec /usr/bin/shasum "\$@"; fi
SHA
chmod +x "$H/bin/shasum"
h_assert_ok post
rm -f "$H/bin/shasum"
h_assert_eq "stand-in for ripgrep 13.0.0" "$(cat "$V/usr/local/bin/rg")" "keep rg even when it matches the old installer hash"
h_assert_fails test -s "$LOG"

fresh
printf '#!/bin/sh\nMF_GEN=3\n' > "$V/usr/local/bin/claude"
printf 'ripgrep fixture\n' > "$V/usr/local/bin/rg"
MF_RG_SHA256="$(shasum -a 256 "$V/usr/local/bin/rg" | cut -d' ' -f1)"
export MF_RG_SHA256
h_assert_ok post
h_assert_eq "ripgrep fixture" "$(cat "$V/usr/local/bin/rg")" "preserve matching rg when removing the old launcher"
h_assert_eq "/usr/local/bin/claude" "$(listed)" "only the old launcher is recorded"
cp "$LOG" "$H/log1"
h_assert_ok post
h_assert_ok cmp -s "$LOG" "$H/log1"
printf '#!/bin/sh\nMF_GEN=4\n' > "$V/usr/local/bin/claude"
h_assert_ok post
h_assert_eq "/usr/local/bin/claude" "$(listed)" "a run that removes something rewrites the list with just its own removals"
h_assert_fails cmp -s "$LOG" "$H/log1"
h_assert_fails test -e "$V/usr/local/bin/claude"
cp "$LOG" "$H/log2"
printf '#!/bin/sh\nMF_GEN=4\n' > "$V/usr/local/bin/claude"
h_assert_ok post
h_assert_eq "/usr/local/bin/claude" "$(listed)" "the same removal again"
h_assert_fails cmp -s "$LOG" "$H/log2"
unset MF_RG_SHA256

fresh
mkdir -p "$V/usr/local/mavergreen/var"
: > "$V/usr/local/mavergreen/var/claude-code"
printf '#!/bin/sh\nMF_GEN=3\n' > "$V/usr/local/bin/claude"
_rc=0; out="$(ROOT="$V" sh "$PK/postinstall-hook.sh" 2>&1)" || _rc=$?
h_assert_eq "0" "$_rc" "an uncreatable var dir is not fatal"
h_assert_contains "$out" "could not create" "and it says so"
h_assert_ok test -f "$V/usr/local/bin/claude"

fresh
mkdir -p "$H/outside"
printf '#!/bin/sh\nMF_GEN=3\n' > "$H/outside/claude"
printf 'ripgrep fixture\n' > "$H/outside/rg"
rm -rf "$V/usr/local/bin"
ln -s "$H/outside" "$V/usr/local/bin"
_rc=0; out="$(ROOT="$V" sh "$PK/postinstall-hook.sh" 2>&1)" || _rc=$?
h_assert_eq "0" "$_rc" "a bin dir that leaves the volume is not fatal"
h_assert_contains "$out" "does not resolve inside" "and it says so"
h_assert_ok test -f "$H/outside/claude"
h_assert_ok test -f "$H/outside/rg"
h_assert_fails test -s "$LOG"

fresh
mkdir -p "$H/outvar" "$V/usr/local/mavergreen"
ln -s "$H/outvar" "$V/usr/local/mavergreen/var"
printf '#!/bin/sh\nMF_GEN=3\n' > "$V/usr/local/bin/claude"
out="$(ROOT="$V" sh "$PK/postinstall-hook.sh" 2>&1)"
h_assert_contains "$out" "symbolic link" "a symlinked var dir is refused with a note"
h_assert_ok test -f "$V/usr/local/bin/claude"
h_assert_eq "0" "$(ls "$H/outvar" | wc -l | tr -d ' ')" "nothing is written through a symlinked var dir"

fresh
mkdir -p "$H/outmg"
ln -s "$H/outmg" "$V/usr/local/mavergreen"
printf '#!/bin/sh\nMF_GEN=3\n' > "$V/usr/local/bin/claude"
_rc=0; out="$(ROOT="$V" sh "$PK/postinstall-hook.sh" 2>&1)" || _rc=$?
h_assert_eq "0" "$_rc" "a mavergreen dir that leaves the volume is not fatal"
h_assert_contains "$out" "does not resolve inside" "and it says so"
h_assert_eq "0" "$(ls -A "$H/outmg" | wc -l | tr -d ' ')" "nothing is created through a symlinked mavergreen dir, not even the var dir"
h_assert_ok test -f "$V/usr/local/bin/claude"
rm -rf "$H/outmg"

fresh
rm -rf "$H/vol2"
mkdir -p "$H/vol2/usr/local/bin"
printf '#!/bin/sh\nMF_GEN=3\n' > "$H/vol2/usr/local/bin/claude"
rm -rf "$V/usr/local/bin"
ln -s "$H/vol2/usr/local/bin" "$V/usr/local/bin"
_rc=0; out="$(ROOT="$V" sh "$PK/postinstall-hook.sh" 2>&1)" || _rc=$?
h_assert_eq "0" "$_rc" "a bin dir on a sibling path that shares the volume's prefix is not fatal"
h_assert_contains "$out" "does not resolve inside" "it is outside the volume, though its path starts with the volume's"
h_assert_ok test -f "$H/vol2/usr/local/bin/claude"

fresh
printf '#!/bin/sh\nMF_GEN=3\n' > "$V/usr/local/bin/claude"
chmod 555 "$V/usr/local/bin"
_rc=0; ROOT="$V" sh "$PK/postinstall-hook.sh" 2>/dev/null || _rc=$?
chmod 755 "$V/usr/local/bin"
h_assert_eq "0" "$_rc" "a failed rm is not fatal"
h_assert_ok test -f "$V/usr/local/bin/claude"
h_assert_fails test -s "$LOG"

pre() {
  _rc=0
  ROOT="$1" sh "$PK/preinstall-hook.sh" || _rc=$?
  return "$_rc"
}
h_assert_ok pre ""
H_CPU_FEATURES=" FPU VME SSE4.2 "
export H_CPU_FEATURES
_rc=0; out="$(ROOT="" sh "$PK/preinstall-hook.sh" 2>&1)" || _rc=$?
h_assert_eq "1" "$_rc" "no AVX fails"
h_assert_contains "$out" "AVX" "the message names AVX"
h_assert_ok pre "$V"
H_CPU_FEATURES=" FPU XAVX1.0 "
_rc=0; ROOT="" sh "$PK/preinstall-hook.sh" 2>/dev/null || _rc=$?
h_assert_eq "1" "$_rc" "AVX1.0 must be a whole word"
unset H_CPU_FEATURES

if grep -n -E '(^|[;&| 	])exit( |$)|set -e' "$PK/preinstall-hook.sh" "$PK/postinstall-hook.sh"; then
  echo "FAIL: a hook uses exit or set -e" >&2; H_FAILS=$((H_FAILS+1))
fi

h_assert_ok test -f "$UN"
h_assert_fails test -L "$UN"
h_assert_ok test -x "$UN"
h_assert_eq "#!/bin/sh" "$(sed -n 1p "$UN")" "pre-uninstall is a sh script"
_rc=0; out="$("$UN")" || _rc=$?
h_assert_eq "0" "$_rc" "pre-uninstall exits 0"
h_assert_eq "To go back to Mavericks Forever, after this uninstall finishes, rerun https://mavericksforever.com/claude/install.sh" "$(printf '%s\n' "$out" | sed -n 1p)" "pre-uninstall, which runs during the uninstall, says to rerun Mavericks Forever's installer after it, not to uninstall first"
h_assert_contains "$out" "claude-code/cache/*-pkg-*" "it names the pkg's own cache entries"
h_assert_contains "$out" "claude-code/state/rendered/pkg-*" "and its rendered dir"
h_assert_contains "$out" "~/Library/Caches/dev.mavergreen.claude-code" "it still names the old per-user cache"
h_assert_contains "$out" "~/Library/Application Support/dev.mavergreen.claude-code" "and the old per-user state"
h_assert_contains "$out" "~/.local/bin/claude" "and the per-user link"
h_assert_contains "$out" "  rm -rf ~/.local/share/claude-code/cache/*-pkg-* ~/.local/share/claude-code/state/rendered/pkg-*
" "it says how to remove the pkg's own copies and rendered dirs"
h_assert_contains "$out" "  rm -rf ~/Library/Caches/dev.mavergreen.claude-code ~/Library/Application\\ Support/dev.mavergreen.claude-code
" "and, on its own line, the old locations"
case "$out" in
  *"rm -rf ~/.local/share/claude-code "*|*"rm -rf ~/.local/share/claude-code
"*|*"rm -rf ~/.local/share/claude-code/state "*|*"rm -rf ~/.local/share/claude-code/cache "*|*"rm -rf ~/.local/share/claude-code/ "*) h_assert_eq "" "$out" "it must not remove the standalone archive, all of state or all of the cache" ;;
esac
h_assert_contains "$out" '[ "$(readlink ~/.local/bin/claude)" = /usr/local/mavergreen/bin/claude ] && rm -f ~/.local/bin/claude' "including the link, only when it is the launcher's"
h_done
