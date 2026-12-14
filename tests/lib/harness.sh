#!/bin/sh
# platform: host-agnostic
#   usage: . "$(dirname "$0")/lib/harness.sh"; h_setup; ... h_assert_* ...  h_setup installs the EXIT trap; h_teardown removes $H and fails the test if any assert failed.
#          A test's last line is h_done: a test that exits 0 without reaching it died partway, and fails.
#          asserts must not run inside $(...) or a pipeline: their failure count would be lost.

H_FAILS=0
H_REPO="$(cd "$(dirname "$0")/.." && pwd)"
H_ORIG_HOME="${HOME-}"
H_ORIG_PATH="$PATH"

h_setup() {
  H_DONE=0
  trap h_teardown EXIT
  unset AGENT_COMMAND_SHIMS_BIN XDG_DATA_HOME CLAUDE_CODE_CDN CLAUDE_CONFIG_DIR DISABLE_AUTOUPDATER CC_SBIN CC_PYTHON CC_LSOF
  # platform: Mavericks has /usr/bin/python; Linux runners provide python3 instead.
  CC_PYTHON="$(command -v python3 || command -v python2.7 || command -v python)"
  export CC_PYTHON
  H="$(mktemp -d "${TMPDIR:-/tmp}/cc test.XXXXXX")"
  H="$(cd "$H" && pwd -P)"
  export H
  _h_mg="$H/root/usr/local/mavergreen"
  mkdir -p "$_h_mg" "$H/home" "$H/bin" "$H/cdn"
  cp -R "$H_REPO/tree" "$_h_mg/claude-code"
  _h_sh="$_h_mg/claude-code/share/claude-code"
  mkdir -p "$_h_sh"
  printf '# fake recipe\n' > "$_h_sh/recipe"
  shasum -a 256 "$_h_sh/recipe" | cut -d' ' -f1 > "$_h_sh/recipe-id"
  printf 'avxemu https://example.invalid/avxemu/releases\nfakert https://example.invalid/fakert/releases\n' > "$_h_sh/requires"
  mkdir -p "$_h_mg/avxemu/lib" "$_h_mg/fakert"
  : > "$_h_mg/avxemu/mavergreen.plist"
  : > "$_h_mg/avxemu/lib/libavxemu.dylib"
  : > "$_h_mg/fakert/mavergreen.plist"
  mkdir -p "$_h_mg/computer-use-macosx/bin"
  : > "$_h_mg/computer-use-macosx/mavergreen.plist"
  printf '#!/bin/sh\n' > "$_h_mg/computer-use-macosx/bin/computer-use-macosx"
  chmod +x "$_h_mg/computer-use-macosx/bin/computer-use-macosx"
  # spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md -- stand-ins for the installed Agent Command Shims, so no test needs the network; setsid logs each call to $H/setsid.calls
  _h_ac="$_h_mg/agent-command-shims"
  mkdir -p "$_h_ac/bin"
  : > "$_h_ac/mavergreen.plist"
  for _h_c in sed head; do
    printf '#!/bin/sh\nexec /usr/bin/%s "$@"\n' "$_h_c" > "$_h_ac/bin/$_h_c"
  done
  cat > "$_h_ac/bin/setsid" <<'SETSID'
#!/usr/bin/perl
use POSIX ();
if (defined $ENV{H} && open(my $l, '>>', "$ENV{H}/setsid.calls")) { print $l "@ARGV\n"; close $l }
if (@ARGV && $ARGV[0] eq '-f') {
  shift @ARGV;
  my $p = fork;
  defined $p or die "setsid: fork: $!\n";
  exit 0 if $p;
}
POSIX::setsid();
exec { $ARGV[0] } @ARGV or die "setsid: $ARGV[0]: $!\n";
SETSID
  chmod +x "$_h_ac/bin/sed" "$_h_ac/bin/head" "$_h_ac/bin/setsid"
  mkdir -p "$_h_ac/share/agent-command-shims"
  cp "$H_REPO/tests/lib/agent-command-shims-env.sh" "$_h_ac/share/agent-command-shims/env.sh"
  cat > "$H/bin/sysctl" <<'SYS'
#!/bin/sh
case "$*" in
  "-n machdep.cpu.features") printf '%s\n' "${H_CPU_FEATURES- FPU VME AVX1.0 SSE4.2 }" ;;
  "-n machdep.cpu.leaf7_features") printf '%s\n' "${H_LEAF7- SMEP AVX2 BMI2 }" ;;
  *) exit 1 ;;
esac
SYS
  chmod +x "$H/bin/sysctl"
  HOME="$H/home"
  PATH="$H/bin:$PATH"
  CLAUDE_CODE_CDN="file://$(printf %s "$H/cdn" | sed "s/%/%25/g; s/ /%20/g; s/#/%23/g; s/?/%3F/g")"
  CC_MANAGED_SETTINGS="$H/managed-settings.json"
  export HOME PATH CLAUDE_CODE_CDN CC_MANAGED_SETTINGS
}

h_done() { H_DONE=1; }

h_teardown() {
  _h_rc="${1:-$?}"
  [ -n "${H-}" ] && rm -rf "$H"
  HOME="$H_ORIG_HOME"
  PATH="$H_ORIG_PATH"
  export HOME PATH
  [ "$_h_rc" -eq 0 ] || exit "$_h_rc"
  # platform: bash 3.2, 10.9's /bin/sh, hands the EXIT trap a status of 0 when an unset variable under
  #           set -u kills the script, so only the missing h_done shows that the test died
  if [ "${H_DONE:-0}" -ne 1 ]; then
    echo "FAIL: the test exited before h_done, so it died partway (an unset variable, under set -u?)" >&2
    exit 1
  fi
  [ "${H_FAILS:-0}" -eq 0 ] || exit 1
}

h_cdn_publish() {
  _h_v="$1"
  _h_dir="$H/cdn/$_h_v/darwin-x64"
  mkdir -p "$_h_dir"
  {
    printf '#!/bin/sh\n'
    printf 'echo "fake-claude %s"\n' "$_h_v"
    cat <<'BODY'
for a in "$@"; do echo "arg:$a"; done
echo "env:JSC_numberOfGCMarkers=${JSC_numberOfGCMarkers-}"
echo "env:DISABLE_INSTALLATION_CHECKS=${DISABLE_INSTALLATION_CHECKS-}"
echo "env:USE_BUILTIN_RIPGREP=${USE_BUILTIN_RIPGREP-}"
echo "env:CLAUDE_ENV_FILE=${CLAUDE_ENV_FILE-}"
echo "env:MAVERGREEN_USER_CLAUDE_ENV_FILE${MAVERGREEN_USER_CLAUDE_ENV_FILE+=$MAVERGREEN_USER_CLAUDE_ENV_FILE}"
echo "env:AGENT_COMMAND_SHIMS_BIN${AGENT_COMMAND_SHIMS_BIN+=$AGENT_COMMAND_SHIMS_BIN}"
echo "env:PATH=${PATH-}"
BODY
    [ -z "${2-}" ] || printf '# %s\n' "$2"
  } > "$_h_dir/claude"
  chmod +x "$_h_dir/claude"
  _h_sum="$(shasum -a 256 "$_h_dir/claude" | cut -d' ' -f1)"
  _h_size="$(wc -c < "$_h_dir/claude" | tr -d ' ')"
  printf '{\n  "version": "%s",\n  "platforms": {\n    "darwin-arm64": {\n      "checksum": "%s",\n      "size": %s\n    },\n    "darwin-x64": {\n      "checksum": "%s",\n      "size": %s\n    }\n  }\n}\n' "$_h_v" "$(printf "arm64-%s" "$_h_v" | shasum -a 256 | cut -d" " -f1)" "$_h_size" "$_h_sum" "$_h_size" > "$H/cdn/$_h_v/manifest.json"
}

h_cdn_latest() { printf '%s\n' "$1" > "$H/cdn/latest"; }

h_fake_curl() {
  cat > "$H/bin/curl" <<'CURL'
#!/bin/sh
printf '%s\n' "$*" >> "$H/curl.log"
if [ -f "$H/curl-fails" ]; then
  IFS= read -r f < "$H/curl-fails"
  echo "${f#* }" >&2
  exit "${f%% *}"
fi
if [ -f "$H/curl-hang" ]; then
  o=""; prev=""
  for a in "$@"; do [ "$prev" != "-o" ] || o="$a"; prev="$a"; done
  if [ -n "$o" ]; then
    printf 'partial' > "$o"
    echo "$$" > "$H/curl.pid"
    exec sleep 30
  fi
fi
exec /usr/bin/curl "$@"
CURL
  chmod +x "$H/bin/curl"
  hash -r
}

h_curl_fails() { h_fake_curl; printf '%s %s\n' "$1" "$2" > "$H/curl-fails"; }
h_offline() { h_curl_fails 7 "curl: (7) Failed to connect to downloads.claude.ai port 443: Connection refused"; }
h_online() { rm -f "$H/curl-fails"; }

h_fake_drydock() {
  _h_bin="$H/root/usr/local/mavergreen/claude-code/libexec"
  mkdir -p "$_h_bin"
  cat > "$_h_bin/drydock-macho-rewrite" <<'DD'
#!/bin/sh
in="$1"; out="$2"
echo "$in" >> "$H/drydock.log"
echo "$out" >> "$H/drydock-out.log"
echo "fake drydock: progress on stdout"
echo "fake drydock: detail on stderr" >&2
if [ -f "$H/drydock-barrier" ]; then
  n=0
  while [ "$(wc -l < "$H/drydock.log" | tr -d ' ')" -lt 2 ] && [ "$n" -lt 10 ]; do sleep 1; n=$((n+1)); done
fi
[ ! -f "$H/drydock-slow" ] || sleep "$(cat "$H/drydock-slow")"
if [ -f "$H/drydock-refuses" ] && grep -qx "$(basename "$in")" "$H/drydock-refuses"; then
  echo "fake drydock: refusing $(basename "$in")" >&2
  exit 3
fi
recipe="$(mktemp "${TMPDIR:-/tmp}/recipe.XXXXXX")"
cat > "$recipe"
cp "$recipe" "$H/drydock-recipe"
cp "$in" "$out"
printf '# patched-by-fake %s\n' "$(shasum -a 256 "$recipe" | cut -d' ' -f1)" >> "$out"
if [ -f "$H/drydock-breaks" ] && grep -qx "$(basename "$in")" "$H/drydock-breaks"; then
  printf 'echo "fake: cannot start" >&2\nexit 127\n' >> "$out"
fi
rm -f "$recipe"
DD
  chmod +x "$_h_bin/drydock-macho-rewrite"
}

h_assert_eq() {
  if [ "$1" != "$2" ]; then
    echo "FAIL: $3" >&2
    echo "  expected: $1" >&2
    echo "  actual:   $2" >&2
    H_FAILS=$((H_FAILS+1))
  fi
}

h_assert_contains() {
  case "$1" in
    *"$2"*) ;;
    *) echo "FAIL: $3" >&2; echo "  missing: $2" >&2; echo "  in: $1" >&2; H_FAILS=$((H_FAILS+1)) ;;
  esac
}

h_assert_ok() {
  "$@" || { echo "FAIL: expected success: $*" >&2; H_FAILS=$((H_FAILS+1)); }
}

h_assert_fails() {
  if "$@"; then echo "FAIL: expected failure: $*" >&2; H_FAILS=$((H_FAILS+1)); fi
}

h_assert_absent() {
  if [ -e "$1" ] || [ -L "$1" ]; then echo "FAIL: $2" >&2; echo "  present: $1" >&2; H_FAILS=$((H_FAILS+1)); fi
}
