#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
R="$H_REPO/README.md"

section() { sed -n "/^## $1\$/,/^## /p" "$R"; }
ALL="$(cat "$R")"
h_assert_contains "$ALL" "Wowfunhappy" "README credits Wowfunhappy"

USE="$(section "How to use")"
CURL='curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh'
h_assert_contains "$USE" "$CURL" "How to use gives the one-command install"
h_assert_contains "$USE" 'export PATH="$HOME/.local/bin:$PATH"' "How to use puts the standalone launcher first"
h_assert_contains "$USE" 'MAVERGREEN_RELEASES="file://$HOME/Downloads"' "How to use gives a local release source"
h_assert_contains "$USE" "AVX" "How to use names the CPU requirement"

UNINSTALL="$(section "Uninstall")"
h_assert_contains "$UNINSTALL" '[ "$(readlink ~/.local/bin/claude)" = "$share/current/bin/claude" ] && rm -f ~/.local/bin/claude' "Uninstall removes only the standalone link"
h_assert_contains "$UNINSTALL" "sudo mavergreen uninstall claude-code" "includes package removal"
case "$UNINSTALL" in *install.sh*) h_assert_eq "no installer link" "$UNINSTALL" "uninstall does not suggest reinstalling" ;; esac
h_assert_contains "$UNINSTALL" '[ "$(readlink ~/.local/bin/claude)" = /usr/local/mavergreen/bin/claude ] && rm -f ~/.local/bin/claude' "Uninstall removes the link only when it is the launcher's"
h_done
