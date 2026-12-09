#!/bin/sh
# platform: macOS-only -- the launcher exists to run Claude Code on Mac OS X 10.9

cc_take() {
  _cc_rmf=-f
  if [ -d "$1" ] && [ ! -L "$1" ]; then _cc_rmf=-rf; fi
  if rm "$_cc_rmf" "$1" 2>/dev/null; then
    _cc_gone="${_cc_gone}${_cc_gone:+
}$1"
  else
    _cc_stuck="${_cc_stuck}${_cc_stuck:+
}$1"
  fi
}

cc_takeover() {
  _cc_sys="$CC_MG/var/claude-code/removed-mavericks-forever"
  _cc_dg=none
  if [ -s "$_cc_sys" ] && [ -r "$_cc_sys" ]; then _cc_dg="$(cc_sha256 "$_cc_sys")"; fi
  if [ -f "$CC_STATE/took-over" ]; then
    _cc_was=""
    IFS= read -r _cc_was < "$CC_STATE/took-over" || :
    [ "$_cc_was" = "$_cc_dg" ] && return 0
  fi
  _cc_gone=""
  _cc_stuck=""
  _cc_data="$(cc_data_home)/claude"
  for _cc_p in "$HOME/.local/share/claude-mavericks" "$HOME/.cache/claude-mavericks"; do
    if [ -e "$_cc_p" ] || [ -L "$_cc_p" ]; then
      cc_take "$_cc_p"
    fi
  done
  for _cc_dir in "$_cc_data" "$_cc_data/versions"; do
    for _cc_n in S.dylib I.dylib c++.1.dylib; do
      if [ -L "$_cc_dir/$_cc_n" ]; then
        cc_take "$_cc_dir/$_cc_n"
      fi
    done
    for _cc_p in "$_cc_dir"/*.mf-tmp.*; do
      if [ -e "$_cc_p" ] || [ -L "$_cc_p" ]; then
        cc_take "$_cc_p"
      fi
    done
  done
  _cc_st="$_cc_dg $_cc_stuck"
  if [ -n "$_cc_stuck" ] && [ -z "$_cc_gone" ] && [ "$(cat "$CC_STATE/stuck-takeover" 2>/dev/null)" = "$_cc_st" ]; then
    :
  elif [ -n "$_cc_gone" ] || [ -s "$_cc_sys" ]; then
    cc_note "removed what Mavericks Forever left behind:"
    if [ -n "$_cc_gone" ]; then
      printf '%s\n' "$_cc_gone" | while IFS= read -r _cc_p; do
        case "$_cc_p" in
          "$HOME"/*) _cc_p="~${_cc_p#"$HOME"}" ;;
        esac
        cc_note "  $_cc_p"
      done
    fi
    if [ -s "$_cc_sys" ]; then
      while IFS= read -r _cc_p || [ -n "$_cc_p" ]; do
        case "$_cc_p" in '#'*) continue ;; esac
        cc_note "  $_cc_p"
      done < "$_cc_sys"
    fi
    if [ "$(cc_flavour)" = standalone ]; then
      _cc_sw="$(cc_data_home)/claude-code"
      case "$_cc_sw" in
        "$HOME/.local/share/claude-code") _cc_sw="~/.local/share/claude-code" ;;
        *) _cc_sw="'$(printf '%s' "$_cc_sw" | sed "s/'/'\\\\''/g")'" ;;
      esac
      cc_note "To go back to Mavericks Forever, uninstall the standalone Claude Code first (rm -rf $_cc_sw), then rerun https://mavericksforever.com/claude/install.sh"
    else
      cc_note "To go back to Mavericks Forever, uninstall Claude Code for Mavericks first (sudo mavergreen uninstall claude-code), then rerun https://mavericksforever.com/claude/install.sh"
    fi
  fi
  if [ -z "$_cc_stuck" ]; then
    # spec: tests/takeover-test.sh -- the pkg and the archive share this record; the archive has no removal record and must not erase the pkg's digest
    _cc_was=""
    if [ "$_cc_dg" = none ] && [ -f "$CC_STATE/took-over" ]; then IFS= read -r _cc_was < "$CC_STATE/took-over" || :; fi
    if [ -z "$_cc_was" ] || [ "$_cc_was" = none ]; then
      { mkdir -p "$CC_STATE" && printf '%s\n' "$_cc_dg" > "$CC_STATE/took-over"; } || true
    fi
    rm -f "$CC_STATE/stuck-takeover"
  else
    { mkdir -p "$CC_STATE" && printf '%s\n' "$_cc_st" > "$CC_STATE/stuck-takeover"; } 2>/dev/null || :
  fi
  return 0
}

cc_claim_link() {
  # spec: tests/launcher-test.sh -- the pkg's link is /usr/local/mavergreen/bin/claude; an installed archive's goes through current,
  #       so it survives updates; an archive run from anywhere else (a trial) leaves the link alone
  if [ "$(cc_flavour)" = standalone ]; then
    _cc_want="$(cc_tree_ref)"
    [ "$_cc_want" = "$CC_TREE" ] && return 0
    _cc_want="$_cc_want/bin/claude"
  else
    _cc_want="$CC_MG/bin/claude"
  fi
  if [ -L "$CC_LINK" ]; then
    _cc_a="$(cc_resolve "$CC_LINK" 2>/dev/null)" || _cc_a=""
    _cc_b="$(cc_resolve "$_cc_want")" || _cc_b=""
    if [ -n "$_cc_a" ] && [ "$_cc_a" = "$_cc_b" ]; then
      return 0
    fi
    _cc_cur="$(cc_data_home)/claude-code/current/bin/claude"
    case "$(readlink "$CC_LINK")" in
      # spec: tests/launcher-test.sh -- the pkg's link and an installed archive's are each ours to replace, the last to run winning; any other link is foreign
      */claude/versions/*|/usr/local/mavergreen/bin/claude) ;;
      "$_cc_cur") ;;
      *) cc_foreign_link; return 0 ;;
    esac
  elif [ -e "$CC_LINK" ]; then
    cc_foreign_link
    return 0
  fi
  mkdir -p "$(dirname "$CC_LINK")"
  _cc_tmp="$(mktemp -u "$(dirname "$CC_LINK")/.claude-link.XXXXXX")"
  ln -s "$_cc_want" "$_cc_tmp"
  if ! perl -e 'rename($ARGV[0],$ARGV[1]) or die "$!\n"' "$_cc_tmp" "$CC_LINK"; then
    rm -f "$_cc_tmp"
    return 1
  fi
}

cc_foreign_link() {
  [ -f "$CC_STATE/foreign-link" ] && return 0
  cc_note "$CC_LINK is not this launcher's and is left alone"
  mkdir -p "$CC_STATE"
  : > "$CC_STATE/foreign-link"
}
