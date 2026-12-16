#!/bin/sh
# platform: host-agnostic -- drives packaging/install.sh with curl, tar and shasum, as 10.9 has them
#   usage: sh tests/install-standalone-test.sh
#          The README's default one-liner: from a file:// release tree it fetches the latest archive, checks it
#          against SHA256SUMS, unpacks it under ~/.local/share/claude-code, points current at it and
#          ~/.local/bin/claude at current's launcher, with no sudo. A rerun changes nothing, a newer release
#          replaces the older, a mismatched archive changes nothing, and state/ and cache/ are never touched.
#          A shared installation stays in place even when it comes first in PATH.
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
I="$H_REPO/packaging/install.sh"
REL="$H/rel"
DL="$REL/claude-code/releases/latest/download"
MAVERGREEN_RELEASES="file://$(printf %s "$REL" | sed "s/%/%25/g; s/ /%20/g; s/#/%23/g; s/?/%3F/g")"
# spec: tests/lib/harness.sh h_setup -- its root holds no claude-code pkg, so the host's own pkg is never what the installer finds
MAVERGREEN_INSTALL_ROOT="$H/root"
MF_RG_SHA256="$(printf 'mf rg\n' | shasum -a 256 | cut -d' ' -f1)"
PATH="$HOME/.local/bin:$PATH"
export MAVERGREEN_RELEASES MAVERGREEN_INSTALL_ROOT MF_RG_SHA256 PATH
SHARE="$HOME/.local/share/claude-code"
LINK="$HOME/.local/bin/claude"
PKGNOTE="Claude Code for Mavericks: the claude-code pkg is also installed; its updater keeps it current, and install.sh --pkg updates it here"
DONE="Claude Code for Mavericks: done. Run claude."

cat > "$H/bin/sudo" <<'SUDO'
#!/bin/sh
echo "sudo $*" >> "$H/run.log"
exit 1
SUDO
cat > "$H/bin/sw_vers" <<'SW'
#!/bin/sh
printf '%s\n' "${H_OSVER-10.9.5}"
SW
# platform: the installer takes only an x86_64 Mac; CI's runners may be arm64 or Linux
cat > "$H/bin/uname" <<'UN'
#!/bin/sh
case "$*" in -m) echo x86_64 ;; -s) echo Darwin ;; *) exec /usr/bin/uname "$@" ;; esac
UN
chmod +x "$H/bin/sudo" "$H/bin/sw_vers" "$H/bin/uname"
hash -r

release() {
  rm -rf "$DL" "$H/stage"
  _t="$H/stage/claude-code-$1"
  mkdir -p "$DL" "$_t/bin" "$_t/deps/avxemu" "$_t/share/claude-code"
  printf '#!/bin/sh\necho "launcher %s $*"\n' "$1" > "$_t/bin/claude"
  chmod +x "$_t/bin/claude"
  printf '%s\n' "$1" > "$_t/share/claude-code/version"
  ( cd "$H/stage" && tar -czf "$DL/claude-code-$1-macos-x86_64.tar.gz" "claude-code-$1" ) || return 1
  ( cd "$DL" && shasum -a 256 "claude-code-$1-macos-x86_64.tar.gz" > SHA256SUMS &&
    printf '%s  claude-code-%s.pkg\n' 0000000000000000000000000000000000000000000000000000000000000000 "$1" >> SHA256SUMS ) || return 1
}
run() { : > "$H/run.log"; rc=0; out="$(sh "$I" "$@" 2>&1)" || rc=$?; log="$(cat "$H/run.log")"; last="$(printf '%s\n' "$out" | tail -n 1)"; }
snapshot() { (cd "$SHARE" && find . -print | LC_ALL=C sort && ls -liR . && cd "$HOME/.local/bin" && ls -li .) 2>&1; }

release 20261209.1
run
h_assert_eq 0 "$rc" "installs: $out"
h_assert_eq "claude-code-20261209.1" "$(readlink "$SHARE/current")" "current names the release"
h_assert_ok test -x "$SHARE/claude-code-20261209.1/bin/claude"
h_assert_eq "$SHARE/current/bin/claude" "$(readlink "$LINK")" "~/.local/bin/claude links to current's launcher"
h_assert_eq "launcher 20261209.1 --version" "$("$LINK" --version)" "the link runs the archive's launcher"
h_assert_eq "" "$log" "no sudo"
h_assert_eq "$DONE" "$last" "gives the short command when it resolves to the installed launcher"
case "$out" in *"sudo "*) h_assert_eq "no shared command" "$out" "no extra instructions when PATH works" ;; esac
h_assert_eq "" "$(ls -A "$SHARE" | grep '^\.install' || :)" "the temp dir is removed after success"

mkdir -p "$SHARE/state" "$SHARE/cache/2.1.339-standalone-k"
printf 'kept\n' > "$SHARE/state/s"; printf 'kept\n' > "$SHARE/cache/2.1.339-standalone-k/claude"
_before="$(snapshot)"
run
h_assert_eq 0 "$rc" "a rerun succeeds: $out"
h_assert_contains "$out" "20261209.1 is already installed" "a rerun says it is current"
h_assert_eq "$_before" "$(snapshot)" "a rerun of the same version changes nothing"
h_assert_eq "" "$log" "a rerun runs no sudo"

release 20261210.1
run
h_assert_eq 0 "$rc" "upgrades: $out"
h_assert_eq "claude-code-20261210.1" "$(readlink "$SHARE/current")" "current names the newer release"
h_assert_absent "$SHARE/claude-code-20261209.1" "the older release is removed"
h_assert_eq "kept" "$(cat "$SHARE/state/s")" "an update leaves state/ alone"
h_assert_eq "kept" "$(cat "$SHARE/cache/2.1.339-standalone-k/claude")" "an update leaves cache/ alone"
h_assert_eq "$SHARE/current/bin/claude" "$(readlink "$LINK")" "the link still goes through current"

release 20261211.1
printf 'x' >> "$DL/claude-code-20261211.1-macos-x86_64.tar.gz"
_before="$(snapshot)"
run
h_assert_eq 1 "$rc" "a mismatched archive is refused"
h_assert_contains "$out" "claude-code-20261211.1-macos-x86_64.tar.gz does not match" "and says so"
h_assert_eq "$_before" "$(snapshot)" "a mismatched archive changes nothing"

release 20261212.1
rm "$LINK"; printf 'someone else\n' > "$LINK"
run
h_assert_eq 0 "$rc" "installs beside a foreign ~/.local/bin/claude: $out"
h_assert_eq "someone else" "$(cat "$LINK")" "the foreign file is left alone"
h_assert_contains "$out" "Leaving $LINK alone." "and says so"
h_assert_contains "$last" "Run '$SHARE/current/bin/claude'" "direct command bypasses the foreign file"
h_assert_contains "$out" "export PATH='$SHARE/current/bin'" "PATH bypasses a foreign launcher"
rm "$LINK"
ln -s /elsewhere/claude "$LINK"
run
h_assert_eq /elsewhere/claude "$(readlink "$LINK")" "a foreign link stays"
h_assert_contains "$last" "Run '$SHARE/current/bin/claude'" "direct command bypasses the foreign link"
rm "$LINK"

case "$out" in *"$PKGNOTE"*) h_assert_eq "no pkg note" "$out" "without the pkg, no note about it" ;; esac
release 20261213.1
mkdir -p "$H/root/usr/local/mavergreen/claude-code"
: > "$H/root/usr/local/mavergreen/claude-code/mavergreen.plist"
run
h_assert_eq 0 "$rc" "with the pkg installed, the archive installs anyway: $out"
h_assert_eq "claude-code-20261213.1" "$(readlink "$SHARE/current")" "with the pkg installed, current names the release"
h_assert_eq "$PKGNOTE
$DONE" "$(printf '%s\n' "$out" | tail -n 2)" "with the pkg installed, the note comes just before done."
h_assert_eq "" "$log" "with the pkg installed, no sudo"
rm "$H/root/usr/local/mavergreen/claude-code/mavergreen.plist"

MFBIN="$H/root/usr/local/bin"
mkdir -p "$MFBIN"
printf '#!/bin/sh\nMF_GEN=3\n' > "$MFBIN/claude"
chmod +x "$MFBIN/claude"
printf 'mf rg\n' > "$MFBIN/rg"
saved_path="$PATH"
PATH="$MFBIN:$PATH"
run
PATH="$saved_path"
h_assert_eq 0 "$rc" "upgrades from Mavericks Forever: $out"
h_assert_eq "" "$log" "no sudo even with a matching rg"
h_assert_eq "MF_GEN=3" "$(tail -n 1 "$MFBIN/claude")" "shared launcher stays"
h_assert_eq "mf rg" "$(cat "$MFBIN/rg")" "shared rg stays"
h_assert_contains "$out" 'Move the existing /usr/local/bin/claude aside' "flags the conflict"
h_assert_contains "$out" 'export PATH="$HOME/.local/bin:$PATH"' "a shadowed launcher needs PATH prepended"
h_assert_contains "$out" '~/.local/bin/claude' "gives a direct command"

mv "$HOME/.local/bin" "$H/user-bin"
mv "$MFBIN/claude" "$H/shared-claude"
ln -s "$MFBIN" "$HOME/.local/bin"
run
h_assert_absent "$MFBIN/claude" "a shared bin directory never gets a per-user link"
h_assert_contains "$last" "Run '$SHARE/current/bin/claude'" "bypass a shared bin directory"
rm "$HOME/.local/bin"
mv "$H/user-bin" "$HOME/.local/bin"

XDG_DATA_HOME="$H/xdg"; export XDG_DATA_HOME; run
h_assert_eq 0 "$rc" "installs under an absolute XDG_DATA_HOME: $out"
h_assert_eq "claude-code-20261213.1" "$(readlink "$H/xdg/claude-code/current")" "XDG_DATA_HOME replaces ~/.local/share"
h_assert_eq "$H/xdg/claude-code/current/bin/claude" "$(readlink "$LINK")" "the link goes through XDG_DATA_HOME's current"
XDG_DATA_HOME=rel/xdg; run; unset XDG_DATA_HOME
h_assert_eq "$SHARE/current/bin/claude" "$(readlink "$LINK")" "a relative XDG_DATA_HOME is ignored"

release 20261214.1
rc=0; out="$(cat "$I" | sh -s 2>&1)" || rc=$?
h_assert_eq 0 "$rc" "piped into sh, installs the archive: $out"
h_assert_eq "claude-code-20261214.1" "$(readlink "$SHARE/current")" "piped into sh, current names the release"

rc=0; out="$(PATH="${PATH#"$HOME/.local/bin:"}" sh "$I" 2>&1)" || rc=$?
h_assert_contains "$out" 'export PATH="$HOME/.local/bin:$PATH"' "missing directory gets a copyable PATH command"
h_assert_contains "$out" '~/.local/bin/claude' "can run without editing PATH"

# spec: packaging/install.sh shared_instructions -- run the printed command under a fake root, then use the same launcher as different accounts.
shared="$MFBIN/claude"
recipe="$(printf '%s\n' "$out" | sed -n '/^sudo .*mkdir/,/^CLAUDE$/p')"
h_assert_contains "$recipe" '/usr/local/bin/claude' "offers a shared launcher"
[ -n "$recipe" ] || exit 1
printf '%s\n' "$recipe" | sed 's|/usr/local|./usr/local|g; s|^sudo ||; s|&& sudo |\&\& |' > "$H/create"
(cd "$H/root" && sh "$H/create") || exit 1
h_assert_ok test -x "$shared"
h_assert_eq "launcher 20261214.1 --version" "$(cd "$H/root" && "$shared" --version)" "current account uses standalone"
other="$H/other user"
mkdir -p "$other"
rc=0; (cd "$H/root" && HOME="$other" "$shared") 2>"$H/error" || rc=$?
h_assert_eq 1 "$rc" "no installation fails clearly"
install_command="$(sed -n '/^curl .*install[.]sh | sh$/p' "$H_REPO/README.md")"
h_assert_eq "$install_command" "$(tail -n 1 "$H/error")" "gives the new account a copyable install command on stderr"
pkg="$H/root/usr/local/mavergreen/bin/claude"
mkdir -p "$(dirname "$pkg")"
printf '#!/bin/sh\nprintf "pkg <%%s> <%%s>\\n" "$1" "$2"\nexit 37\n' > "$pkg"
chmod +x "$pkg"
rc=0; result="$(cd "$H/root" && HOME="$other" "$shared" 'a b' '*')" || rc=$?
h_assert_eq 37 "$rc" "package exit status survives"
h_assert_eq 'pkg <a b> <*>' "$result" "a second account uses the package with intact arguments"
h_assert_eq "launcher 20261213.1 x" "$(cd "$H/root" && HOME="$other" XDG_DATA_HOME="$H/xdg" "$shared" x)" "standalone in XDG_DATA_HOME takes precedence"
h_assert_eq "launcher 20261214.1 x" "$(cd "$H/root" && XDG_DATA_HOME=relative "$shared" x)" "relative XDG_DATA_HOME is ignored"
printf '%s\n' "$recipe" | sed -n '/^#!\/bin\/sh$/,/^exit 1$/p' > "$shared"
PATH="$MFBIN:$saved_path"
run
PATH="$saved_path"
h_assert_eq "$DONE" "$last" "the shared launcher already selects this install"
mv "$shared" "$H/dispatcher"
ln -s "$H/untouched" "$shared"
rc=0; (cd "$H/root" && sh "$H/create") 2>/dev/null || rc=$?
h_assert_fails test "$rc" = 0
h_assert_absent "$H/untouched" "never follows a dangling shared link"
rm "$shared"
mv "$H/shared-claude" "$shared"
rc=0; (cd "$H/root" && sh "$H/create") 2>/dev/null || rc=$?
h_assert_fails test "$rc" = 0
h_assert_eq "MF_GEN=3" "$(tail -n 1 "$shared")" "recipe refuses to overwrite a shared command"

# spec: packaging/install.sh install_standalone -- observe the two requested URLs and curl redirect policies without a live release server.
cat > "$H/bin/curl" <<'CURL'
#!/bin/sh
while [ "$#" -gt 0 ]; do
  case "$1" in
    --proto-redir) policy=$2; shift ;;
    -o) dest=$2; shift ;;
    -*) ;;
    *) url=$1 ;;
  esac
  shift
done
printf '%s %s\n' "$policy" "$url" >> "$H/curl.log"
cp "$H/rel/claude-code/releases/latest/download/${url##*/}" "$dest"
CURL
chmod +x "$H/bin/curl"
local_base=$MAVERGREEN_RELEASES
for scheme in http https; do
  release 20261216.1
  : > "$H/curl.log"
  MAVERGREEN_RELEASES="$scheme://example.org/claude"
  XDG_DATA_HOME="$H/$scheme"; export XDG_DATA_HOME
  run
  unset XDG_DATA_HOME
  h_assert_eq 0 "$rc" "$scheme installation succeeds: $out"
  prefix="=$scheme $MAVERGREEN_RELEASES/claude-code/releases/latest/download"
  h_assert_eq "$prefix/SHA256SUMS
$prefix/claude-code-20261216.1-macos-x86_64.tar.gz" "$(cat "$H/curl.log")" "$scheme only for checksums and archive"
done
MAVERGREEN_RELEASES=$local_base
rm "$H/bin/curl"

H_CPU_FEATURES=" FPU SSE4.2 "; export H_CPU_FEATURES; release 20261215.1; run; unset H_CPU_FEATURES
h_assert_eq 1 "$rc" "refuses a CPU without AVX"
h_assert_eq "claude-code-20261214.1" "$(readlink "$SHARE/current")" "refusing a CPU without AVX installs nothing"

for _args in --bogus --standalone -pkg "--pkg --pkg" "--pkg extra"; do
  # shellcheck disable=SC2086 # split on purpose
  run $_args
  h_assert_eq 2 "$rc" "refuses arguments '$_args'"
  h_assert_eq "usage: install.sh [--pkg]" "$out" "'$_args' gets the usage line"
  h_assert_eq "" "$log" "'$_args' runs no sudo"
done
h_assert_eq "claude-code-20261214.1" "$(readlink "$SHARE/current")" "refused arguments change nothing"

h_done
