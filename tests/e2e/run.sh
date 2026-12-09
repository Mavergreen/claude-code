#!/bin/sh
# platform: macOS-only -- drives an installed claude-code on Mac OS X 10.9
#   usage: sh tests/e2e/run.sh   (exit 77 unless 10.9 with the product installed; checks 5-6 also need CC_E2E_REAL_ACCOUNT=1;
#          CC_E2E_CHECKS="1 7" runs only those checks;
#          CC_E2E_FORM=pkg (the default) drives the pkg's launcher by its absolute path under /usr/local/mavergreen;
#          CC_E2E_FORM=standalone drives ~/.local/bin/claude, as install.sh with no argument links it)

MG=/usr/local/mavergreen
FORM="${CC_E2E_FORM:-pkg}"
case "$FORM" in
  pkg)
    CLAUDE="$MG/claude-code/bin/claude"
    LIBX="$MG/claude-code/libexec/claude-code"
    ;;
  standalone)
    # spec: packaging/install.sh install_standalone -- the archive lives under $XDG_DATA_HOME or ~/.local/share, current points at it
    case "${XDG_DATA_HOME-}" in
      /*) SA_SHARE="$XDG_DATA_HOME/claude-code" ;;
      *) SA_SHARE="$HOME/.local/share/claude-code" ;;
    esac
    CLAUDE="$HOME/.local/bin/claude"
    LIBX="$SA_SHARE/current/libexec/claude-code"
    ;;
  *) echo "FAIL: CC_E2E_FORM is '$FORM', not pkg or standalone"; exit 1 ;;
esac
TTIDLE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/ttidle.py"
FAILS=0
HOMES=""
OLDER="${CC_E2E_OLDER_VERSION:-2.1.285}"

case "$(sw_vers -productVersion 2>/dev/null)" in
  10.9|10.9.*) ;;
  *) echo "SKIP: not Mac OS X 10.9"; exit 77 ;;
esac
if [ "$FORM" = standalone ]; then
  [ -d "$SA_SHARE/current/deps" ] && [ -x "$CLAUDE" ] || { echo "SKIP: the claude-code archive is not installed"; exit 77; }
else
  [ -f "$MG/claude-code/mavergreen.plist" ] || { echo "SKIP: claude-code is not installed"; exit 77; }
fi

REAL_HOME="$HOME"
[ "${CC_E2E_REAL_ACCOUNT-}" = 1 ] && echo "WARNING: CC_E2E_REAL_ACCOUNT=1 takes over the real account's Claude Code from Mavericks Forever"

cleanup() {
  for _h in $HOMES; do
    case "$_h" in
      */cc-e2e.?*) rm -rf "$_h" ;;
    esac
  done
}
trap cleanup EXIT
trap 'exit 1' INT TERM

new_home() {
  NEWHOME="$(mktemp -d "${TMPDIR:-/tmp}/cc-e2e.XXXXXX")" || return 1
  HOMES="$HOMES $NEWHOME"
}

ccrun() {
  _crh="$1"; _crs="$2"; shift 2
  for _crv in http_proxy https_proxy ALL_PROXY no_proxy SSL_CERT_FILE; do
    eval "_crset=\${$_crv+x}"
    if [ -n "$_crset" ]; then
      eval "_crval=\$$_crv"
      set -- "$_crv=$_crval" "$@"
    fi
  done
  to "$_crs" env -i HOME="$_crh" PATH=/usr/bin:/bin:/usr/sbin:/sbin TMPDIR="${TMPDIR:-/tmp}" "$@"
}

# platform: Claude Code catches SIGALRM to run its exit handlers, so a bare alarm cannot end a
#           claude that hangs; the command runs in its own process group, all of which is killed
to() {
  _secs="$1"; shift
  /usr/bin/perl -e '
    my $s = shift;
    my $pid = fork;
    defined $pid or die "fork: $!\n";
    if (!$pid) { setpgrp(0, 0); exec @ARGV or die "exec $ARGV[0]: $!\n"; }
    my $end = sub { kill "TERM", -$pid; sleep 5; kill "KILL", -$pid; waitpid($pid, 0); exit $_[0] };
    $SIG{ALRM} = sub {
      print STDERR "to: the ${s}s limit ran out on process group $pid; this user\x27s processes:\n",
        `/bin/ps -x -o pid,ppid,pgid,stat,etime,command`;
      $end->(124);
    };
    $SIG{$_} = sub { $end->(130) } for qw(INT TERM HUP);
    alarm $s;
    waitpid($pid, 0);
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$_secs" "$@"
}

pass() { echo "PASS $1 $2"; }
fail() { echo "FAIL $1 $2: $3"; FAILS=$((FAILS+1)); }
skip() { echo "SKIP $1 $2: $3"; }

has_version() {
  _hv=" $(printf '%s' "$1" | tr -s '[:space:]' ' ') "
  case "$_hv" in
    *" $2 "*|*" v$2 "*|*"($2 "*|*"($2)"*|*" $2)"*) return 0 ;;
  esac
  return 1
}

cdn_latest() {
  curl -fsSL "https://downloads.claude.ai/claude-code-releases/latest" 2>/dev/null | tr -d '[:space:]'
}

cache_listing() {
  find "$1/.local/share/claude-code/cache" -exec stat -f '%N %m' {} + 2>/dev/null
}

check1() {
  _n=1; _name="fresh bootstrap"
  new_home || { fail $_n "$_name" "no throwaway HOME"; return; }
  _h="$NEWHOME"
  _want="$(cdn_latest)"
  [ -n "$_want" ] || { fail $_n "$_name" "could not read the CDN's latest"; return; }
  _out="$(ccrun "$_h" 600 "$CLAUDE" --version 2>&1)"
  has_version "$_out" "$_want" || { fail $_n "$_name" "--version printed '$_out', wanted $_want"; return; }
  _t="$(readlink "$_h/.local/bin/claude" 2>/dev/null)"
  if [ "$FORM" = standalone ]; then
    # spec: tree/libexec/claude-code/takeover.sh cc_claim_link -- an archive run where current does not name it, as in a throwaway HOME, leaves the link alone
    [ -z "$_t" ] && [ ! -e "$_h/.local/bin/claude" ] || { fail $_n "$_name" "a trial run claimed ~/.local/bin/claude -> '$_t'"; return; }
  else
    [ "$_t" = "$MG/bin/claude" ] || { fail $_n "$_name" "~/.local/bin/claude -> '$_t', wanted $MG/bin/claude"; return; }
  fi
  pass $_n "$_name"
}

check2() {
  _n=2; _name="second run patches nothing new"
  new_home || { fail $_n "$_name" "no throwaway HOME"; return; }
  _h="$NEWHOME"
  ccrun "$_h" 600 "$CLAUDE" --version >/dev/null 2>&1
  _l1="$(cache_listing "$_h")"
  [ -n "$_l1" ] || { fail $_n "$_name" "no cache after the first run"; return; }
  sleep 2
  ccrun "$_h" 600 "$CLAUDE" --version >/dev/null 2>&1
  _l2="$(cache_listing "$_h")"
  [ "$_l1" = "$_l2" ] || { fail $_n "$_name" "the cache changed on the second run"; return; }
  pass $_n "$_name"
}

update_ok() {
  _uo="$(ccrun "$1" 900 env PATH="$2" "$CLAUDE" update 2>&1)"
  _urc=$?
  UPDATE_OUT="$_uo"
  [ "$_urc" -eq 0 ] || { UPDATE_WHY="exit $_urc: $_uo"; return 1; }
  case "$_uo" in
    *"is not in your PATH"*) UPDATE_WHY="warned: $_uo"; return 1 ;;
  esac
  case "$(printf '%s' "$_uo" | tr 'A-Z' 'a-z')" in
    *"up to date"*|*"up-to-date"*|*updated*) return 0 ;;
  esac
  UPDATE_WHY="no up-to-date or updated message: '$_uo'"
  return 1
}

check3() {
  _n=3; _name="update prints no PATH warning"
  new_home || { fail $_n "$_name" "no throwaway HOME"; return; }
  _h="$NEWHOME"
  update_ok "$_h" "/usr/bin:/bin:/usr/sbin:/sbin" || { fail $_n "$_name" "without ~/.local/bin in PATH, $UPDATE_WHY"; return; }
  update_ok "$_h" "$_h/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin" || { fail $_n "$_name" "with ~/.local/bin in PATH, $UPDATE_WHY"; return; }
  pass $_n "$_name"
}

check4() {
  _n=4; _name="DISABLE_AUTOUPDATER runs current"
  new_home || { fail $_n "$_name" "no throwaway HOME"; return; }
  _h="$NEWHOME"
  _latest="$(ccrun "$_h" 600 "$CLAUDE" --version 2>&1)"
  has_version "$_latest" "$OLDER" && { fail $_n "$_name" "latest is $OLDER; set CC_E2E_OLDER_VERSION to an older release"; return; }
  ccrun "$_h" 600 sh -c '. "$1/lib.sh"; . "$1/fetch.sh"; cc_init "$2"; cc_fetch "$3"' \
    sh "$LIBX" "$CLAUDE" "$OLDER" >/dev/null 2>&1
  [ -x "$_h/.local/share/claude/versions/$OLDER" ] || { fail $_n "$_name" "could not install $OLDER into the throwaway HOME"; return; }
  printf '%s\n' "$OLDER" > "$_h/.local/share/claude-code/state/current"
  _out="$(ccrun "$_h" 600 env DISABLE_AUTOUPDATER=1 "$CLAUDE" --version 2>&1)"
  has_version "$_out" "$OLDER" && pass $_n "$_name" || fail $_n "$_name" "--version printed '$_out', wanted $OLDER (current)"
}

real_account() {
  [ "${CC_E2E_REAL_ACCOUNT-}" = 1 ] || { skip $1 "$2" "set CC_E2E_REAL_ACCOUNT=1 to run against the current user's real account"; return 1; }
  return 0
}

check5() {
  _n=5; _name="claude -p reaches the API, which rejects a deliberately invalid key"
  real_account $_n "$_name" || return
  new_home || { fail $_n "$_name" "no temp dir"; return; }
  _d="$NEWHOME"
  # platform: stdout is claude -p's answer; stderr carries the launcher's notes, such as a first download
  _out="$(to 300 env HOME="$REAL_HOME" ANTHROPIC_API_KEY=sk-ant-api03-mavergreen-e2e-deliberately-invalid \
    "$CLAUDE" -p 'reply with OK' --debug-file "$_d/debug.log" 2>"$_d/stderr")"
  _rc=$?
  if [ "$_rc" -ne 0 ] && grep -q '"type":"authentication_error"' "$_d/debug.log" 2>/dev/null \
     && grep -q '"request_id":"req_' "$_d/debug.log" 2>/dev/null; then
    pass $_n "$_name"
    return
  fi
  fail $_n "$_name" "exit $_rc, printed '$_out', stderr '$(cat "$_d/stderr")'"
  echo "--- its debug log (last 40 lines)"
  tail -n 40 "$_d/debug.log" 2>&1
}

check6() {
  _n=6; _name="computer-use-macosx connects"
  real_account $_n "$_name" || return
  # platform: claude mcp list never shows servers given by --mcp-config, as the launcher gives this one;
  #           a session's init event lists every server it connected, with its status
  new_home || { fail $_n "$_name" "no temp dir"; return; }
  _d="$NEWHOME"
  _out="$(to 300 env HOME="$REAL_HOME" "$CLAUDE" -p 'reply with OK' --output-format stream-json --verbose \
    --debug-file "$_d/debug.log" 2>"$_d/stderr")"
  _rc=$?
  _st="$(printf '%s\n' "$_out" | /usr/bin/perl -MJSON::PP -ne '
    my $j = eval { decode_json($_) } or next;
    next unless ($j->{type} // "") eq "system" && ($j->{subtype} // "") eq "init";
    print "$_->{status}\n" for grep { $_->{name} eq "computer-use-macosx" } @{$j->{mcp_servers} || []};')"
  [ "$_st" = connected ] && { pass $_n "$_name"; return; }
  fail $_n "$_name" "the session's init event says '${_st:-nothing}' for computer-use-macosx (exit $_rc)"
  echo "--- the session's stdout (first 5 lines, cut)"
  printf '%s\n' "$_out" | head -n 5 | cut -c1-300
  echo "--- its stderr, with the time limit's process list (last 60 lines)"
  tail -n 60 "$_d/stderr"
  echo "--- its debug log (last 60 lines)"
  tail -n 60 "$_d/debug.log" 2>&1
  echo "--- the server's own log (last 40 lines)"
  tail -n 40 "$REAL_HOME/.cache/claude-mavericks/cu.log" 2>&1
  echo "--- Claude Code's newest log of the server (last 40 lines)"
  _ml="$(ls -t "$REAL_HOME"/Library/Caches/claude-cli-nodejs/*/mcp-logs-computer-use-macosx/* 2>/dev/null | head -n 1)"
  [ -n "$_ml" ] && tail -n 40 "$_ml" || echo "(none)"
}

check7() {
  _n=7; _name="spin canary: idles with wide characters on screen"
  new_home || { fail $_n "$_name" "no throwaway HOME"; return; }
  _h="$(cd "$NEWHOME" && pwd -P)" || { fail $_n "$_name" "could not resolve the throwaway HOME"; return; }
  _py=/usr/bin/python; [ -x "$_py" ] || _py=python3
  ccrun "$_h" 900 "$CLAUDE" --version >/dev/null 2>&1 || { fail $_n "$_name" "claude --version failed, so there is nothing to watch"; return; }
  _p="$_h/wide project"
  mkdir -p "$_p/.claude/skills/wide" || { fail $_n "$_name" "could not make the project"; return; }
  _wide='Wide characters — em dashes – en dashes … 日本語のテキスト 한국어 中文 🙂🚀 e\xcc\x81 «»'
  printf "# Canary\n\n$_wide\n\n- $_wide\n- $_wide\n" > "$_p/CLAUDE.md"
  printf -- "---\nname: wide\ndescription: $_wide — a skill whose text is wide\n---\n\n$_wide\n" > "$_p/.claude/skills/wide/SKILL.md"
  "$_py" -c '
import json, sys
home, project, key = sys.argv[1], sys.argv[2], sys.argv[3]
c = {"hasCompletedOnboarding": True, "theme": "dark",
     "projects": {project: {"hasTrustDialogAccepted": True, "projectOnboardingSeenCount": 9}}}
if key:
    c["customApiKeyResponses"] = {"approved": [key[-20:]], "rejected": []}
open(home + "/.claude.json", "w").write(json.dumps(c))
' "$_h" "$_p" "${ANTHROPIC_API_KEY-}" || { fail $_n "$_name" "could not seed .claude.json"; return; }
  set --
  [ -z "${ANTHROPIC_API_KEY-}" ] || set -- "ANTHROPIC_API_KEY=$ANTHROPIC_API_KEY"
  _r="$(cd "$_p" && ccrun "$_h" 300 "$@" DISABLE_AUTOUPDATER=1 TTIDLE_LOG="$_h/screen.log" "$_py" "$TTIDLE" 180 "$CLAUDE" 2>&1 | tail -n 1)"
  case "$_r" in
    TTIDLE=none*) fail $_n "$_name" "it never went idle -- the spin is back? ($_r)"; return ;;
    TTIDLE=[0-9]*) ;;
    *) fail $_n "$_name" "inconclusive: $_r"; return ;;
  esac
  LC_ALL=C perl -0ne 'exit(m{~/wide(?:\e\[\d*[CG]| )+project} ? 0 : 1)' "$_h/screen.log" 2>/dev/null \
    || { fail $_n "$_name" "it idled, but its screen never showed the REPL's header, ~/wide project, so it may have idled at a dialog before reading the wide text ($_r)"; return; }
  pass $_n "$_name ($_r)"
}

check8() {
  _n=8; _name="built-in ugrep survives worker threads"
  new_home || { fail $_n "$_name" "no throwaway HOME"; return; }
  _h="$NEWHOME"
  ccrun "$_h" 600 "$CLAUDE" --version >/dev/null 2>&1 || { fail $_n "$_name" "claude --version failed, so nothing is patched"; return; }
  _bin="$(ls -t "$_h"/.local/share/claude-code/cache/*/claude 2>/dev/null | head -n 1)"
  [ -n "$_bin" ] || { fail $_n "$_name" "no patched binary in the cache"; return; }
  _d="$_h/grepme"
  mkdir -p "$_d" || { fail $_n "$_name" "could not make the tree"; return; }
  for _i in 1 2 3 4 5 6 7 8; do echo "x $_i" > "$_d/f$_i"; done
  _out="$(cd "$_d" && to 120 /usr/bin/perl -e 'exec {$ARGV[0]} @ARGV[1..$#ARGV] or exit 127' "$_bin" ugrep -J4 -r x . 2>&1)"
  _rc=$?
  [ "$_rc" -eq 0 ] || { fail $_n "$_name" "ugrep -J4 exited $_rc (132 with 'pointer being freed was not allocated' is libcxx22 freeing what the binary's operator new allocated: is the recipe's weak-def announce line gone?): $(printf '%s' "$_out" | head -n 3)"; return; }
  [ "$(printf '%s\n' "$_out" | grep -c '^\(\./\)\{0,1\}f[1-8]:x [1-8]$')" -eq 8 ] || { fail $_n "$_name" "ugrep -J4 exited 0 but did not print all eight matches: $_out"; return; }
  pass $_n "$_name"
}

# spec: tree/libexec/claude-code/takeover.sh cc_claim_link -- whichever launcher ran last owns the real account's link, so after
#       this form's launcher has run there, the link must lead to it and not to the other form's
check9() {
  _n=9; _name="the real account's link leads to this form's launcher"
  real_account $_n "$_name" || return
  to 600 env HOME="$REAL_HOME" "$CLAUDE" --version >/dev/null 2>&1 || { fail $_n "$_name" "claude --version failed"; return; }
  _t="$(readlink "$REAL_HOME/.local/bin/claude" 2>/dev/null)"
  if [ "$FORM" = standalone ]; then _want="$SA_SHARE/current/bin/claude"; else _want="$MG/bin/claude"; fi
  [ "$_t" = "$_want" ] || { fail $_n "$_name" "~/.local/bin/claude -> '$_t', wanted $_want"; return; }
  pass $_n "$_name ($FORM)"
}

for _c in ${CC_E2E_CHECKS:-1 2 3 4 5 6 7 8 9}; do
  case "$_c" in
    [1-9]) "check$_c" ;;
    *) fail 0 "CC_E2E_CHECKS" "no check $_c" ;;
  esac
  [ "$HOME" = "$REAL_HOME" ] || { fail 0 environment "HOME leaked: $HOME"; HOME="$REAL_HOME"; }
done

[ "$FAILS" -eq 0 ] || exit 1
exit 0
