#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
CC_LIBEXEC="$H/root/usr/local/mavergreen/claude-code/libexec/claude-code"
. "$CC_LIBEXEC/lib.sh"
. "$CC_LIBEXEC/fetch.sh"
. "$CC_LIBEXEC/select.sh"
. "$CC_LIBEXEC/patch.sh"
mkdir -p "$H/root/usr/local/mavergreen/claude-code/bin"
cc_init "$H/root/usr/local/mavergreen/claude-code/bin/claude"
h_fake_drydock
: > "$H/drydock.log"

count() { wc -l < "$H/drydock.log" | tr -d ' '; }
leftovers() { find "$CC_CACHE" -type f ! -name claude ! -name requires.stamp | wc -l | tr -d ' '; }

h_cdn_publish 2.1.289
h_cdn_publish 2.1.290
cc_fetch 2.1.289
cc_fetch 2.1.290

RID="$CC_TREE/share/claude-code/recipe-id"
RD="$CC_STATE/rendered/pkg-$(printf '%s' "$CC_TREE" | shasum -a 256 | cut -c1-16)"
key() { cat "$RD/recipe" "$RID" | shasum -a 256 | cut -c1-16; }
h_assert_eq "$(cc_data_home)/claude-code/cache" "$CC_CACHE" "the cache is under the data home"
h_assert_eq "$(cc_data_home)/claude-code/state" "$CC_STATE" "and so is the state"
cc_recipe_key >/dev/null
ID="$(key)"
h_assert_eq "$ID" "$(cc_recipe_key)" "the recipe key is the first 16 hex of sha256 of the rendered recipe, in this tree's rendered directory, then recipe-id"
E289="$CC_CACHE/2.1.289-pkg-$ID/claude"
h_assert_eq "$E289" "$(cc_entry 2.1.289)" "entry path names the version, the flavour and the recipe key"
h_assert_eq "2.1.289" "$(cc_entry_version "$E289")" "an entry path names its version"
mkdir "$CC_TREE/deps"
h_assert_eq "standalone" "$(cc_flavour)" "a tree with deps/ is the standalone flavour"
h_assert_eq "$CC_CACHE/2.1.289-standalone-$ID/claude" "$(cc_entry 2.1.289)" "a standalone entry names its flavour"
h_assert_eq "2.1.289" "$(cc_entry_version "$CC_CACHE/2.1.289-standalone-$ID/claude")" "a standalone entry path names its version"
rmdir "$CC_TREE/deps"
h_assert_eq "pkg" "$(cc_flavour)" "a tree without deps/ is the pkg flavour"
h_assert_eq "$CC_CACHE/2.1.289-pkg-0123456789abcdef/claude" "$(CC_RECIPE_KEY=0123456789abcdef; cc_entry 2.1.289)" "a launcher's CC_RECIPE_KEY stands for the key, computed once"
h_assert_eq "" "$(CC_RECIPE_KEY=0123456789abcdef; cc_init "$H/root/usr/local/mavergreen/claude-code/bin/claude"; printf %s "$CC_RECIPE_KEY")" "cc_init forgets any inherited CC_RECIPE_KEY"
cp "$RID" "$H/recipe-id.orig"
printf 'another drydock\n' > "$RID"
h_assert_eq "different" "$([ "$ID" = "$(cc_recipe_key)" ] && echo same || echo different)" "another recipe-id, as another drydock makes, another key"
cp "$H/recipe-id.orig" "$RID"

h_assert_eq "$E289" "$(cc_runnable 2.1.289)" "runnable prints the entry"
h_assert_ok test -x "$E289"
h_assert_contains "$(cat "$E289")" "# patched-by-fake" "entry is the patched copy"
h_assert_eq "0" "$(leftovers)" "no temp files remain"
h_assert_eq "1" "$(count)" "drydock ran once"
h_assert_eq "$E289" "$(cc_runnable 2.1.289)" "second call prints the same entry"
h_assert_eq "1" "$(count)" "second call does not invoke drydock"
h_assert_eq "1" "$(find "$CC_CACHE" -name claude | wc -l | tr -d ' ')" "one entry"

OLDID="$ID"
printf 'another recipe\n' > "$CC_TREE/share/claude-code/recipe"
cc_recipe_key >/dev/null
ID2="$(key)"
h_assert_eq "$CC_CACHE/2.1.289-pkg-$ID2/claude" "$(cc_runnable 2.1.289)" "different recipe id, different entry"
h_assert_eq "2" "$(count)" "different recipe id patches again"
h_assert_ok test -f "$E289"
h_assert_eq "different" "$([ "$OLDID" = "$ID2" ] && echo same || echo different)" "the alternate recipe id differs"

rm -rf "$CC_CACHE"
: > "$H/drydock.log"
printf '#!/bin/sh\necho tampered\n' > "$CC_VERSIONS/2.1.289"
h_assert_eq "$(cc_entry 2.1.289)" "$(cc_runnable 2.1.289)" "tampered version is replaced"
h_assert_eq "$(cc_sha256 "$H/cdn/2.1.289/darwin-x64/claude")" "$(cc_sha256 "$CC_VERSIONS/2.1.289")" "tampered version was refetched"
h_assert_eq "0" "$(grep -c tampered "$(cc_entry 2.1.289)" || true)" "entry holds the genuine bytes"

printf '2.1.290\n' > "$H/drydock-refuses"
ERR="$(cc_runnable 2.1.290 2>&1 >/dev/null)"
h_assert_contains "$ERR" "could not patch Claude Code 2.1.290" "refusal note names the version"
h_assert_contains "$ERR" "running 2.1.289" "refusal note names the fallback"
h_assert_eq "$(cc_entry 2.1.289)" "$(cc_runnable 2.1.290 2>/dev/null)" "refusal falls back to the cached version"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "fake drydock: detail on stderr" "last-patch-error keeps drydock's stderr"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "fake drydock: progress on stdout" "last-patch-error keeps drydock's stdout"
h_assert_eq "0" "$(leftovers)" "refusal leaves no temp files"
rm -f "$H/drydock-refuses" "$(cc_entry 2.1.289)"
cc_build 2.1.289
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "fake drydock: refusing 2.1.290" "a later successful build leaves last-patch-error holding the failure the fallback note points at"
h_assert_eq "0" "$(leftovers)" "a successful build leaves no log behind"
rm -f "$(cc_entry 2.1.289)"
printf '#!/bin/sh\nexit 1\n' > "$H/bin/chmod"; chmod +x "$H/bin/chmod"; hash -r
RC=0; cc_build 2.1.289 || RC=$?
rm -f "$H/bin/chmod"; hash -r
h_assert_eq "3" "$RC" "a patched copy that cannot be installed returns 3"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "could not install the patched copy as $(cc_entry 2.1.289)" "and last-patch-error says so, not what an earlier run left there"
h_assert_eq "0" "$(leftovers)" "and leaves no temp files"
cc_build 2.1.289
printf '2.1.290\n' > "$H/drydock-refuses"

mkdir -p "$H/save"
h_offline
mv "$CC_STATE/verified/2.1.290" "$H/save/verified-2.1.290"
rm -f "$H/drydock-refuses"
BEFORE="$(count)"
ERR="$(cc_runnable 2.1.290 2>&1 >/dev/null)"
h_assert_contains "$ERR" "could not verify Claude Code 2.1.290 while offline" "offline note"
h_assert_contains "$ERR" "running 2.1.289" "offline names the fallback"
h_assert_eq "$(cc_entry 2.1.289)" "$(cc_runnable 2.1.290 2>/dev/null)" "offline with no entry and no recorded checksum runs the cached version"
h_assert_ok test -f "$CC_VERSIONS/2.1.290"
h_assert_eq "$BEFORE" "$(count)" "offline does not invoke drydock"
mv "$H/save/verified-2.1.290" "$CC_STATE/verified/2.1.290"
h_assert_eq "$(cc_entry 2.1.290)" "$(cc_runnable 2.1.290 2>/dev/null)" "offline with a recorded checksum builds"
cp "$CC_TREE/share/claude-code/recipe" "$H/save/recipe"
printf 'a third recipe\n' > "$CC_TREE/share/claude-code/recipe"
BEFORE="$(count)"
h_assert_eq "$(cc_entry 2.1.290)" "$(cc_runnable 2.1.290 2>/dev/null)" "offline after a recipe change, the recorded checksum still builds"
h_assert_eq "$((BEFORE+1))" "$(count)" "and that build ran drydock"
cp "$H/save/recipe" "$CC_TREE/share/claude-code/"
h_online

rm -rf "$CC_CACHE"
printf '2.1.290\n' > "$H/drydock-refuses"
h_assert_eq "died" "$( (cc_runnable 2.1.290 >/dev/null 2>&1) && echo ok || echo died)" "refusal with nothing cached dies"
ERR="$( (cc_runnable 2.1.290 2>&1 >/dev/null) || true)"
h_assert_contains "$ERR" "cannot run Claude Code 2.1.290" "die names the version"
rm -f "$H/drydock-refuses"

rm -rf "$CC_CACHE"
: > "$H/drydock.log"
: > "$H/drydock-out.log"
: > "$H/drydock-barrier"
cc_runnable 2.1.289 > "$H/out1" 2>/dev/null &
P1=$!
cc_runnable 2.1.289 > "$H/out2" 2>/dev/null &
P2=$!
R1=0; R2=0
wait "$P1" || R1=$?
wait "$P2" || R2=$?
rm -f "$H/drydock-barrier"
h_assert_eq "0" "$R1" "first concurrent runnable exits 0"
h_assert_eq "0" "$R2" "second concurrent runnable exits 0"
h_assert_eq "2" "$(count)" "both concurrent builds ran drydock"
h_assert_eq "1" "$(find "$CC_CACHE" -name claude | wc -l | tr -d ' ')" "one entry after concurrent builds"
h_assert_eq "0" "$(leftovers)" "no temp files after concurrent builds"
h_assert_eq "$(cc_entry 2.1.289)" "$(cat "$H/out1")" "first prints the entry"
h_assert_eq "$(cc_entry 2.1.289)" "$(cat "$H/out2")" "second prints the entry"
O1="$(sed -n 1p "$H/drydock-out.log")"
O2="$(sed -n 2p "$H/drydock-out.log")"
h_assert_eq "$(dirname "$(cc_entry 2.1.289)")" "$(dirname "$O1")" "first temp file is in the entry's directory"
h_assert_eq "$(dirname "$(cc_entry 2.1.289)")" "$(dirname "$O2")" "second temp file is in the entry's directory"
h_assert_eq "different" "$([ "$O1" = "$O2" ] && echo same || echo different)" "concurrent builds use distinct temp files"
h_assert_eq "different" "$([ "$O1" = "$(cc_entry 2.1.289)" ] && echo same || echo different)" "temp file is not the entry"

rm -rf "$CC_CACHE"
mkdir -p "$(dirname "$(cc_entry 2.1.289)")"
touch -t 200001010000 "$(dirname "$(cc_entry 2.1.289)")/claude.1.STALE0"
touch "$(dirname "$(cc_entry 2.1.289)")/claude.2.FRESH0"
cc_build 2.1.289
h_assert_absent "$(dirname "$(cc_entry 2.1.289)")/claude.1.STALE0" "stale temp file is removed"
h_assert_ok test -f "$(dirname "$(cc_entry 2.1.289)")/claude.2.FRESH0"
rm -f "$(dirname "$(cc_entry 2.1.289)")/claude.2.FRESH0"

rm -rf "$CC_CACHE"
: > "$CC_CACHE"
echo stale > "$CC_STATE/last-patch-error"
RC=0
cc_build 2.1.289 2>/dev/null || RC=$?
h_assert_eq "3" "$RC" "unusable cache directory returns 3"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "could not create" "last-patch-error says why"
rm -f "$CC_CACHE"

rm -f "$(cc_entry 2.1.289)"
echo stale > "$CC_STATE/last-patch-error"
printf '#!/bin/sh\nexit 1\n' > "$H/bin/mktemp"; chmod +x "$H/bin/mktemp"; hash -r
RC=0; cc_build 2.1.289 2>/dev/null || RC=$?
rm -f "$H/bin/mktemp"; hash -r
h_assert_eq "3" "$RC" "no temporary file for drydock to write returns 3"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "could not create a temporary file in $(dirname "$(cc_entry 2.1.289)")" "last-patch-error says why"
h_assert_absent "$(cc_entry 2.1.289)" "and nothing is installed"
rm -rf "$CC_CACHE"

mv "$CC_TREE/share/claude-code/recipe" "$H/recipe.save"
ERR="$( (cc_runnable 2.1.289 2>&1 >/dev/null) || true)"
h_assert_contains "$ERR" "share/claude-code/recipe" "missing recipe dies, naming it"
h_assert_absent "$CC_CACHE" "no cache entry without a recipe"
mv "$H/recipe.save" "$CC_TREE/share/claude-code/recipe"
mv "$RID" "$H/recipe-id.save"
ERR="$( (cc_runnable 2.1.289 2>&1 >/dev/null) || true)"
h_assert_contains "$ERR" "recipe-id" "missing recipe-id dies, naming it"
h_assert_absent "$CC_CACHE" "no cache entry without recipe-id"
mv "$H/recipe-id.save" "$RID"

KEY="$(cc_recipe_key)"
h_cdn_publish 2.1.299
cc_fetch 2.1.299
for v in 2.1.100 2.1.289; do mkdir -p "$CC_CACHE/$v-pkg-$KEY"; : > "$CC_CACHE/$v-pkg-$KEY/claude"; done
mkdir -p "$CC_CACHE/2.1.295-pkg-0123456789abcdef"; : > "$CC_CACHE/2.1.295-pkg-0123456789abcdef/claude"
mkdir -p "$CC_CACHE/2.1.296-standalone-$KEY"; : > "$CC_CACHE/2.1.296-standalone-$KEY/claude"
printf '2.1.299\n' > "$H/drydock-refuses"
h_assert_eq "$CC_CACHE/2.1.289-pkg-$KEY/claude" "$(cc_runnable 2.1.299 2>/dev/null)" "fallback picks the newest entry for this flavour and recipe key by version order"
mkdir -p "$CC_CACHE/2.1.1000-pkg-$KEY"; : > "$CC_CACHE/2.1.1000-pkg-$KEY/claude"
h_assert_eq "$CC_CACHE/2.1.1000-pkg-$KEY/claude" "$(cc_runnable 2.1.299 2>/dev/null)" "fallback order is numeric: 2.1.1000 is newer than 2.1.289, though it sorts before it as text"

rm -rf "$CC_CACHE" "$H/drydock-refuses"
cc_build 2.1.289
printf '2.1.299\n' > "$H/drydock-breaks"
ERR="$(cc_runnable 2.1.299 2>&1 >/dev/null)"
h_assert_contains "$ERR" "the patched Claude Code 2.1.299 does not start" "a patched copy that does not start says so"
h_assert_contains "$ERR" "running 2.1.289" "and names the fallback"
h_assert_eq "$(cc_entry 2.1.289)" "$(cc_runnable 2.1.299 2>/dev/null)" "and runs the cached version"
h_assert_absent "$(cc_entry 2.1.299)" "a copy that does not start is never installed"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "exited 127" "last-patch-error gives the exit status"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "fake: cannot start" "and what the copy printed"
h_assert_eq "0" "$(leftovers)" "and leaves no temp files"
BEFORE="$(count)"
echo overwritten > "$CC_STATE/last-patch-error"
ERR="$(cc_runnable 2.1.299 2>&1 >/dev/null)"
h_assert_eq "$BEFORE" "$(count)" "a version that did not start is not patched again on the next launch"
h_assert_contains "$ERR" "the patched Claude Code 2.1.299 does not start" "it still says why"
h_assert_eq "$(cc_entry 2.1.289)" "$(cc_runnable 2.1.299 2>/dev/null)" "and falls back at once"
h_assert_contains "$(cat "$CC_STATE/last-patch-error")" "fake: cannot start" "last-patch-error again holds that version's failure"
printf 'updated\n' > "$H/root/usr/local/mavergreen/avxemu/mavergreen.plist"
cc_runnable 2.1.299 >/dev/null 2>&1
h_assert_eq "$((BEFORE+1))" "$(count)" "an update to a required product tries that version again"
BEFORE="$(count)"
cc_runnable 2.1.299 >/dev/null 2>&1
h_assert_eq "$BEFORE" "$(count)" "and remembers the new failure"
rm -f "$H/drydock-breaks"
h_assert_eq "$(cc_entry 2.1.289)" "$(cc_runnable 2.1.299 2>/dev/null)" "until a required product changes, the failure stands"
printf 'fixed\n' > "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"
h_assert_eq "$(cc_entry 2.1.299)" "$(cc_runnable 2.1.299 2>/dev/null)" "a copy that starts after an update is installed"
h_assert_absent "$CC_STATE/failed/$(basename "$(dirname "$(cc_entry 2.1.299)")")" "and its failure is forgotten"
: > "$H/root/usr/local/mavergreen/avxemu/mavergreen.plist"
: > "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"

rm -rf "$CC_CACHE" "$CC_STATE/failed"
E="$(cc_runnable 2.1.289 2>/dev/null)"
BEFORE="$(count)"
h_assert_eq "$E" "$(cc_runnable 2.1.289 2>/dev/null)" "an entry built against the installed products is used as is"
h_assert_eq "$BEFORE" "$(count)" "without patching again"
printf 'libcxx22 updated\n' > "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"
h_assert_eq "$E" "$(cc_runnable 2.1.289 2>/dev/null)" "after a required product changes, the same entry path"
h_assert_eq "$((BEFORE+1))" "$(count)" "is patched again, once"
cc_runnable 2.1.289 >/dev/null 2>&1
h_assert_eq "$((BEFORE+1))" "$(count)" "and then used as is"
printf 'a broken update\n' > "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"
printf '2.1.289\n' > "$H/drydock-breaks"
ERR="$(cc_runnable 2.1.289 2>&1 >/dev/null)"
h_assert_contains "$ERR" "the patched Claude Code 2.1.289 does not start" "a rebuild that does not start says so"
h_assert_eq "$E" "$(cc_runnable 2.1.289 2>/dev/null)" "and runs the copy built before the update"
h_assert_eq "0" "$(grep -c 'cannot start' "$E" || true)" "which the failed rebuild left alone"
rm -f "$H/drydock-breaks"
: > "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"

# spec: tree/libexec/claude-code/patch.sh cc_requires_stamp -- the archive's version stands in for bundled plists
mkdir -p "$CC_TREE/deps/avxemu"
printf 'archive 9.9\n' > "$CC_TREE/share/claude-code/version"
printf 'pkg avxemu\n' > "$H/root/usr/local/mavergreen/avxemu/mavergreen.plist"
printf 'pkg fakert\n' > "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"
h_assert_eq "archive 9.9
pkg fakert" "$(cc_requires_stamp)" "the stamp reads the archive's version for a bundled requirement and the plist for an installed one"
printf 'plist 1\n' > "$CC_TREE/deps/avxemu/mavergreen.plist"
h_assert_eq "plist 1
pkg fakert" "$(cc_requires_stamp)" "and a bundled requirement's own plist when it has one"
rm -rf "$CC_TREE/deps" "$CC_TREE/share/claude-code/version"
: > "$H/root/usr/local/mavergreen/avxemu/mavergreen.plist"
: > "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"

rm -rf "$CC_CACHE"
printf '#!/bin/sh\n' > "$CC_VERSIONS/2.1.400"; chmod +x "$CC_VERSIONS/2.1.400"
h_cdn_publish 2.1.300
h_cdn_latest 2.1.300
ERR="$( (cc_runnable 2.1.400 2>&1 >/dev/null) || true)"
h_assert_contains "$ERR" "Claude Code 2.1.400 is not published at $CC_CDN; running the latest, 2.1.300" "a version the CDN does not publish, with no recorded checksum, says so and names the latest"
h_assert_eq "$(cc_entry 2.1.300)" "$( (cc_runnable 2.1.400 2>/dev/null) || true)" "and runs the latest, fetched and patched, rather than dying as if offline"
h_assert_ok test -x "$CC_VERSIONS/2.1.300"
h_cdn_latest 2.1.400
ERR="$( (cc_runnable 2.1.400 2>&1 >/dev/null) || true)"
h_assert_contains "$ERR" "Claude Code 2.1.400 is not published at $CC_CDN; running 2.1.300" "when the latest is that same unpublished version, the newest cached entry runs"
rm -rf "$CC_CACHE"
ERR="$( (cc_runnable 2.1.400 2>&1 >/dev/null) || true)"
h_assert_contains "$ERR" "cannot run Claude Code 2.1.400: Claude Code 2.1.400 is not published at $CC_CDN" "and with nothing cached it dies saying why"
h_offline
ERR="$( (cc_runnable 2.1.400 2>&1 >/dev/null) || true)"
h_assert_contains "$ERR" "cannot run Claude Code 2.1.400: could not verify Claude Code 2.1.400 while offline" "an unreachable CDN is still offline, not unpublished"
h_online
h_done
