#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
MG="$H/root/usr/local/mavergreen"
TREE="$MG/claude-code"
mkdir -p "$MG/bin"
ln -s "$TREE/bin/claude" "$MG/bin/claude"
mkdir -p "$HOME/.local/share/claude-mavericks"
h_fake_drydock
DS="$HOME/.local/share/claude-code"
ST="$DS/state"
CA="$DS/cache"
RQ="$TREE/share/claude-code/requires"
# spec: tree/libexec/claude-code/lib.sh cc_rendered_dir -- STATE/rendered/FLAVOUR-<16 hex of sha256 of the tree's path>
rdir() { printf '%s/rendered/%s-%s\n' "$1" "$2" "$(printf '%s' "$3" | shasum -a 256 | cut -c1-16)"; }
RP="$(rdir "$ST" pkg "$TREE")"
for s in recaulk libcxx22 icu; do mkdir -p "$MG/$s"; : > "$MG/$s/mavergreen.plist"; done
for s in avxemu recaulk libcxx22 icu computer-use-macosx agent-command-shims fakert; do printf '%s https://example.invalid/%s/releases\n' "$s" "$s"; done > "$RQ"
cp "$H_REPO/packaging/recipe.in" "$TREE/share/claude-code/recipe"
# spec: the recipe drydock ran with before placeholders, with /usr/local/mavergreen as PREFIX
recipe_at() {
  printf '%s\n' \
    'fixups        set      classic' \
    'minos         at-most  10.9' \
    'load-command  delete   codesig' \
    "dylib         replace  /usr/lib/libSystem.B.dylib   $1/recaulk/lib/libRecaulkSystem.dylib" \
    "dylib         replace  /usr/lib/libicucore.A.dylib  $1/icu/lib/libicucore.dylib" \
    "dylib         replace  /usr/lib/libc++.1.dylib      $1/libcxx22/lib/libc++.1.dylib" \
    "dylib         insert   $1/avxemu/lib/libavxemu.dylib" \
    "weak-def      announce-colliding  $1/libcxx22/lib/libc++.1.dylib"
}
# spec: packaging/recipe.in as drydock reads it, one tab-separated field list per line
recipe_fields() {
  printf '%s\t%s\t%s\n' fixups set classic minos at-most 10.9 load-command delete codesig
  printf '%s\t%s\t%s\t%s\n' \
    dylib replace /usr/lib/libSystem.B.dylib "$1/recaulk/lib/libRecaulkSystem.dylib" \
    dylib replace /usr/lib/libicucore.A.dylib "$1/icu/lib/libicucore.dylib" \
    dylib replace /usr/lib/libc++.1.dylib "$1/libcxx22/lib/libc++.1.dylib"
  printf '%s\t%s\t%s\n' dylib insert "$1/avxemu/lib/libavxemu.dylib" weak-def announce-colliding "$1/libcxx22/lib/libc++.1.dylib"
}
# platform: drydock splits a recipe line into fields as a shell would: blanks separate them, quotes
#           and a backslash escape, and # starts a comment (drydock's src/script.c, ms_split)
fields() {
  perl -ne 'chomp; my @f; my $r = $_;
    while (1) {
      $r =~ s/^[ \t]+//; last if $r eq "" || $r =~ /^#/;
      my $w = "";
      while ($r ne "" && $r !~ /^[ \t]/) {
        if ($r =~ s/^\x27([^\x27]*)\x27//) { $w .= $1 }
        elsif ($r =~ s/^"((?:\\.|[^"\\])*)"//) { my $x = $1; $x =~ s/\\(["\\\$`])/$1/g; $w .= $x }
        elsif ($r =~ s/^\\(.)//) { $w .= $1 }
        else { $r =~ s/^(.)//; $w .= $1 }
      }
      push @f, $w;
    }
    print join("\t", @f), "\n" if @f;' "$@"
}
h_cdn_publish 2.1.289
h_cdn_latest 2.1.289
export DISABLE_AUTOUPDATER=1
unset USE_BUILTIN_RIPGREP CLAUDE_ENV_FILE MAVERGREEN_USER_CLAUDE_ENV_FILE DYLD_INSERT_LIBRARIES 2>/dev/null || :

run() { "$HOME/.local/bin/claude" "$@" 2>&1 || echo "exit:$?"; }

args() { printf '%s\n' "$1" | grep '^arg:' || :; }
out="$("$MG/bin/claude" mcp list 2>&1 || echo "exit:$?")"
h_assert_eq "$(readlink "$HOME/.local/bin/claude")" "$MG/bin/claude" "launch claimed the link"
h_assert_absent "$HOME/.local/share/claude-mavericks" "launch ran takeover"
want="$(printf 'arg:--allowedTools=Grep\narg:--settings=%s\narg:--mcp-config=%s\narg:mcp\narg:list' "$RP/settings.json" "$RP/mcp-config.json")"
h_assert_eq "$want" "$(args "$out")" "argv exactly, order and count"
h_assert_eq "$(recipe_fields "$MG")" "$(fields "$H/drydock-recipe")" "with no deps/, drydock gets the recipe with the pkg's paths"
h_assert_ok cmp -s "$H/drydock-recipe" "$RP/recipe"
h_assert_eq "$(recipe_at /usr/local/mavergreen)" "$(. "$TREE/libexec/claude-code/lib.sh"; CC_TREE="$TREE"; CC_MG=/usr/local/mavergreen; cc_render "$TREE/share/claude-code/recipe")" "installed at /usr/local/mavergreen, the pkg renders exactly the recipe it had before placeholders"
h_assert_contains "$(cat "$RP/mcp-config.json")" "\"command\": \"$MG/computer-use-macosx/bin/computer-use-macosx\"," "the pkg's mcp-config names the installed server"
h_assert_contains "$(cat "$RP/settings.json")" "\"command\": \"'$TREE/libexec/claude-code/prepare'\" }" "the pkg's settings run the installed prepare"
h_assert_eq "0" "$(cat "$RP/recipe" "$RP/mcp-config.json" "$RP/settings.json" | grep -c @ || :)" "no placeholder survives rendering"
h_assert_ok test -d "$CA"
h_assert_eq "2.1.289-pkg-$(cat "$RP/recipe" "$TREE/share/claude-code/recipe-id" | shasum -a 256 | cut -c1-16)" "$(ls "$CA")" "the pkg's cache entry is named for its version, its flavour and its key, over the rendered recipe and recipe-id"
out="$(run mcp list)"
h_assert_eq "$want" "$(args "$out")" "argv exactly via the link chain"
mkdir -p "$H/decoy/bin"
out="$(cd "$TREE" && CDPATH="$H/decoy" bin/claude mcp list 2>&1 || echo "exit:$?")"
h_assert_eq "$want" "$(args "$out")" "relative invocation ignores an exported CDPATH"
out="$(run "a b" "" --)"
h_assert_eq "$(printf 'arg:--allowedTools=Grep\narg:--settings=%s\narg:--mcp-config=%s\narg:a b\narg:\narg:--' "$RP/settings.json" "$RP/mcp-config.json")" "$(args "$out")" "user arguments pass verbatim"
mkv() { mkdir -p "$HOME/.local/share/claude/versions"; printf '#!/bin/sh\n' > "$HOME/.local/share/claude/versions/$1"; chmod +x "$HOME/.local/share/claude/versions/$1"; }
mkv 2.1.270
mkv 2.1.275
out="$(run x)"
h_assert_fails test -e "$HOME/.local/share/claude/versions/2.1.270"
h_assert_ok test -e "$HOME/.local/share/claude/versions/2.1.275"
h_assert_contains "$out" "env:JSC_numberOfGCMarkers=1" "JSC env"
h_assert_contains "$out" "env:DISABLE_INSTALLATION_CHECKS=1" "installation checks env"
h_assert_contains "$out" "env:USE_BUILTIN_RIPGREP=
" "ripgrep var not set"
OURS="$TREE/share/claude-code/claude-env.sh"
h_assert_contains "$out" "env:CLAUDE_ENV_FILE=$OURS
" "the env file is ours"
h_assert_contains "$out" "env:AGENT_COMMAND_SHIMS_BIN=$MG/agent-command-shims/bin
" "the launcher exports where the shims are, for the env file and nested tools"
h_assert_contains "$out" "env:MAVERGREEN_USER_CLAUDE_ENV_FILE
" "no user env file is saved when none was inherited"
h_assert_eq "yes" "$([ -d "$HOME/Library/Caches" ] && echo yes || echo no)" "after a launch ~/Library/Caches exists, so avxemu can keep its load-time cache (without it every process pays seconds)"
# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- the launcher moves the old per-user files in before it starts, and says so
OLDS="$HOME/Library/Application Support/dev.mavergreen.claude-code"
OLDC="$HOME/Library/Caches/dev.mavergreen.claude-code"
mkdir -p "$OLDS" "$OLDC/2.1.100-abc"
printf 'kept\n' > "$OLDS/moved-by-launcher"
printf '#!/bin/sh\nexit 1\n' > "$H/lsof-free"; chmod +x "$H/lsof-free"
out="$(CC_LSOF="$H/lsof-free" run x)"
h_assert_eq "kept" "$(cat "$HOME/.local/share/claude-code/state/moved-by-launcher")" "a launch moves the old state into ~/.local/share/claude-code/state"
h_assert_fails test -e "$OLDS"
h_assert_fails test -e "$OLDC"
h_assert_contains "$out" "claude: the launcher's files now live in $HOME/.local/share/claude-code" "and says so"
out="$(run x)"
case "$out" in *"now live in"*) h_assert_eq "no message" "$out" "and says nothing the second time" ;; esac

out="$(CLAUDE_ENV_FILE="$H/my env" run x)"
h_assert_contains "$out" "env:CLAUDE_ENV_FILE=$OURS
" "an inherited CLAUDE_ENV_FILE is replaced by ours"
h_assert_contains "$out" "env:MAVERGREEN_USER_CLAUDE_ENV_FILE=$H/my env
" "an inherited CLAUDE_ENV_FILE is saved for ours to chain to"
out="$(cd "$H" && CLAUDE_ENV_FILE="my env" run x)"
h_assert_contains "$out" "env:MAVERGREEN_USER_CLAUDE_ENV_FILE=$H/my env
" "a relative inherited CLAUDE_ENV_FILE is saved as an absolute path"
out="$(CLAUDE_ENV_FILE="$OURS" MAVERGREEN_USER_CLAUDE_ENV_FILE="$H/my env" run x)"
h_assert_contains "$out" "env:CLAUDE_ENV_FILE=$OURS
" "a nested launch keeps ours"
h_assert_contains "$out" "env:MAVERGREEN_USER_CLAUDE_ENV_FILE=$H/my env
" "a nested launch keeps the saved user env file"
cp -R "$TREE" "$H/tree b"
out="$(CLAUDE_ENV_FILE="$H/tree b/share/claude-code/claude-env.sh" MAVERGREEN_USER_CLAUDE_ENV_FILE="$H/my env" run x)"
h_assert_contains "$out" "env:CLAUDE_ENV_FILE=$OURS
" "a launch nested in another tree's session uses ours"
h_assert_contains "$out" "env:MAVERGREEN_USER_CLAUDE_ENV_FILE=$H/my env
" "a launch nested in another tree's session keeps the user's env file, not that tree's"
UL="$HOME/.local/share/claude-code/claude-env.sh"
out="$(CLAUDE_ENV_FILE="$UL" run x)"
h_assert_contains "$out" "env:CLAUDE_ENV_FILE=$OURS
" "a user env file at a path like a tree's is replaced by ours"
h_assert_contains "$out" "env:MAVERGREEN_USER_CLAUDE_ENV_FILE=$UL
" "a user env file at a path like a tree's, with no tree's lib.sh beside it, is saved for ours to chain to"
# spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md -- a tree's own env file is known by the lib.sh beside it
BT="$H/bare tree"
mkdir -p "$BT/share/claude-code" "$BT/libexec/claude-code"
cp "$OURS" "$BT/share/claude-code/claude-env.sh"
cp "$TREE/libexec/claude-code/lib.sh" "$BT/libexec/claude-code/lib.sh"
out="$(CLAUDE_ENV_FILE="$BT/share/claude-code/claude-env.sh" MAVERGREEN_USER_CLAUDE_ENV_FILE="$H/my env" run x)"
h_assert_contains "$out" "env:MAVERGREEN_USER_CLAUDE_ENV_FILE=$H/my env
" "a tree with lib.sh and nothing else is a tree: its env file is not saved as the user's"

pathof() { printf '%s' "${1##*env:PATH=}"; }
P0="$PATH"
CB="$TREE/libexec/claude-code/claude-bin"
out="$(run x)"
h_assert_eq "$CB:$P0:$HOME/.local/bin" "$(pathof "$out")" "absent: appended at the end"
out="$(PATH="$HOME/.local/bin:$P0" run x)"
h_assert_eq "$CB:$HOME/.local/bin:$P0" "$(pathof "$out")" "present: unchanged"
out="$(PATH="$HOME/.local/bin/../bin:$P0" run x)"
h_assert_eq "$CB:$HOME/.local/bin/../bin:$P0:$HOME/.local/bin" "$(pathof "$out")" "non-canonical entry is not equal"
ln -s "$HOME" "$H/homelink"
out="$(PATH="$H/homelink/.local/bin:$P0" run x)"
h_assert_eq "$CB:$H/homelink/.local/bin:$P0:$HOME/.local/bin" "$(pathof "$out")" "symlinked entry is not physical: physical appended"
out="$(HOME="$H/homelink" PATH="$P0:$H/home/.local/bin" run x)"
h_assert_eq "$CB:$P0:$H/home/.local/bin:$H/homelink/.local/bin" "$(pathof "$out")" "non-canonical HOME: a physical entry does not count, since claude update wants HOME's own spelling"
out="$(HOME="$H/homelink" PATH="$P0:$H/homelink/.local/bin" run x)"
h_assert_eq "$CB:$P0:$H/homelink/.local/bin" "$(pathof "$out")" "non-canonical HOME: literal entry counts"
out="$(HOME="$H/homelink" run x)"
h_assert_eq "$CB:$P0:$H/homelink/.local/bin" "$(pathof "$out")" "non-canonical HOME: appended as HOME spells it, or claude update warns it is not in PATH"
out="$(PATH="$HOME/.local/bi[n]:$P0" run x)"
h_assert_eq "$CB:$HOME/.local/bi[n]:$P0:$HOME/.local/bin" "$(pathof "$out")" "a glob-shaped entry is compared, not expanded"

out="$(PATH="$CB:$P0" run x)"
h_assert_eq "$CB:$P0:$HOME/.local/bin" "$(pathof "$out")" "claude-bin already first: not added again"
out="$(PATH="$P0:$CB" run x)"
h_assert_eq "$CB:$P0:$HOME/.local/bin" "$(pathof "$out")" "claude-bin elsewhere: moved first, once"

out="$(H_CPU_FEATURES=" FPU SSE4.2 " run x)"
h_assert_contains "$out" "AVX" "refuses without AVX1.0"
h_assert_contains "$out" "exit:1" "AVX refusal exits 1"
h_assert_fails sh -c "case \"\$1\" in *fake-claude*) exit 0;; esac; exit 1" x "$out"
out="$(H_CPU_FEATURES="" run x)"
h_assert_contains "$out" "could not read this Mac's CPU features" "an empty features answer is refused"
h_assert_contains "$out" "exit:1" "that refusal exits 1"
mkdir -p "$H/fakesbin"
cp "$H/bin/sysctl" "$H/fakesbin/sysctl"
out="$(PATH=/usr/bin:/bin CC_SBIN="$H/fakesbin" run x)"
h_assert_contains "$out" "fake-claude" "a PATH without sbin still finds sysctl"
out="$(PATH=/usr/bin:/bin CC_SBIN="$H/fakesbin" H_CPU_FEATURES=" FPU SSE4.2 " run x)"
h_assert_contains "$out" "lacks AVX" "the sysctl found that way is the one asked"

mv "$MG/fakert/mavergreen.plist" "$MG/fakert/p"
out="$(run x)"
h_assert_contains "$out" "fakert is not installed; get it from https://example.invalid/fakert/releases" "missing runtime"
h_assert_contains "$out" "exit:1" "missing runtime exits 1"
mv "$MG/fakert/p" "$MG/fakert/mavergreen.plist"
mv "$MG/agent-command-shims" "$H/shims.away"
out="$(run x)"
h_assert_contains "$out" "agent-command-shims is not installed; get it from https://example.invalid/agent-command-shims/releases" "missing shims are refused by name"
h_assert_contains "$out" "exit:1" "missing shims exit 1"
mv "$H/shims.away" "$MG/agent-command-shims"
cp "$RQ" "$H/requires.orig"
printf "avxemu https://example.invalid/avxemu/releases\nfakert https://example.invalid/fakert/releases" > "$RQ"
mv "$MG/fakert/mavergreen.plist" "$MG/fakert/p"
out="$(run x)"
h_assert_contains "$out" "fakert is not installed; get it from https://example.invalid/fakert/releases" "requires line without a trailing newline is read"
printf "avxemu https://example.invalid/avxemu/releases\nfakert https://example.invalid/fakert/releases 1.2-mavericks.3\n" > "$RQ"
out="$(run x)"
h_assert_contains "$out" "fakert is not installed; get it from https://example.invalid/fakert/releases" "a requires line's minimum stays out of the URL"
h_assert_eq "" "$(printf "%s" "$out" | grep -F 1.2-mavericks.3)" "a requires line's minimum is not printed"
mv "$MG/fakert/p" "$MG/fakert/mavergreen.plist"
rm "$RQ"
out="$(run x)"
h_assert_contains "$out" "missing $RQ" "missing requires file is named"
h_assert_contains "$out" "exit:1" "missing requires file exits 1"
cp "$H/requires.orig" "$RQ"

chmod -x "$MG/computer-use-macosx/bin/computer-use-macosx"
out="$(run mcp list)"
h_assert_contains "$out" "arg:--settings=" "settings still injected"
case "$out" in *"--mcp-config="*) h_assert_eq "no mcp-config" "$out" "non-executable server drops --mcp-config" ;; esac
chmod +x "$MG/computer-use-macosx/bin/computer-use-macosx"
rm "$TREE/share/claude-code/settings.json"
out="$(run mcp list)"
case "$out" in *"--settings="*) h_assert_eq "no settings" "$out" "absent settings.json drops --settings" ;; esac
h_assert_contains "$out" "arg:--allowedTools=Grep
arg:--mcp-config=" "order without settings"

(
  CC_MG="$MG"
  CC_TREE="$TREE"
  . "$TREE/libexec/claude-code/lib.sh"
  . "$TREE/libexec/claude-code/env.sh"
  AV="$MG/avxemu/lib/libavxemu.dylib"
  unset DYLD_INSERT_LIBRARIES
  cc_setup_env
  h_assert_eq "" "${DYLD_INSERT_LIBRARIES-}" "never inserts avxemu"
  DYLD_INSERT_LIBRARIES=/x.dylib; export DYLD_INSERT_LIBRARIES
  cc_setup_env
  h_assert_eq "/x.dylib" "$DYLD_INSERT_LIBRARIES" "a pre-set value is left alone"
  DYLD_INSERT_LIBRARIES="$AV"; export DYLD_INSERT_LIBRARIES
  cc_setup_env
  h_assert_eq "$AV" "$DYLD_INSERT_LIBRARIES" "a pre-set avxemu value is unchanged"
  unset DYLD_INSERT_LIBRARIES
  PATH=""
  cc_setup_env
  h_assert_eq "$CC_TREE/libexec/claude-code/claude-bin:$HOME/.local/bin" "$PATH" "empty PATH gains no empty entry"
  CLAUDE_ENV_FILE=""; export CLAUDE_ENV_FILE
  cc_setup_env
  h_assert_eq "$OURS" "$CLAUDE_ENV_FILE" "an empty inherited CLAUDE_ENV_FILE becomes ours"
  h_assert_eq "unset" "${MAVERGREEN_USER_CLAUDE_ENV_FILE-unset}" "an empty inherited CLAUDE_ENV_FILE is not saved"
  [ "$H_FAILS" -eq 0 ]
) || H_FAILS=$((H_FAILS+1))
(
  CC_MG="$MG"
  CC_TREE="$TREE"
  . "$TREE/libexec/claude-code/lib.sh"
  . "$TREE/libexec/claude-code/env.sh"
  unset DYLD_INSERT_LIBRARIES
  PATH=/usr/bin:/bin
  cc_setup_env
  h_assert_eq "" "${DYLD_INSERT_LIBRARIES-}" "cc_setup_env never inserts avxemu with PATH=/usr/bin:/bin"
  CC_TREE="$H/no tree"
  CLAUDE_ENV_FILE="$H/my env"; export CLAUDE_ENV_FILE
  unset MAVERGREEN_USER_CLAUDE_ENV_FILE
  cc_setup_env
  h_assert_eq "$H/my env" "$CLAUDE_ENV_FILE" "without our env file, an inherited CLAUDE_ENV_FILE is left alone"
  h_assert_eq "unset" "${MAVERGREEN_USER_CLAUDE_ENV_FILE-unset}" "without our env file, nothing is saved"
  unset CLAUDE_ENV_FILE
  cc_setup_env
  h_assert_eq "unset" "${CLAUDE_ENV_FILE-unset}" "without our env file, an unset CLAUDE_ENV_FILE stays unset"
  [ "$H_FAILS" -eq 0 ]
) || H_FAILS=$((H_FAILS+1))

# spec: an archive bundles each requirement under deps/; installed, it is reached through
#       ~/.local/share/claude-code/current, and every path it renders goes through current
mk_archive() {
  cp -R "$H_REPO/tree" "$1"
  cp "$TREE/libexec/drydock-macho-rewrite" "$1/libexec/"
  cp "$H_REPO/packaging/recipe.in" "$1/share/claude-code/recipe"
  for s in avxemu recaulk libcxx22 icu computer-use-macosx agent-command-shims; do
    printf '%s https://example.invalid/%s/releases\n' "$s" "$s"
    mkdir -p "$1/deps/$s"
  done > "$1/share/claude-code/requires"
  printf '9.9\n' > "$1/share/claude-code/version"
  printf 'archive recipe-id\n' > "$1/share/claude-code/recipe-id"
  mkdir -p "$1/deps/computer-use-macosx/bin"
  printf '#!/bin/sh\n' > "$1/deps/computer-use-macosx/bin/computer-use-macosx"
  chmod +x "$1/deps/computer-use-macosx/bin/computer-use-macosx"
}
standalone() {
  _sd="$1/claude-code"
  _ss="$_sd/state"
  _sc="$_sd/current"
  _sr="$(rdir "$_ss" standalone "$_sc")"
  mkdir -p "$_sd"
  mk_archive "$_sd/claude-code-9.9"
  ln -s claude-code-9.9 "$_sc"
  rm -f "$HOME/.local/bin/claude"
  ln -s "$_sc/bin/claude" "$HOME/.local/bin/claude"
  rm -f "$H/drydock-recipe"
  out="$(run x)"
  h_assert_contains "$out" "fake-claude" "$2: the archive runs through ~/.local/bin/claude and current"
  h_assert_absent "$_sc/deps/recaulk/mavergreen.plist" "$2: a bundled requirement has no mavergreen.plist"
  h_assert_eq "$(recipe_fields "$_sc/deps")" "$(fields "$H/drydock-recipe" 2>/dev/null)" "$2: drydock gets the bundled requirements' paths through current"
  h_assert_eq "$(printf 'arg:--allowedTools=Grep\narg:--settings=%s\narg:--mcp-config=%s\narg:x' "$_sr/settings.json" "$_sr/mcp-config.json")" "$(args "$out")" "$2: argv names the rendered settings and mcp-config"
  h_assert_contains "$(cat "$_sr/mcp-config.json" 2>/dev/null)" "\"command\": \"$_sc/deps/computer-use-macosx/bin/computer-use-macosx\"," "$2: mcp-config names the bundled server through current"
  h_assert_contains "$(cat "$_sr/settings.json" 2>/dev/null)" "\"command\": \"'$_sc/libexec/claude-code/prepare'\" }" "$2: settings run prepare through current"
  h_assert_ok cmp -s "$H/drydock-recipe" "$_sr/recipe"
  h_assert_contains "$out" "env:CLAUDE_ENV_FILE=$_sc/share/claude-code/claude-env.sh
" "$2: CLAUDE_ENV_FILE, and so the bundled shims, goes through current"
  h_assert_contains "$out" "env:AGENT_COMMAND_SHIMS_BIN=$_sc/deps/agent-command-shims/bin
" "$2: AGENT_COMMAND_SHIMS_BIN names the bundled shims through current"
  h_assert_eq "$_sc/libexec/claude-code/claude-bin" "$(pathof "$out" | cut -d: -f1)" "$2: claude-bin goes through current"
  h_assert_contains " $(ls "$_sd/cache" 2>/dev/null | tr '\n' ' ')" " 2.1.289-standalone-" "$2: the archive's cache entry names its flavour"
  # spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- an installed archive claims ~/.local/bin/claude through current; a pkg's link, or none, gives way to it
  rm -f "$HOME/.local/bin/claude"
  "$_sc/bin/claude" x >/dev/null 2>&1 || :
  h_assert_eq "$_sc/bin/claude" "$(readlink "$HOME/.local/bin/claude")" "$2: the installed archive claims the link through current"
  rm -f "$HOME/.local/bin/claude"
  ln -s /usr/local/mavergreen/bin/claude "$HOME/.local/bin/claude"
  "$_sc/bin/claude" x >/dev/null 2>&1 || :
  h_assert_eq "$_sc/bin/claude" "$(readlink "$HOME/.local/bin/claude")" "$2: the installed archive takes the link from the pkg, the last to run winning"
  # spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- the takeover's way back names the standalone uninstall when the archive runs
  mkdir -p "$_sd/var/claude-code" "$HOME/.local/share/claude-mavericks"
  printf 'Removed /usr/local/lib/mf-shim.dylib\n' > "$_sd/var/claude-code/removed-mavericks-forever"
  out="$("$_sc/bin/claude" x 2>&1 || :)"
  case "$_sd" in
    "$HOME/.local/share/claude-code") _sw="~/.local/share/claude-code" ;;
    *) _sw="'$_sd'" ;;
  esac
  h_assert_contains "$out" "uninstall the standalone Claude Code first (rm -rf $_sw)" "$2: the archive's takeover names the standalone uninstall"
  case "$out" in *"sudo mavergreen uninstall"*) h_assert_eq "no pkg uninstall" "$out" "$2: the archive's takeover does not name the pkg's uninstall" ;; esac
  rm -rf "$_sd/var"
  mv "$_sc/deps/icu" "$H/icu.away"
  out="$(run x)"
  h_assert_contains "$out" "icu is not installed; get it from https://example.invalid/icu/releases" "$2: a requirement neither bundled nor installed is refused"
  mv "$H/icu.away" "$_sc/deps/icu"
  _st="$H/Down loads/claude-code-9.9"
  mkdir -p "$H/Down loads"
  mk_archive "$_st"
  rm -f "$H/drydock-recipe"
  out="$("$_st/bin/claude" x 2>&1 || echo "exit:$?")"
  h_assert_contains "$out" "fake-claude" "$2: an archive run from elsewhere runs"
  h_assert_eq "$(recipe_fields "$_st/deps")" "$(fields "$H/drydock-recipe" 2>/dev/null)" "$2: an archive run from elsewhere renders its own real paths"
  h_assert_contains "$out" "env:CLAUDE_ENV_FILE=$_st/share/claude-code/claude-env.sh
" "$2: and its own CLAUDE_ENV_FILE"
  h_assert_ok cmp -s "$H/drydock-recipe" "$(rdir "$_ss" standalone "$_st")/recipe"
  rm -f "$HOME/.local/bin/claude"
  "$_st/bin/claude" x >/dev/null 2>&1 || :
  h_assert_absent "$HOME/.local/bin/claude" "$2: an archive run from elsewhere leaves the link alone"
  ln -s /usr/local/mavergreen/bin/claude "$HOME/.local/bin/claude"
  "$_st/bin/claude" x >/dev/null 2>&1 || :
  h_assert_eq "/usr/local/mavergreen/bin/claude" "$(readlink "$HOME/.local/bin/claude")" "$2: an archive run from elsewhere leaves the pkg's link alone"
  rm -f "$HOME/.local/bin/claude"
  ln -s /elsewhere/claude "$HOME/.local/bin/claude"
  "$_st/bin/claude" x >/dev/null 2>&1 || :
  h_assert_eq "/elsewhere/claude" "$(readlink "$HOME/.local/bin/claude")" "$2: an archive run from elsewhere leaves a foreign link alone"
  rm -f "$HOME/.local/bin/claude"
  ln -s "$_sc/bin/claude" "$HOME/.local/bin/claude"
  h_assert_eq "$(recipe_fields "$_sc/deps")" "$(fields "$_sr/recipe" 2>/dev/null)" "$2: a trial archive leaves the installed archive's rendered files alone"
  h_assert_eq "$_sc" "$(cat "$_sr/tree")" "$2: a rendered dir records the tree it was rendered for"
  out="$(run x)"
  h_assert_ok test -d "$(rdir "$_ss" standalone "$_st")"
  h_assert_ok test -d "$_sr"
  rm -rf "$H/Down loads"
  out="$(run x)"
  h_assert_absent "$(rdir "$_ss" standalone "$_st")" "$2: once the trial tree is gone, the next launch prunes its rendered dir"
  h_assert_ok test -d "$_sr"
  rm -rf "$H/Down loads"
  rm -f "$HOME/.local/bin/claude"
  ln -s "$MG/bin/claude" "$HOME/.local/bin/claude"
}
h_assert_contains "$HOME" " " "HOME holds a space"
cksum "$RP"/* > "$H/pkg-rendered"
standalone "$HOME/.local/share" "archive"
h_assert_eq "$(cat "$H/pkg-rendered")" "$(cksum "$RP"/*)" "archives under the same HOME leave the pkg's rendered files alone"
h_assert_eq "2" "$(ls "$ST/rendered" | wc -l | tr -d ' ')" "the pkg and the installed archive each keep a rendered directory; the trial's tree is gone, so its dir was pruned"
XDG_DATA_HOME="$H/xdg da&ta|x"; export XDG_DATA_HOME
standalone "$XDG_DATA_HOME" "archive under an XDG_DATA_HOME with a space, & and |"
unset XDG_DATA_HOME
rm -rf "$DS/claude-code-9.9" "$DS/current"

nohold() { (unset DISABLE_AUTOUPDATER; "$HOME/.local/bin/claude" "$@"); }

VD="$HOME/.local/share/claude/versions"
install_cdn() { cp "$H/cdn/$1/darwin-x64/claude" "$VD/$1"; }
runs() { h_assert_contains "$1" "fake-claude $2" "$3"; }
for v in 2.1.284 2.1.285 2.1.288; do h_cdn_publish $v; done
rm -f "$VD"/*
for v in 2.1.284 2.1.285 2.1.288 2.1.289; do install_cdn $v; done
printf '2.1.285\n' > "$ST/current"
out="$(DISABLE_AUTOUPDATER=1 "$HOME/.local/bin/claude" update 2>&1 || :)"
runs "$out" 2.1.285 "update under hold: recording launch stays on current"
out="$(DISABLE_AUTOUPDATER=1 "$HOME/.local/bin/claude" x 2>&1 || :)"
runs "$out" 2.1.289 "update is honoured at the next launch"

for v in 2.1.284 2.1.285 2.1.288 2.1.289; do install_cdn $v; done
runs "$(nohold install 2.1.285 2>&1 || :)" 2.1.289 "install of an installed older version: recording launch runs newest"
runs "$(nohold x 2>&1 || :)" 2.1.285 "next launch runs the installed older version"
h_assert_ok test -e "$VD/2.1.284"
runs "$(nohold x 2>&1 || :)" 2.1.289 "the one after is back on newest"
h_assert_fails test -e "$VD/2.1.284"

h_cdn_publish 2.1.287
runs "$(nohold install 2.1.287 2>&1 || :)" 2.1.289 "install of an absent version: recording launch runs newest"
install_cdn 2.1.287
runs "$(nohold x 2>&1 || :)" 2.1.287 "next launch runs the version Claude Code downloaded"
runs "$(nohold x 2>&1 || :)" 2.1.289 "then newest again"

rm -rf "$HOME/.local/share/claude" "$CA" "$ST"
h_cdn_publish 2.1.280
h_cdn_publish 2.1.285
h_cdn_latest 2.1.280
out="$(nohold x 2>&1 || :)"
h_assert_contains "$out" "fake-claude 2.1.280" "280 built and run"
V="$HOME/.local/share/claude/versions"
cp "$H/cdn/2.1.285/darwin-x64/claude" "$V/2.1.285"
cp "$H/cdn/2.1.289/darwin-x64/claude" "$V/2.1.289"
printf '2.1.289\n' > "$H/drydock-refuses"
out="$(nohold x 2>&1 || :)"
h_assert_contains "$out" "fake-claude 2.1.280" "fallback runs the cached older entry"
h_assert_ok test -e "$V/2.1.280"
h_assert_ok test -e "$CA/2.1.280-pkg-$(cat "$RP/recipe" "$TREE/share/claude-code/recipe-id" | shasum -a 256 | cut -c1-16)/claude"
h_assert_ok test -e "$V/2.1.289"
h_assert_absent "$V/2.1.285" "a fallback launch prunes the versions between the one it runs and the one drydock refused"


rm -rf "$V" "$CA" "$ST"
mkdir -p "$V"
for v in 2.1.288 2.1.289; do install_cdn $v; done
out="$(nohold install 2.1.288 2>&1 || echo "exit:$?")"
h_assert_contains "$out" "cannot run Claude Code 2.1.289" "install launch dies when newest cannot be patched"
h_assert_contains "$out" "exit:1" "that launch exits 1"
runs "$(nohold x 2>&1 || :)" 2.1.288 "the next launch still honours install 2.1.288"

rm -rf "$V" "$ST"
mv "$H/cdn/latest" "$H/latest.off"
out="$(nohold install 2.1.288 2>&1 || echo "exit:$?")"
h_assert_contains "$out" "exit:1" "install launch dies when nothing can be chosen"
h_assert_eq "install 2.1.288" "$(cat "$ST/repick" 2>/dev/null || :)" "the intent is still recorded"
mv "$H/latest.off" "$H/cdn/latest"

rm -rf "$V" "$ST" "$CA" "$H/drydock-refuses"
h_cdn_latest 2.1.289
runs "$(nohold x 2>&1 || :)" 2.1.289 "bootstrap records the checksum it verified"
cp "$TREE/share/claude-code/recipe" "$H/recipe.orig"
h_offline
printf '# the next recipe\n' > "$TREE/share/claude-code/recipe"
runs "$(nohold x 2>&1 || :)" 2.1.289 "offline after a recipe change: builds from the recorded checksum and runs"
rm -rf "$CA"
runs "$(nohold x 2>&1 || :)" 2.1.289 "offline after the cache is purged: builds and runs"
rm -rf "$CA" "$ST/verified"
out="$(nohold x 2>&1 || echo "exit:$?")"
h_assert_contains "$out" "cannot run Claude Code 2.1.289: could not verify Claude Code 2.1.289 while offline" "offline with no record cannot verify"
h_assert_contains "$out" "exit:1" "and does not run"
h_online
cp "$H/recipe.orig" "$TREE/share/claude-code/recipe"

rm -rf "$V" "$ST" "$CA"
mkdir -p "$V"
install_cdn 2.1.289
h_cdn_publish 2.1.290
printf '# changed after its manifest\n' >> "$H/cdn/2.1.290/darwin-x64/claude"
printf '2.1.290\n' > "$H/cdn/stable"
runs "$(nohold install stable 2>&1 || :)" 2.1.289 "install stable: the recording launch runs 2.1.289"
out="$(nohold x 2>&1 || echo "exit:$?")"
h_assert_contains "$out" "could not fetch Claude Code 2.1.290 for the stable channel; using the newest installed version" "a failed channel download is noted"
runs "$out" 2.1.289 "and the launch runs the newest installed version"
h_assert_fails test -e "$ST/repick"
runs "$(nohold x 2>&1 || :)" 2.1.289 "the next launch runs too"

rm -rf "$ST"
out="$(nohold install 2.1.206 2>&1 || echo "exit:$?")"
h_assert_contains "$out" "Claude Code 2.1.206 predates 2.1.207" "install of a version before 2.1.207 is refused, saying why, instead of Claude Code reporting an install the launcher will not run"
h_assert_contains "$out" "exit:1" "that refusal exits 1"
case "$out" in *fake-claude*) h_assert_eq "Claude Code not run" "$out" "a refused install does not run Claude Code" ;; esac
h_assert_absent "$ST/repick" "a refused install records no intent"
runs "$(nohold install 2.1.289 2>&1 || :)" 2.1.289 "install of a supported version still runs Claude Code's install"
h_assert_eq "install 2.1.289" "$(cat "$ST/repick" 2>/dev/null || :)" "and records it"
runs "$(nohold install stable 2>&1 || :)" 2.1.289 "install of a channel still runs Claude Code's install"
h_assert_eq "install stable" "$(cat "$ST/repick" 2>/dev/null || :)" "and records it"

rm -rf "$V" "$ST" "$CA"
mkdir -p "$V"
cp "$H/cdn/2.1.289/darwin-x64/claude" "$V/2.1.401"
h_cdn_latest 2.1.289
out="$(nohold x 2>&1 || echo "exit:$?")"
h_assert_contains "$out" "Claude Code 2.1.401 is not published at $CLAUDE_CODE_CDN; running the latest, 2.1.289" "a launch whose version the CDN does not publish says so"
runs "$out" 2.1.289 "and runs the latest instead of dying"
h_assert_ok test -e "$V/2.1.401"
h_done
