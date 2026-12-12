#!/bin/sh
# platform: host-agnostic
# spec: Purser Provider Protocol v1 (Mavergreen/purser DESIGN.md)
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup

PROV="$H/root/usr/local/mavergreen/claude-code/share/purser/providers/claude"
h_assert_ok test -x "$PROV"

cat > "$H/bin/fake-curl" <<'CURL'
#!/bin/sh
cat > "$H/curl.cfg"
[ ! -f "$H/curl.body" ] || cat "$H/curl.body"
printf '\n%s' "$(cat "$H/curl.code" 2>/dev/null || echo 200)"
exit "$(cat "$H/curl.rc" 2>/dev/null || echo 0)"
CURL
chmod +x "$H/bin/fake-curl"

cat > "$H/bin/fake-security" <<'SEC'
#!/bin/sh
printf '%s\n' "$@" > "$H/sec.argv"
[ ! -f "$H/sec.out" ] || cat "$H/sec.out"
exit "$(cat "$H/sec.rc" 2>/dev/null || echo 44)"
SEC
chmod +x "$H/bin/fake-security"

cat > "$H/bin/fake-script" <<'SCR'
#!/bin/sh
shift 2
exec "$@"
SCR
chmod +x "$H/bin/fake-script"

PURSER_CLAUDE_CURL="$H/bin/fake-curl"
PURSER_CLAUDE_SECURITY="$H/bin/fake-security"
PURSER_CLAUDE_SCRIPT="$H/bin/fake-script"
PURSER_CLAUDE_CACHE_DIR="$H/cache"
PURSER_CLAUDE_RENEW_TIMEOUT=2
PURSER_VERSION="20261211.1"
PURSER_INTERACTIVE=0
export PURSER_CLAUDE_CURL PURSER_CLAUDE_SECURITY PURSER_CLAUDE_SCRIPT PURSER_CLAUDE_CACHE_DIR PURSER_CLAUDE_RENEW_TIMEOUT PURSER_VERSION PURSER_INTERACTIVE

run_prov() { "$PROV" > "$H/out" 2> "$H/err" && rc=0 || rc=$?; }
jq_get() { /usr/bin/perl -MJSON::PP -e 'my $d = JSON::PP->new->utf8->decode(do { local $/; <STDIN> }); my $v = eval $ARGV[0]; print defined($v) ? $v : "UNDEF"' "$1" < "$H/out"; }

# spec: Mavergreen/purser DESIGN.md -- missing credentials file and absent Keychain item -> not signed in
printf '44' > "$H/sec.rc"
run_prov
h_assert_eq 0 "$rc" "not signed in exits 0 with structured error"
h_assert_eq "error" "$(jq_get '$d->{status}')" "not signed in status"
h_assert_eq 'Not signed in: run "claude" to sign in' "$(jq_get '$d->{message}')" "not signed in message"

# spec: Mavergreen/purser DESIGN.md -- Keychain present + background fetch -> prompts user without reading secret
printf '0' > "$H/sec.rc"
run_prov
h_assert_eq "error" "$(jq_get '$d->{status}')" "background keychain status"
h_assert_eq "Claude's login is in the Keychain; allow access when asked" "$(jq_get '$d->{message}')" "background keychain message"

# spec: Mavergreen/purser DESIGN.md -- Keychain present + interactive fetch -> reads secret and fetches usage
printf '{"claudeAiOauth":{"accessToken":"kc-tok","expiresAt":4102444800000}}\n' > "$H/sec.out"
printf '{"seven_day":{"utilization":62,"resets_at":"2026-12-12T14:00:00Z"},"five_hour":{"utilization":12,"resets_at":"2026-12-11T20:40:00Z"}}' > "$H/curl.body"
printf '200' > "$H/curl.code"
PURSER_INTERACTIVE=1 run_prov
h_assert_eq "ok" "$(jq_get '$d->{status}')" "interactive keychain ok"
h_assert_eq "Claude" "$(jq_get '$d->{name}')" "provider display name"
h_assert_eq "38" "$(jq_get '$d->{remaining_percent}')" "remaining percent from weekly"
h_assert_eq "Weekly" "$(jq_get '$d->{windows}[0]{label}')" "first window is Weekly"
h_assert_eq "62" "$(jq_get '$d->{windows}[0]{used_percent}')" "weekly used percent"
h_assert_eq "5-hour" "$(jq_get '$d->{windows}[1]{label}')" "second window is 5-hour"
h_assert_contains "$(cat "$H/curl.cfg")" 'Authorization: Bearer kc-tok' "bearer token passed via curl stdin config"
h_assert_contains "$(cat "$H/curl.cfg")" 'anthropic-beta: oauth-2025-04-20' "anthropic-beta header sent"

# spec: Mavergreen/purser DESIGN.md -- file credentials with clamping over 100 and missing 5-hour window
mkdir -p "$HOME/.claude"
printf '{"claudeAiOauth":{"accessToken":"file-tok","expiresAt":4102444800000}}\n' > "$HOME/.claude/.credentials.json"
printf '{"seven_day":{"utilization":115.5,"resets_at":"2026-12-12T14:00:00Z"},"five_hour":null}' > "$H/curl.body"
run_prov
h_assert_eq "ok" "$(jq_get '$d->{status}')" "file credentials ok"
h_assert_eq "0" "$(jq_get '$d->{remaining_percent}')" "over-100 clamped to 0 remaining"
h_assert_eq "100" "$(jq_get '$d->{windows}[0]{used_percent}')" "over-100 clamped to 100 used"
h_assert_eq "1" "$(jq_get 'scalar(@{$d->{windows}})')" "null five_hour omitted"

# spec: Mavergreen/purser DESIGN.md -- string utilization is rejected as unexpected
printf '{"seven_day":{"utilization":"62"}}' > "$H/curl.body"
run_prov
h_assert_eq "error" "$(jq_get '$d->{status}')" "string utilization rejected"
h_assert_eq "Unexpected response from Anthropic" "$(jq_get '$d->{message}')" "unexpected response message"

# spec: Mavergreen/purser DESIGN.md -- curl transport failure reports offline
printf '6' > "$H/curl.rc"
run_prov
h_assert_eq "error" "$(jq_get '$d->{status}')" "offline status"
h_assert_eq "Couldn't reach Anthropic (offline?)" "$(jq_get '$d->{message}')" "offline message"
printf '0' > "$H/curl.rc"

# spec: Mavergreen/purser DESIGN.md -- expired file falls back to Keychain when present
printf '0' > "$H/sec.rc"
printf '{"claudeAiOauth":{"accessToken":"stale-file-tok","expiresAt":1000000,"refreshTokenExpiresAt":4102444800000}}\n' > "$HOME/.claude/.credentials.json"
printf '{"claudeAiOauth":{"accessToken":"fresh-kc-tok","expiresAt":4102444800000}}\n' > "$H/sec.out"
printf '{"seven_day":{"utilization":30,"resets_at":"2026-12-12T14:00:00Z"}}' > "$H/curl.body"
printf '200' > "$H/curl.code"
PURSER_INTERACTIVE=0 run_prov
h_assert_eq "error" "$(jq_get '$d->{status}')" "stale file + keychain in background asks for keychain"
h_assert_eq "Claude's login is in the Keychain; allow access when asked" "$(jq_get '$d->{message}')" "stale file + keychain background message"
PURSER_INTERACTIVE=1 run_prov
h_assert_eq "ok" "$(jq_get '$d->{status}')" "stale file + keychain interactive succeeds"
h_assert_eq "70" "$(jq_get '$d->{remaining_percent}')" "stale file + keychain uses fresh keychain token"
h_assert_contains "$(cat "$H/curl.cfg")" 'Authorization: Bearer fresh-kc-tok' "keychain token sent"

# spec: Mavergreen/purser DESIGN.md -- expired refresh token skips renewal when keychain is absent
printf '44' > "$H/sec.rc"
printf '{"claudeAiOauth":{"accessToken":"old","expiresAt":1000000,"refreshTokenExpiresAt":1000000}}\n' > "$HOME/.claude/.credentials.json"
run_prov
h_assert_eq "error" "$(jq_get '$d->{status}')" "expired refresh status"
h_assert_eq 'Signed out or expired: run "claude" to sign in again' "$(jq_get '$d->{message}')" "expired refresh message"

# spec: Mavergreen/purser DESIGN.md -- expired access token triggers delegated renewal and retries
printf '{"claudeAiOauth":{"accessToken":"old","expiresAt":1000000,"refreshTokenExpiresAt":4102444800000}}\n' > "$HOME/.claude/.credentials.json"
printf '{"seven_day":{"utilization":25,"resets_at":"2026-12-12T14:00:00Z"}}' > "$H/curl.body"
cat > "$H/bin/fake-claude" <<'CL'
#!/bin/sh
printf '{"claudeAiOauth":{"accessToken":"fresh-tok","expiresAt":4102444800000}}\n' > "$HOME/.claude/.credentials.json"
CL
chmod +x "$H/bin/fake-claude"
PURSER_CLAUDE_BIN="$H/bin/fake-claude" run_prov
h_assert_eq "ok" "$(jq_get '$d->{status}')" "delegated renewal succeeds"
h_assert_eq "75" "$(jq_get '$d->{remaining_percent}')" "retried with renewed token"
h_assert_contains "$(cat "$H/curl.cfg")" 'Authorization: Bearer fresh-tok' "renewed token used"

# spec: Mavergreen/purser DESIGN.md -- failed renewal records cooldown so a second run skips spawning claude
printf '{"claudeAiOauth":{"accessToken":"old","expiresAt":1000000,"refreshTokenExpiresAt":4102444800000}}\n' > "$HOME/.claude/.credentials.json"
cat > "$H/bin/fake-claude" <<'CL'
#!/bin/sh
echo ran >> "$H/renew-count"
CL
chmod +x "$H/bin/fake-claude"
PURSER_CLAUDE_BIN="$H/bin/fake-claude" run_prov
h_assert_eq "error" "$(jq_get '$d->{status}')" "failed renewal error"
h_assert_eq 'Run "claude" to refresh' "$(jq_get '$d->{message}')" "failed renewal message"
PURSER_CLAUDE_BIN="$H/bin/fake-claude" run_prov
h_assert_eq "1" "$(wc -l < "$H/renew-count" | tr -d ' ')" "cooldown prevents immediate second renewal"

h_done
