#!/bin/sh
# platform: host-agnostic -- drives packaging/install.sh with curl, tar and shasum, as 10.9 has them
#   usage: sh tests/install-standalone-test.sh
#          The README's default one-liner: from a file:// release tree it fetches the latest archive, checks it
#          against SHA256SUMS, unpacks it under ~/.local/share/claude-code, points current at it and
#          ~/.local/bin/claude at current's launcher, with no sudo. A rerun changes nothing, a newer release
#          replaces the older, a mismatched archive changes nothing, and state/ and cache/ are never touched.
#          Mavericks Forever's /usr/local/bin/claude and rg are removed with sudo, and a refused sudo
#          leaves the command to run later. --pkg is tests/install-test.sh's; any other argument is refused.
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
DONE="Claude Code for Mavericks: done. Open a new Terminal window, then run claude."

# spec: packaging/install.sh install_standalone -- H_SUDO=refuse is an administrator who says no; otherwise the command runs
cat > "$H/bin/sudo" <<'SUDO'
#!/bin/sh
echo "sudo $*" >> "$H/run.log"
[ "${H_SUDO-}" != refuse ] || exit 1
"$@"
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
h_assert_eq "$DONE" "$last" "ends saying to open a new Terminal window, then run claude"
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
h_assert_contains "$out" "$LINK is not a link this installer made" "and says so"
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
mf() { mkdir -p "$MFBIN"; printf '#!/bin/sh\nMF_GEN=3\n' > "$MFBIN/claude"; printf "${1:-mf rg}\n" > "$MFBIN/rg"; }
RM="sudo rm -f $MFBIN/claude $MFBIN/rg"
QUIT="Claude Code for Mavericks: Mavericks Forever is installed here. Quit every running claude now: installing removes files it uses."
mf; run
h_assert_eq 0 "$rc" "installs over Mavericks Forever: $out"
h_assert_eq "$RM" "$log" "Mavericks Forever's claude and rg are removed with sudo"
h_assert_contains "$out" "$QUIT" "it says to quit every running claude first"
h_assert_absent "$MFBIN/claude" "Mavericks Forever's claude is gone"
h_assert_absent "$MFBIN/rg" "Mavericks Forever's rg is gone"
h_assert_eq "$DONE" "$last" "and it finishes"

mf "someone's rg"; run
h_assert_eq "sudo rm -f $MFBIN/claude" "$log" "an rg that is not Mavericks Forever's stays"
h_assert_eq "someone's rg" "$(cat "$MFBIN/rg")" "and is untouched"
rm -rf "$MFBIN"

mf; H_SUDO=refuse; export H_SUDO; run; unset H_SUDO
h_assert_eq 0 "$rc" "a refused sudo still installs: $out"
h_assert_eq "$RM" "$log" "it asked sudo once"
h_assert_contains "$out" "$RM" "a refused sudo prints the command to run later"
h_assert_ok test -f "$MFBIN/claude"
h_assert_eq "$DONE" "$last" "a refused sudo still ends with done."
rm -rf "$MFBIN"

mkdir -p "$MFBIN"; printf '#!/bin/sh\necho mine\n' > "$MFBIN/claude"; printf 'mf rg\n' > "$MFBIN/rg"; run
h_assert_eq "sudo rm -f $MFBIN/rg" "$log" "Mavericks Forever's rg goes on its own, as the postinstall removes it"
h_assert_eq "mine" "$(sh "$MFBIN/claude")" "a /usr/local/bin/claude that is not Mavericks Forever's stays"
rm -rf "$MFBIN"

mkdir -p "$MFBIN"; printf '#!/bin/sh\necho mine\n' > "$MFBIN/claude"; printf 'their rg\n' > "$MFBIN/rg"; run
h_assert_eq "" "$log" "neither file Mavericks Forever's: no sudo"
case "$out" in *"Quit every running claude"*) h_assert_eq "no quit note" "$out" "nothing to remove, no note to quit claude" ;; esac
rm -rf "$MFBIN"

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
h_assert_eq "Claude Code for Mavericks: done. Add ~/.local/bin to your PATH, then open a new Terminal window and run claude." "$(printf "%s\n" "$out" | tail -n 1)" "without ~/.local/bin in PATH, done. says to add it"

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
