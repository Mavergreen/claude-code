#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
. "$(dirname "$0")/lib/package-fixtures.sh"
X="$H_REPO/packaging/extract-component.sh"
mkdir -p "$H/root/f" "$H/dest"
echo hi > "$H/root/f/file"
fixture_component "$H/root" com.example-comp "$H/c.pkg" >/dev/null 2>&1

rc=0; sh "$X" "$H/c.pkg" "com.example-comp" "$H/dest" >/dev/null 2>&1 || rc=$?
h_assert_eq 0 "$rc" "extracts the component whose identifier matches"
h_assert_ok test -f "$H/dest/f/file"

rc=0; err="$(sh "$X" "$H/c.pkg" "com.example.comp" "$H/dest" 2>&1)" || rc=$?
h_assert_eq 1 "$rc" "an identifier is a fixed string, not a pattern"
h_assert_contains "$err" "expected one component com.example.comp" "the refusal names the identifier"

mkdir -p "$H/np/scripts"
printf '#!/bin/sh\nexit 0\n' > "$H/np/scripts/postinstall"; chmod +x "$H/np/scripts/postinstall"
"$STEVEDORE" component --nopayload --scripts "$H/np/scripts" --identifier com.example.np --version 1 --install-location / --mtime "$SOURCE_DATE_EPOCH" --out "$H/np.pkg" >/dev/null 2>&1
rc=0; err="$(sh "$X" "$H/np.pkg" com.example.np "$H/dest" 2>&1)" || rc=$?
h_assert_eq 1 "$rc" "a component without a payload fails"
h_assert_eq "pkg_read: component com.example.np in $H/np.pkg has no Payload" "$err" "and says so, naming it"

rc=0; err="$(sh "$X" "$H/c.pkg" com.example-comp 2>&1)" || rc=$?
h_assert_eq 2 "$rc" "a wrong argument count exits 2"
h_assert_contains "$err" "usage: extract-component.sh PKG IDENTIFIER DESTDIR" "and prints the usage"
rc=0; err="$(sh "$X" "$H/none.pkg" com.example-comp "$H/dest" 2>&1)" || rc=$?
h_assert_eq 1 "$rc" "a missing package fails"
h_assert_eq "extract-component: no such package: $H/none.pkg" "$err" "and names it"
rc=0; err="$(sh "$X" "$H/c.pkg" com.example-comp "$H/nodest" 2>&1)" || rc=$?
h_assert_eq 1 "$rc" "a missing destination fails"
h_assert_eq "extract-component: no such directory: $H/nodest" "$err" "and names it"
printf 'not a package\n' > "$H/bad.pkg"
rc=0; err="$(sh "$X" "$H/bad.pkg" com.example-comp "$H/dest" 2>&1)" || rc=$?
h_assert_eq 1 "$rc" "a file that is not a package fails"
h_assert_contains "$err" "pkg_read: could not expand $H/bad.pkg" "and says it cannot expand it"

"$STEVEDORE" expand "$H/c.pkg" "$H/cx"
printf 'not a cpio archive\n' | gzip -c > "$H/cx/Payload"
"$STEVEDORE" xar --mtime "$SOURCE_DATE_EPOCH" --out "$H/badpayload.pkg" zlib PackageInfo "$H/cx/PackageInfo" none Payload "$H/cx/Payload"
mkdir "$H/dest2"
rc=0; err="$(sh "$X" "$H/badpayload.pkg" com.example-comp "$H/dest2" 2>&1)" || rc=$?
h_assert_eq 1 "$rc" "a payload cpio cannot read fails"
h_assert_contains "$err" "pkg_read: could not unpack the Payload of com.example-comp" "and says why, in cpio's own words"
rc=0; err="$(sh "$X" "$H/c.pkg" com.example-comp "$H/dest2" 2>&1)" || rc=$?
h_assert_eq "" "$err" "a payload that unpacks prints nothing, not cpio's block count"
h_done
