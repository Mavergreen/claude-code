#!/bin/sh
# platform: macOS-only -- package postinstall runs on Mac OS X 10.9
_cc_var="$ROOT/usr/local/mavergreen/var/claude-code"
_cc_log="$_cc_var/removed-mavericks-forever"
_cc_inside() {
  _cc_top="$(CDPATH= cd -P "$ROOT/" 2>/dev/null && pwd -P)" || return 1
  _cc_dir="$(CDPATH= cd -P "$1" 2>/dev/null && pwd -P)" || return 1
  case "${_cc_dir%/}/" in "${_cc_top%/}/"*) return 0 ;; *) return 1 ;; esac
}
_cc_existing() {
  _cc_e="$1"
  while [ -n "$_cc_e" ] && [ ! -d "$_cc_e" ]; do _cc_e="${_cc_e%/*}"; done
  printf '%s\n' "${_cc_e:-/}"
}
if [ -L "$ROOT/usr/local/mavergreen/var" ] || [ -L "$_cc_var" ] || [ -L "$_cc_log" ]; then
  echo "claude-code: $_cc_var is or passes through a symbolic link; leaving Mavericks Forever's files in place" >&2
elif ! _cc_inside "$ROOT/usr/local/bin"; then
  echo "claude-code: $ROOT/usr/local/bin does not resolve inside $ROOT/; leaving Mavericks Forever's files in place" >&2
elif ! _cc_inside "$(_cc_existing "$_cc_var")"; then
  echo "claude-code: $_cc_var does not resolve inside $ROOT/; leaving Mavericks Forever's files in place" >&2
elif mkdir -p "$_cc_var" && _cc_inside "$_cc_var"; then
  (
    if CDPATH= cd -P "$ROOT/usr/local/bin"; then
      if [ -f ./claude ] && [ ! -L ./claude ] && grep -q '^MF_GEN=' ./claude; then
        # spec: tests/hooks-test.sh -- replace the log so writing it cannot truncate another hard link.
        if { [ ! -e "$_cc_log" ] || [ -f "$_cc_log" ]; } &&
           _cc_tmp="$(mktemp "$_cc_var/.removed.XXXXXX")"; then
          if ! { printf '# %s %s\n/usr/local/bin/claude\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$$" > "$_cc_tmp" &&
                 chmod 644 "$_cc_tmp" && rm -f ./claude && mv -f "$_cc_tmp" "$_cc_log"; }; then
            rm -f "$_cc_tmp"
            echo "claude-code: could not complete or record removal of the Mavericks Forever launcher" >&2
          fi
        else
          echo "claude-code: cannot prepare $_cc_log; leaving the Mavericks Forever launcher in place" >&2
        fi
      fi
    fi
  )
else
  echo "claude-code: could not create $_cc_var; leaving Mavericks Forever's files in place" >&2
fi
true
