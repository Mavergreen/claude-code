#!/bin/sh
# platform: host-agnostic
#   usage: sh tests/e2e-form-test.sh
#          tests/e2e/run.sh takes the install form it drives from CC_E2E_FORM: it skips when that form is not
#          installed, refuses an unknown form, and its link check passes only when the real account's
#          ~/.local/bin/claude leads to that form's launcher. A fake archive install stands in; no claude runs.
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
R="$H_REPO/tests/e2e/run.sh"
cat > "$H/bin/sw_vers" <<'SW'
#!/bin/sh
echo 10.9.5
SW
chmod +x "$H/bin/sw_vers"
hash -r
SHARE="$HOME/.local/share/claude-code"

run() { rc=0; out="$(env "$@" sh "$R" 2>&1)" || rc=$?; }

run CC_E2E_FORM=bogus
h_assert_eq 1 "$rc" "an unknown form is a failure"
h_assert_contains "$out" "not pkg or standalone" "it says why"

run CC_E2E_FORM=standalone
h_assert_eq 77 "$rc" "no archive installed: skip"
h_assert_contains "$out" "the claude-code archive is not installed" "it names the archive"

if [ ! -f /usr/local/mavergreen/claude-code/mavergreen.plist ]; then
  run CC_E2E_FORM=pkg
  h_assert_eq 77 "$rc" "no pkg installed: skip"
  h_assert_contains "$out" "claude-code is not installed" "it names the pkg"
fi

mkdir -p "$SHARE/claude-code-1/bin" "$SHARE/claude-code-1/deps" "$HOME/.local/bin"
printf '#!/bin/sh\necho "claude 1"\n' > "$SHARE/claude-code-1/bin/claude"
chmod +x "$SHARE/claude-code-1/bin/claude"
ln -s claude-code-1 "$SHARE/current"

run CC_E2E_FORM=standalone CC_E2E_CHECKS=9
h_assert_eq 77 "$rc" "an archive with no ~/.local/bin/claude link: skip"

# spec: this test's purpose -- a pkg launcher would relink over the archive's link; this stand-in does not, so check 9 must see the wrong link
printf '#!/bin/sh\necho other\n' > "$H/other-claude"
chmod +x "$H/other-claude"
ln -s "$H/other-claude" "$HOME/.local/bin/claude"
run CC_E2E_FORM=standalone CC_E2E_CHECKS=9
h_assert_eq 0 "$rc" "without CC_E2E_REAL_ACCOUNT, check 9 skips"
h_assert_contains "$out" "SKIP 9" "it says so"

run CC_E2E_FORM=standalone CC_E2E_CHECKS=9 CC_E2E_REAL_ACCOUNT=1
h_assert_eq 1 "$rc" "link left at another launcher: check 9 fails for the archive"
h_assert_contains "$out" "wanted $SHARE/current/bin/claude" "it names the launcher the link should reach"

rm "$HOME/.local/bin/claude"
ln -s "$SHARE/current/bin/claude" "$HOME/.local/bin/claude"
run CC_E2E_FORM=standalone CC_E2E_CHECKS=9 CC_E2E_REAL_ACCOUNT=1
h_assert_eq 0 "$rc" "link at the archive's launcher: check 9 passes"
h_assert_contains "$out" "PASS 9" "it says so"
h_done
