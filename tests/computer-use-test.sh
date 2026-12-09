#!/bin/sh
# platform: host-agnostic
# spec: the computer-use server is the computer-use-macosx product (Mavergreen/computer-use-macosx),
#       which tests it; this checks only how claude-code wires it in
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
CU="$H/root/usr/local/mavergreen/claude-code/share/claude-code"
SERVER="@computer-use-macosx@/bin/computer-use-macosx"

h_assert_fails test -e "$CU/computer-use"
h_assert_contains "$(cat "$H_REPO/tree/bin/claude")" '"$(cc_product_dir computer-use-macosx)/bin/computer-use-macosx"' "the launcher looks for the product's server where that requirement lives"

PY=""
for p in python3 /usr/bin/python2.7 python2.7; do
  if command -v "$p" >/dev/null 2>&1; then PY="$p"; break; fi
done

jget() { "$PY" -c 'import json,sys
d=json.load(open(sys.argv[1]))
for k in sys.argv[2:]:
    d=d[int(k)] if isinstance(d,list) else d[k]
print(json.dumps(d) if isinstance(d,(list,dict)) else d)' "$@"; }

if [ -n "$PY" ]; then
  h_assert_eq '["computer-use-macosx"]' "$("$PY" -c 'import json,sys;print(json.dumps(sorted(json.load(open(sys.argv[1]))["mcpServers"])))' "$CU/mcp-config.json")" "mcp-config names only the computer-use-macosx server"
  h_assert_eq "$SERVER" "$(jget "$CU/mcp-config.json" mcpServers computer-use-macosx command)" "server command is the product's path, filled in when the launcher renders it"
  h_assert_eq stdio "$(jget "$CU/mcp-config.json" mcpServers computer-use-macosx type)" "server type"
  h_assert_eq "[]" "$(jget "$CU/mcp-config.json" mcpServers computer-use-macosx args)" "server args"
  h_assert_eq "{}" "$(jget "$CU/mcp-config.json" mcpServers computer-use-macosx env)" "server env"
  h_assert_eq "mcp__computer-use-macosx" "$(jget "$CU/settings.json" permissions allow 0)" "settings allows the server"
  h_assert_eq "'@TREE@/libexec/claude-code/prepare'" "$(jget "$CU/settings.json" hooks SessionEnd 0 hooks 0 command)" "settings runs prepare from the launcher's own tree, filled in when the launcher renders it, quoted for the shell that runs a hook"
else
  echo "SKIP: no python, so mcp-config.json and settings.json are not parsed or checked" >&2
fi
h_done
