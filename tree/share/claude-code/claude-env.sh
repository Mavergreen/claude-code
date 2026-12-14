#!/bin/sh
# platform: macOS-only -- sourced through CLAUDE_ENV_FILE before every Bash-tool command, by zsh 5.0.2 or bash 3.2 on Mac OS X 10.9

# spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md -- the shims are the tree's deps/agent-command-shims/bin if it bundles them, else the installed agent-command-shims beside the tree
__cc_t="${CLAUDE_ENV_FILE%/share/claude-code/claude-env.sh}"
if [ -d "$__cc_t/deps/agent-command-shims" ]; then __cc_bin="$__cc_t/deps/agent-command-shims/bin"; else __cc_bin="${__cc_t%/*}/agent-command-shims/bin"; fi
# spec: tests/claude-env-test.sh -- zsh's path_helper moves an inherited shims entry behind /usr/bin, so every copy goes and one goes first; string surgery, since SH_WORD_SPLIT is not on yet
__cc_p=":${PATH-}:"
while :; do
  case "$__cc_p" in
    *":$__cc_bin:"*) __cc_p=${__cc_p%%":$__cc_bin:"*}:${__cc_p#*":$__cc_bin:"} ;;
    *) break ;;
  esac
done
__cc_p=${__cc_p#:}
__cc_p=${__cc_p%:}
PATH="$__cc_bin${__cc_p:+:$__cc_p}"; export PATH
unset __cc_bin __cc_t __cc_p

unalias cd pushd 2>/dev/null || :
__cc_cd_guard() {
  local __cc_cmd=$1; shift
  while [ "$#" -gt 0 ]; do
    case $1 in
      --) shift; break ;;
      -[LPeqs]*) shift ;;
      *) break ;;
    esac
  done
  if [ "$#" -eq 0 ] || [ -z "$1" ]; then
    local __cc_where="\$HOME"
    [ "$__cc_cmd" != pushd ] || __cc_where="the stack's previous directory, or to \$HOME"
    echo "claude-env: refusing '$__cc_cmd' with no directory or an empty one -- an unset or empty variable would send the rest of this command to $__cc_where (write '$__cc_cmd ~' to go home on purpose)" >&2
    exit 1
  fi
}
cd() { __cc_cd_guard cd "$@"; builtin cd "$@"; }
pushd() { __cc_cd_guard pushd "$@"; builtin pushd "$@"; }

if [ -n "${ZSH_VERSION-}" ]; then setopt SH_WORD_SPLIT NO_NOMATCH KSH_TYPESET; fi

if [ -z "${__cc_chaining-}" ] && [ -n "${MAVERGREEN_USER_CLAUDE_ENV_FILE-}" ] && [ -f "$MAVERGREEN_USER_CLAUDE_ENV_FILE" ] && [ -r "$MAVERGREEN_USER_CLAUDE_ENV_FILE" ]; then
  __cc_chaining=1
  . "$MAVERGREEN_USER_CLAUDE_ENV_FILE"
  unset __cc_chaining
fi
