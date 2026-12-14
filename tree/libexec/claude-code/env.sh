#!/bin/sh
# platform: macOS-only -- the environment Claude Code needs on Mac OS X 10.9

cc_setup_env() {
  JSC_numberOfGCMarkers=1
  DISABLE_INSTALLATION_CHECKS=1
  export JSC_numberOfGCMarkers DISABLE_INSTALLATION_CHECKS
  # platform: claude update warns ~/.local/bin is not in PATH unless an entry is spelled as HOME spells
  #           it; through a symlinked HOME (/tmp vs /private/tmp) the physical spelling does not count
  _cc_lb="$HOME/.local/bin"
  # spec: tests/launcher-test.sh -- the installed archive's own paths go through current, so a session outlives an update
  _cc_tr="$(cc_tree_ref)"
  _cc_cb="$_cc_tr/libexec/claude-code/claude-bin"
  _cc_have=0
  _cc_rest=""
  _cc_oifs="$IFS"
  case "$-" in *f*) _cc_nf=1 ;; *) _cc_nf=0; set -f ;; esac
  IFS=:
  for _cc_pe in $PATH; do
    [ "$_cc_pe" != "$_cc_lb" ] || _cc_have=1
    [ "$_cc_pe" = "$_cc_cb" ] || _cc_rest="${_cc_rest:+$_cc_rest:}$_cc_pe"
  done
  IFS="$_cc_oifs"
  [ "$_cc_nf" -eq 1 ] || set +f
  [ "$_cc_have" -eq 1 ] || _cc_rest="${_cc_rest:+$_cc_rest:}$_cc_lb"
  PATH="$_cc_cb:$_cc_rest"
  export PATH
  # spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md "Addendum" -- each agent's launcher exports where the shims are, for the env file and for nested tools
  AGENT_COMMAND_SHIMS_BIN="$(cc_shims_bin)"
  export AGENT_COMMAND_SHIMS_BIN
  _cc_ours="$_cc_tr/share/claude-code/claude-env.sh"
  if [ -f "$_cc_ours" ] && [ -r "$_cc_ours" ]; then
    _cc_uf="${CLAUDE_ENV_FILE-}"
    case "$_cc_uf" in
      */share/claude-code/claude-env.sh) [ ! -f "${_cc_uf%/share/claude-code/claude-env.sh}/libexec/claude-code/lib.sh" ] || _cc_uf="" ;;
    esac
    case "$_cc_uf" in
      '') ;;
      /*) MAVERGREEN_USER_CLAUDE_ENV_FILE="$_cc_uf"; export MAVERGREEN_USER_CLAUDE_ENV_FILE ;;
      *) MAVERGREEN_USER_CLAUDE_ENV_FILE="$PWD/$_cc_uf"; export MAVERGREEN_USER_CLAUDE_ENV_FILE ;;
    esac
    CLAUDE_ENV_FILE="$_cc_ours"
    export CLAUDE_ENV_FILE
  fi
  return 0
}
