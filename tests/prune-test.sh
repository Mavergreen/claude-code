#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
CC_LIBEXEC="$H/root/usr/local/mavergreen/claude-code/libexec/claude-code"
. "$CC_LIBEXEC/lib.sh"
. "$CC_LIBEXEC/select.sh"
. "$CC_LIBEXEC/patch.sh"
. "$CC_LIBEXEC/prune.sh"
mkdir -p "$H/root/usr/local/mavergreen/claude-code/bin"
cc_init "$H/root/usr/local/mavergreen/claude-code/bin/claude"

# platform: policy fixtures need no open files; real lsof acceptance runs in prune-runtime-test.sh.
printf '#!/bin/sh\nexit 1\n' > "$H/lsof-unheld"
chmod +x "$H/lsof-unheld"
CC_LSOF="$H/lsof-unheld"
export CC_LSOF

ID="pkg-$(cc_recipe_key)"
OLD="pkg-0123456789abcdef"

reset() {
  rm -rf "$CC_VERSIONS" "$CC_CACHE" "$CC_STATE/verified"
  mkdir -p "$CC_VERSIONS" "$CC_CACHE" "$CC_STATE/verified"
  for v in "$@"; do
    printf '%064d\n' 0 > "$CC_STATE/verified/$v"
    printf '#!/bin/sh\n' > "$CC_VERSIONS/$v"
    chmod +x "$CC_VERSIONS/$v"
    mkdir -p "$CC_CACHE/$v-$ID"
    : > "$CC_CACHE/$v-$ID/claude"
  done
}
vlist() { ls "$CC_VERSIONS" | tr '\n' ' '; }
clist() { ls "$CC_CACHE" | tr '\n' ' '; }

reset 2.1.284 2.1.286 2.1.288 2.1.289
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.288 2.1.289 " "$(vlist)" "running newest: it and its predecessor remain"
h_assert_eq "2.1.288-$ID 2.1.289-$ID " "$(clist)" "cache follows the same rule"
h_assert_eq "2.1.288 2.1.289 " "$(ls "$CC_STATE/verified" | tr '\n' ' ')" "recorded checksums follow their versions"

reset 2.1.284 2.1.286 2.1.288 2.1.289
h_assert_ok cc_prune 2.1.288
h_assert_eq "2.1.286 2.1.288 2.1.289 " "$(vlist)" "held: predecessor, running and newer remain"
h_assert_eq "2.1.286-$ID 2.1.288-$ID 2.1.289-$ID " "$(clist)" "cache keeps newer too"

reset 2.1.288 2.1.289
: > "$CC_VERSIONS/2.1.290.tmp.1"
mkdir "$CC_VERSIONS/staging"
: > "$CC_VERSIONS/2.1.287.new"
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.287.new 2.1.288 2.1.289 2.1.290.tmp.1 staging " "$(vlist)" "non-version names are untouched"

reset 2.1.286 2.1.288 2.1.289
mkdir "$CC_CACHE/2.1.289-$OLD" "$CC_CACHE/2.1.100-$OLD" "$CC_CACHE/notes" "$CC_CACHE/2.1.289-xyz" "$CC_CACHE/2.1.289-${OLD}0" "$CC_CACHE/x-$OLD"
: > "$CC_CACHE/2.1.100-$OLD.file"
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.100-$OLD.file 2.1.288-$ID 2.1.289-${OLD}0 2.1.289-$ID 2.1.289-xyz notes x-$OLD " "$(clist)" "old recipe entries removed; other shapes left alone"

reset 2.1.286 2.1.288
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.288 " "$(vlist)" "running version absent from versions/: predecessor kept"
h_assert_eq "2.1.288-$ID " "$(clist)" "cache likewise"

reset
h_assert_ok cc_prune 2.1.289
h_assert_eq "" "$(vlist)" "empty versions is fine"

reset 2.1.286 2.1.288
OUT="$H/outside"; mkdir -p "$OUT"; : > "$OUT/keep"
: > "$CC_CACHE/2.1.100-$OLD"
ln -s "$OUT" "$CC_CACHE/2.1.101-$OLD"
mkdir "$H/vt"; printf '#!/bin/sh\n' > "$H/vt/target"; chmod +x "$H/vt/target"
ln -s "$H/vt/target" "$CC_VERSIONS/2.1.100"
h_assert_ok cc_prune 2.1.288
h_assert_eq "2.1.100-$OLD 2.1.101-$OLD 2.1.286-$ID 2.1.288-$ID " "$(clist)" "a file and a symlink with an entry's name survive"
h_assert_ok test -f "$OUT/keep"
h_assert_eq "2.1.100 2.1.286 2.1.288 " "$(vlist)" "a symlink with a version's name is not one Claude Code's updater wrote, so prune leaves it"
h_assert_ok test -x "$H/vt/target"

reset 2.1.99 2.1.289 2.1.999 2.1.1000
h_assert_ok cc_prune 2.1.1001
h_assert_eq "2.1.1000 " "$(vlist)" "numeric order: only the predecessor of 1001"
h_assert_eq "2.1.1000-$ID " "$(clist)" "cache numeric order"

reset 2.1.99 2.1.289 2.1.999 2.1.1000
h_assert_ok cc_prune 2.1.1000
h_assert_eq "2.1.1000 2.1.999 " "$(vlist)" "numeric order: 999 precedes 1000"

reset 2.1.286 2.1.288
mkdir "$CC_CACHE/2.1.100-$OLD"
for bad in 2.1.x ''; do
  h_assert_ok cc_prune "$bad"
done
h_assert_eq "2.1.286 2.1.288 " "$(vlist)" "malformed running version removes nothing"
h_assert_eq "2.1.100-$OLD 2.1.286-$ID 2.1.288-$ID " "$(clist)" "nor cache entries"
h_assert_eq "" "$(cc_prune 2.1.x 2>&1)" "and prints nothing"

reset 2.1.280 2.1.282 2.1.284 2.1.285 2.1.288 2.1.289 2.1.290
rm -rf "$CC_CACHE/2.1.289-$ID"
h_assert_ok cc_prune 2.1.284 2.1.289
h_assert_eq "2.1.282 2.1.284 2.1.289 2.1.290 " "$(vlist)" "running a fallback below the chosen version: the fallback, its predecessor, the chosen version (retried once drydock takes it) and newer remain; the versions in between go"
h_assert_eq "2.1.282-$ID 2.1.284-$ID 2.1.290-$ID " "$(clist)" "cache follows the same rule"

reset 2.1.280 2.1.284 2.1.285 2.1.288 2.1.289
h_assert_ok cc_prune 2.1.289 2.1.284
h_assert_eq "2.1.284 2.1.288 2.1.289 " "$(vlist)" "running a fallback above the chosen version: the chosen version, the fallback and its predecessor remain"

reset 2.1.284 2.1.286 2.1.288 2.1.289
h_assert_ok cc_prune 2.1.289 2.1.289
h_assert_eq "2.1.288 2.1.289 " "$(vlist)" "running the chosen version prunes as usual"

reset 2.1.286 2.1.288 2.1.289
CC_LSOF=/nonexistent
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.286-$ID 2.1.288-$ID 2.1.289-$ID " "$(clist)" "without lsof, entries are kept"
printf "#!/bin/sh\necho \"lsof: status error\" >&2\nexit 1\n" > "$H/lsof-err"
chmod +x "$H/lsof-err"
CC_LSOF="$H/lsof-err"
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.286-$ID 2.1.288-$ID 2.1.289-$ID " "$(clist)" "an lsof error keeps entries"
printf '#!/bin/sh\nexit 2\n' > "$H/lsof-quiet"
chmod +x "$H/lsof-quiet"
CC_LSOF="$H/lsof-quiet"
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.286-$ID 2.1.288-$ID 2.1.289-$ID " "$(clist)" "an lsof that fails silently, with a status other than 1, keeps entries: only 1 with no output means unheld"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$H/lsof.log"\nexit 1\n' > "$H/lsof-log"
chmod +x "$H/lsof-log"
CC_LSOF="$H/lsof-log"
h_assert_ok cc_prune 2.1.289
h_assert_eq "2.1.288-$ID 2.1.289-$ID " "$(clist)" "an lsof that exits 1 with no output lets the entry go"
h_assert_eq "-a -c claude -w -t $CC_CACHE/2.1.286-$ID/claude" "$(cat "$H/lsof.log")" "lsof is asked with -w, so its warnings cannot read as a holder"
unset CC_LSOF

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- the other flavour's patched copies are not this launcher's to prune
reset 2.1.337
rm -rf "$CC_CACHE/2.1.337-$ID"
K="${ID#pkg-}"
mkdir "$CC_CACHE/2.1.337-pkg-$K" "$CC_CACHE/2.1.337-standalone-bbbbbbbbbbbbbbbb" "$CC_CACHE/2.1.337-pkg-cccccccccccccccc"
h_assert_ok cc_prune 2.1.337
h_assert_eq "2.1.337-pkg-$K 2.1.337-standalone-bbbbbbbbbbbbbbbb " "$(clist)" "a pkg launcher removes its own old key and leaves the archive's copy"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- a pkg launcher and an archive launcher alternate; neither prunes the other's entries, old or current
reset 2.1.337 2.1.338
rm -rf "$CC_CACHE"/*
PKG_KEY="$(cc_recipe_key)"
mkdir -p "$CC_TREE/deps"
cc_init "$CC_TREE/bin/claude"
h_assert_eq "standalone" "$(cc_flavour)" "with deps/ the launcher is an archive"
SA_KEY="$(cc_recipe_key)"
for v in 2.1.337 2.1.338; do
  mkdir "$CC_CACHE/$v-pkg-$PKG_KEY" "$CC_CACHE/$v-standalone-$SA_KEY"
done
mkdir "$CC_CACHE/2.1.337-pkg-dddddddddddddddd" "$CC_CACHE/2.1.337-standalone-eeeeeeeeeeeeeeee"
h_assert_ok cc_prune 2.1.338
h_assert_eq "2.1.337-pkg-$PKG_KEY 2.1.337-pkg-dddddddddddddddd 2.1.337-standalone-$SA_KEY 2.1.338-pkg-$PKG_KEY 2.1.338-standalone-$SA_KEY " "$(clist)" "the archive launcher removes only its own stale key"
rm -rf "$CC_TREE/deps"
cc_init "$CC_TREE/bin/claude"
h_assert_eq "pkg" "$(cc_flavour)" "without deps/ the launcher is the pkg"
h_assert_ok cc_prune 2.1.338
h_assert_eq "2.1.337-pkg-$PKG_KEY 2.1.337-standalone-$SA_KEY 2.1.338-pkg-$PKG_KEY 2.1.338-standalone-$SA_KEY " "$(clist)" "the pkg launcher then removes only its own stale key"
h_assert_ok cc_prune 2.1.338
h_assert_eq "2.1.337-pkg-$PKG_KEY 2.1.337-standalone-$SA_KEY 2.1.338-pkg-$PKG_KEY 2.1.338-standalone-$SA_KEY " "$(clist)" "pruning again changes nothing"

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- stale rendered dirs: this flavour's, other hashes; never the other flavour's
HASH="$(basename "$(cc_rendered_dir)")"
R="$CC_STATE/rendered"
rm -rf "$R"; mkdir -p "$R"
mkdir "$H/live tree"
for d in "$HASH" pkg-0123456789abcdef standalone-0123456789abcdef standalone-fedcba9876543210 pkg-1111111111111111 standalone-2222222222222222 pkg-short pkg-0123456789abcdeg other; do
  mkdir "$R/$d"; : > "$R/$d/settings.json"
done
printf '%s\n' "$H/live tree" > "$R/pkg-0123456789abcdef/tree"
printf '%s\n' "$H/live tree" > "$R/standalone-0123456789abcdef/tree"
printf '%s\n' "$H/gone tree" > "$R/standalone-fedcba9876543210/tree"
printf '%s\n' "$H/gone tree" > "$R/pkg-1111111111111111/tree"
: > "$R/standalone-2222222222222222/tree"
: > "$R/recipe"; : > "$R/settings.json"; : > "$R/mcp-config.json"; : > "$R/notes"
ln -s "$H" "$R/pkg-aaaaaaaaaaaaaaaa"
CC_RENDERED_DIR="$R/$HASH"
h_assert_ok cc_prune_rendered
h_assert_eq "$(printf '%s\n' "$HASH" notes other pkg-0123456789abcdef pkg-0123456789abcdeg pkg-aaaaaaaaaaaaaaaa pkg-short standalone-0123456789abcdef | sort | tr '\n' ' ')" "$(ls "$R" | tr '\n' ' ')" "dirs whose tree is gone, empty or unrecorded, of either flavour, go, with the flat files; live trees' dirs, this one, symlinks and other shapes stay"
h_assert_ok test -d "$H"
mkdir "$R/standalone-fedcba9876543210"
h_assert_ok cc_prune_rendered
h_assert_fails test -e "$R/standalone-fedcba9876543210"
h_assert_ok test -d "$R/pkg-0123456789abcdef"
rm -rf "$CC_TREE/deps"
cc_init "$CC_TREE/bin/claude"

h_done
