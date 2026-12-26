#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
. "$(dirname "$0")/lib/package-fixtures.sh"
PK="$H_REPO/packaging"

mkdir "$H/shipyard"
cat > "$H/shipyard/product-name.sh" <<'STUB'
#!/bin/sh
[ "$1" = repo ] || { echo "unsupported: $1" >&2; exit 1; }
case "$2" in
  avxemu) echo avxemu ;;
  recaulk) echo recaulk ;;
  libcxx22) echo clang-22 ;;
  icu) echo icu ;;
  computer-use-macosx) echo computer-use-macosx ;;
  agent-command-shims) echo agent-command-shims ;;
  *) echo "unregistered: $2" >&2; exit 1 ;;
esac
STUB
render() { SHIPYARD_SCRIPTS="$H/shipyard" sh "$PK/render-recipe.sh" "$@"; }

printf 'drydock one\n' > "$H/dd1"
printf 'drydock two\n' > "$H/dd2"
mkdir "$H/out1" "$H/out2"
render "$H/dd1" "$H/out1"
render "$H/dd2" "$H/out2"

# spec: the launcher fills each requirement's path in at run time, so nothing shipped names /usr/local/mavergreen
for f in "$H/out1/recipe" "$H_REPO/tree/share/claude-code/mcp-config.json" "$H_REPO/tree/share/claude-code/settings.json"; do
  h_assert_eq "0" "$(grep -c /usr/local/mavergreen "$f" || :)" "$(basename "$f") names no /usr/local/mavergreen path"
done
h_assert_eq "dylib         replace  /usr/lib/libSystem.B.dylib   @recaulk@/lib/libRecaulkSystem.dylib" "$(grep 'libSystem.B' "$H/out1/recipe")" "libSystem replacement"
h_assert_eq "dylib         replace  /usr/lib/libc++.1.dylib      @libcxx22@/lib/libc++.1.dylib" "$(grep '^dylib.*libc++' "$H/out1/recipe")" "libc++ replacement"
h_assert_eq "dylib         replace  /usr/lib/libicucore.A.dylib  @icu@/lib/libicucore.dylib" "$(grep 'libicucore' "$H/out1/recipe")" "libicucore replacement"
h_assert_eq "4" "$(grep -c '^dylib' "$H/out1/recipe")" "three replacements and one insert"
h_assert_eq "dylib         insert   @avxemu@/lib/libavxemu.dylib" "$(grep '^dylib  *insert ' "$H/out1/recipe")" "avxemu is linked by an insert"
h_assert_eq "weak-def      announce-colliding  @libcxx22@/lib/libc++.1.dylib" "$(grep '^weak-def' "$H/out1/recipe")" "the recipe announces whatever the binary defines that libcxx22 defines weakly, so 10.9's dyld coalesces libcxx22's operator new/delete to the binary's (built-in ugrep -J4 aborted without it)"
h_assert_eq "0" "$(grep -c 'delete *uuid' "$H/out1/recipe" || true)" "the recipe keeps LC_UUID: Bun's compiled code refuses an executable without a build id"
h_assert_contains "$(sed -n 1p "$H/out1/recipe")" "fixups        set      classic" "recipe starts with fixups"
h_assert_eq "$(cat "$H/out1/recipe" "$H/dd1" | shasum -a 256 | cut -d' ' -f1)" "$(cat "$H/out1/recipe-id")" "recipe-id is sha256 of recipe then binary"
h_assert_eq "65" "$(wc -c < "$H/out1/recipe-id" | tr -d ' ')" "recipe-id is 64 hex chars and a newline"
h_assert_ne() { [ "$1" != "$2" ] || { echo "FAIL: $3" >&2; H_FAILS=$((H_FAILS+1)); }; }
h_assert_ne "$(cat "$H/out1/recipe-id")" "$(cat "$H/out2/recipe-id")" "recipe-id changes with the binary"
mkdir -p "$H/r2/packaging" "$H/r2/build" "$H/out3"
cp "$PK/render-recipe.sh" "$H/r2/packaging/"
cp "$H_REPO/build/msc.sh" "$H/r2/build/"
{ cat "$PK/recipe.in"; printf 'load-command  delete   rpath\n'; } > "$H/r2/packaging/recipe.in"
SHIPYARD_SCRIPTS="$H/shipyard" sh "$H/r2/packaging/render-recipe.sh" "$H/dd1" "$H/out3"
h_assert_ne "$(cat "$H/out1/recipe-id")" "$(cat "$H/out3/recipe-id")" "recipe-id changes with the recipe, the same drydock notwithstanding"
h_assert_eq "6" "$(wc -l < "$H/out1/requires" | tr -d ' ')" "requires has six lines"
h_assert_eq "$(ls -l "$H/out1/recipe" | cut -c1-10)" "$(ls -l "$H/out1/requires" | cut -c1-10)" "requires gets the same permissions as recipe, so every user can read it once installed"
h_assert_eq "avxemu https://github.com/Mavergreen/avxemu/releases/latest 20261207.1" "$(sed -n 1p "$H/out1/requires")" "avxemu line"
h_assert_eq "recaulk https://github.com/Mavergreen/recaulk/releases/latest 20261208.1" "$(sed -n 2p "$H/out1/requires")" "recaulk line"
h_assert_eq "libcxx22 https://github.com/Mavergreen/clang-22/releases/latest 22.1.8-mavericks.5" "$(sed -n 3p "$H/out1/requires")" "libcxx22 line"
h_assert_eq "icu https://github.com/Mavergreen/icu/releases/latest" "$(sed -n 4p "$H/out1/requires")" "icu line"
h_assert_eq "computer-use-macosx https://github.com/Mavergreen/computer-use-macosx/releases/latest 20261202.1" "$(sed -n 5p "$H/out1/requires")" "computer-use-macosx line"
h_assert_eq "agent-command-shims https://github.com/Mavergreen/agent-command-shims/releases/latest 20261214.2" "$(sed -n 6p "$H/out1/requires")" "agent-command-shims line"
h_assert_eq "$(cut -d' ' -f1 "$H/out1/requires" | tr '\n' ' ')claude-code " "$(sed -n 's/^  for pair in \(.*\); do$/\1/p' "$PK/install.sh" | tr ' ' '\n' | cut -d: -f1 | tr '\n' ' ')" "install.sh installs every required product, in requires order, then claude-code"
# spec: the standalone archive bundles each requirement packaging/claude-code.standalone-bundled names, so each must be one of `requires` and have a pin to fetch
h_assert_eq "6" "$(wc -l < "$PK/claude-code.standalone-bundled" | tr -d ' ')" "the bundled list names six requirements"
while read -r short dest; do
  h_assert_eq "deps/$short" "$dest" "$short is bundled under deps/$short"
  h_assert_eq "1" "$(cut -d' ' -f1 "$H/out1/requires" | grep -cx "$short")" "$short is one of requires"
  h_assert_ok test -s "$H_REPO/components/$short/version"
  h_assert_eq "1" "$(wc -l < "$H_REPO/components/$short/version" | tr -d ' ')" "$short's pin is one line"
  case "$(cat "$H_REPO/components/$short/version")" in
    */*|v*|*' '*) h_assert_eq "bare release tag" "$(cat "$H_REPO/components/$short/version")" "$short's pin is a bare release tag" ;;
  esac
done < "$PK/claude-code.standalone-bundled"
rc=0; out="$(render "$H/dd1" 2>&1)" || rc=$?
h_assert_eq "2" "$rc" "wrong argument count exits 2"
h_assert_contains "$out" "usage:" "wrong argument count prints usage"

mkdir "$H/shipyard2" "$H/out5"
printf 'earlier requires\n' > "$H/out5/requires"
cat > "$H/shipyard2/product-name.sh" <<'STUB'
#!/bin/sh
[ "$2" = avxemu ] || { echo "unregistered: $2" >&2; exit 1; }
echo avxemu
STUB
rc=0; out="$(SHIPYARD_SCRIPTS="$H/shipyard2" sh "$PK/render-recipe.sh" "$H/dd1" "$H/out5" 2>&1)" || rc=$?
h_assert_ne "0" "$rc" "an unregistered product fails"
h_assert_contains "$out" "unregistered" "an unregistered product says why"
h_assert_eq "earlier requires" "$(cat "$H/out5/requires")" "a failed render leaves the requires it found in place"
h_assert_eq "requires" "$(ls -A "$H/out5")" "and no temporary file"

if [ -x /usr/bin/python2.7 ]; then PY=/usr/bin/python2.7
elif command -v python3 >/dev/null 2>&1; then PY=python3
else PY=""; fi
if [ -n "$PY" ]; then
  rc=0
  out="$("$PY" - "$H_REPO/.github/renovate.json" 2>&1 <<'PYEOF'
import json, sys
c = json.load(open(sys.argv[1]))
m = [x for x in c["customManagers"] if x.get("depNameTemplate") == "Mavergreen/drydock"]
assert len(m) == 1, "no single drydock manager"
m = m[0]
assert m["managerFilePatterns"] == ["/^components/drydock/version$/"], m["managerFilePatterns"]
assert m["datasourceTemplate"] == "github-releases"
assert m["extractVersionTemplate"] == "^v(?<version>.+)$"
PYEOF
)" || rc=$?
  h_assert_eq "0" "$rc" "renovate.json parses and its drydock manager is right: $out"
else
  echo "SKIP: no python, so .github/renovate.json's drydock manager is not checked" >&2
fi

url() { printf 'file://%s' "$(printf %s "$1" | sed "s/%/%25/g; s/ /%20/g; s/#/%23/g; s/?/%3F/g")"; }
rel="$H/rel/v0.1.0"
mkdir -p "$rel"
comp() { fixture_component "$H/$1" "$2" "$H/$3"; }
mkdir -p "$H/pbase/usr/local/mavergreen/base" "$H/pdd/usr/local/mavergreen/drydock/bin" "$H/pother/usr/local/mavergreen/other"
: > "$H/pbase/usr/local/mavergreen/base/file"
: > "$H/pother/usr/local/mavergreen/other/file"
printf 'binary bytes\n' > "$H/pdd/usr/local/mavergreen/drydock/bin/drydock-macho-rewrite"
comp pbase dev.mavergreen.base pbase.pkg
comp pdd dev.mavergreen.drydock pdd.pkg
comp pother dev.mavergreen.other pother.pkg
fixture_product "$rel/drydock-0.1.0.pkg" --package "$H/pbase.pkg" --package "$H/pdd.pkg"
good="$(shasum -a 256 "$rel/drydock-0.1.0.pkg" | cut -d' ' -f1)"
export DRYDOCK_RELEASES="$(url "$H/rel")"

printf '%s  drydock-0.1.0.pkg\n' "$good" > "$rel/SHA256SUMS"
mkdir "$H/f1"
h_assert_ok sh "$PK/fetch-drydock.sh" 0.1.0 "$H/f1"
h_assert_ok test -x "$H/f1/drydock-macho-rewrite"
h_assert_eq "binary bytes" "$(cat "$H/f1/drydock-macho-rewrite")" "fetched bytes"
h_assert_eq "drydock-macho-rewrite" "$(ls -A "$H/f1")" "OUTDIR holds exactly the binary"

printf '%064d  drydock-0.1.0.pkg\n' 0 > "$rel/SHA256SUMS"
mkdir "$H/f2"
rc=0; out="$(sh "$PK/fetch-drydock.sh" 0.1.0 "$H/f2" 2>&1)" || rc=$?
h_assert_eq "1" "$rc" "wrong digest fails"
h_assert_contains "$out" "does not match" "mismatch message"
h_assert_eq "" "$(ls -A "$H/f2")" "nothing left in OUTDIR after a mismatch"

printf '%s  drydock-0.1.0.pkg.sig\n' "$good" > "$rel/SHA256SUMS"
mkdir "$H/f4"
rc=0; out="$(sh "$PK/fetch-drydock.sh" 0.1.0 "$H/f4" 2>&1)" || rc=$?
h_assert_eq "1" "$rc" "near-miss name fails"
h_assert_contains "$out" "not listed" "near-miss name is not listed"

printf '%s *drydock-0.1.0.pkg\n' "$good" > "$rel/SHA256SUMS"
mkdir "$H/f5"
h_assert_ok sh "$PK/fetch-drydock.sh" 0.1.0 "$H/f5"

printf '%s  other-asset\n' "$good" > "$rel/SHA256SUMS"
mkdir "$H/f3"
rc=0; out="$(sh "$PK/fetch-drydock.sh" 0.1.0 "$H/f3" 2>&1)" || rc=$?
h_assert_eq "1" "$rc" "unlisted asset fails"
h_assert_contains "$out" "not listed" "unlisted message"
h_assert_eq "" "$(ls -A "$H/f3")" "nothing left in OUTDIR when unlisted"

fixture_product "$rel/drydock-0.1.0.pkg" --package "$H/pbase.pkg" --package "$H/pother.pkg" >/dev/null 2>&1
printf '%s  drydock-0.1.0.pkg\n' "$(shasum -a 256 "$rel/drydock-0.1.0.pkg" | cut -d' ' -f1)" > "$rel/SHA256SUMS"
mkdir "$H/f6"
rc=0; out="$(sh "$PK/fetch-drydock.sh" 0.1.0 "$H/f6" 2>&1)" || rc=$?
h_assert_eq "1" "$rc" "a pkg without the drydock component fails"
h_assert_contains "$out" "dev.mavergreen.drydock" "the failure names the identifier"
h_assert_eq "" "$(ls -A "$H/f6")" "nothing left in OUTDIR without the component"

mkdir -p "$H/pddx/usr/local/mavergreen/drydock/bin"
printf 'another tool\n' > "$H/pddx/usr/local/mavergreen/drydock/bin/other-tool"
comp pddx dev.mavergreen.drydock pddx.pkg
fixture_product "$rel/drydock-0.1.0.pkg" --package "$H/pbase.pkg" --package "$H/pddx.pkg" >/dev/null 2>&1
printf '%s  drydock-0.1.0.pkg\n' "$(shasum -a 256 "$rel/drydock-0.1.0.pkg" | cut -d' ' -f1)" > "$rel/SHA256SUMS"
mkdir "$H/f7"
rc=0; out="$(sh "$PK/fetch-drydock.sh" 0.1.0 "$H/f7" 2>&1)" || rc=$?
h_assert_eq "1" "$rc" "a drydock component without drydock-macho-rewrite fails"
h_assert_contains "$out" "drydock-0.1.0.pkg component dev.mavergreen.drydock has no usr/local/mavergreen/drydock/bin/drydock-macho-rewrite" "and says which file it lacks"
h_assert_eq "" "$(ls -A "$H/f7")" "nothing left in OUTDIR without the binary"

DV="$(cat "$H_REPO/components/drydock/version")"
mkdir -p "$H/rel/v$DV"
fixture_product "$H/rel/v$DV/drydock-$DV.pkg" --package "$H/pbase.pkg" --package "$H/pdd.pkg" >/dev/null 2>&1
(cd "$H/rel/v$DV" && shasum -a 256 "drydock-$DV.pkg" > SHA256SUMS)
R="$H/repo"
mkdir -p "$R/build" "$R/components"
cp -R "$PK" "$H_REPO/tree" "$R/"
cp "$H_REPO/build/msc.sh" "$R/build/"
cp -R "$H_REPO/components/." "$R/components/"
# spec: INGREDIENTS.md "Conformance deviations" -- the stand-in libcxx22 has no libc++abi, so its install-name entry would excuse nothing
grep -v '^- standalone-install-name:deps/libcxx22/' "$H_REPO/INGREDIENTS.md" > "$R/INGREDIENTS.md"
printf 'license\n' > "$R/LICENSE"
printf 'readme\n' > "$R/README.md"
# spec: build-pkg.sh takes its --requires from the rendered requires, so a changed floor there reaches the pkg
sed '/^for entry in /s/avxemu>=20261207\.1/avxemu>=20261299.1/' "$PK/render-recipe.sh" > "$R/packaging/render-recipe.sh"
git -C "$R" init -q
git -C "$R" add -A
git -C "$R" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm fixture
mkdir -p "$H/sy" "$H/b/claude-code-updater.app"
cp "$H/shipyard/product-name.sh" "$H/sy/"
REAL_SHIPYARD=$SHIPYARD_SCRIPTS
cp "$REAL_SHIPYARD/mavericks_fetch.sh" "$H/sy/"
# platform: the checker's wrapper keeps the manifest build-standalone.sh hands it, which is gone once the build ends
cat > "$H/sy/check-standalone-archive.sh" <<STUB
#!/bin/sh
printf '%s\n' "\$*" > "$H/csa.log"
a=""; for x in "\$@"; do [ "\$a" != --plist ] || cp "\$x" "$H/csa.plist"; a=\$x; done
exec sh "$REAL_SHIPYARD/check-standalone-archive.sh" "\$@"
STUB
for f in pkg_read.sh stage_standalone.sh stage_pkg_from_archive.sh; do
  printf '#!/bin/sh\nexec sh "%s/%s" "$@"\n' "$REAL_SHIPYARD" "$f" > "$H/sy/$f"
done
# platform: stage_product.sh records its arguments and the root it was handed, which is the pkg's payload less the updater
cat > "$H/sy/stage_product.sh" <<STUB
#!/bin/sh
printf '%s\n' "\$*" > "$H/stage.log"
while [ \$# -gt 0 ]; do
  [ "\$1" != --stage ] || (cd "\$2" && find . \( -type f -o -type l \) | sed 's|^\./||' | LC_ALL=C sort) > "$H/staged.list"
  shift
done
STUB
printf '#!/bin/sh\n' > "$H/sy/build_component_pkg.sh"
printf '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" != --out ] || : > "$2"; shift; done\n' > "$H/sy/set_install_floor.sh"
# platform: scripts, not host Mach-O files: a modern host's binaries fail the archive's 10.9 pin
for p in avxemu:lib/libavxemu.dylib recaulk:lib/libRecaulkSystem.dylib libcxx22:lib/libc++.1.dylib icu:lib/libicucore.dylib computer-use-macosx:bin/computer-use-macosx agent-command-shims:bin/sed; do
  mkdir -p "$H/bundles/${p%%:*}/$(dirname "${p#*:}")"
  printf '%s\n' "${p%%:*}" > "$H/bundles/${p%%:*}/${p#*:}"
  : > "$H/bundles/${p%%:*}/mavergreen.plist"
done
V=20261010.1
SAN="claude-code-$V-macos-x86_64.tar.gz"
bs() { SHIPYARD_SCRIPTS="$H/sy" CC_STANDALONE_BUNDLES="$H/bundles" sh "$R/packaging/build-standalone.sh" "$V" "$1"; }
bp() { SHIPYARD_SCRIPTS="$H/sy" sh "$R/packaging/build-pkg.sh" "$H/b" "$V" "$H/pkgout/cc.pkg" "$1"; }
rc=0; sa="$(bs "$H/saout" 2>"$H/bs.err")" || rc=$?
h_assert_eq 0 "$rc" "build-standalone runs with the bundles stood in: $(cat "$H/bs.err")"
h_assert_eq "$H/saout/$SAN" "$sa" "build-standalone prints the archive's path, and only that"
case "$(cat "$H/bs.err")" in *uncommitted*) h_assert_eq "no warning" "$(cat "$H/bs.err")" "a committed tree/ draws no warning" ;; esac
tar -tzf "$H/saout/$SAN" 2>/dev/null | sed 's|/$||' | LC_ALL=C sort > "$H/sa.list" || :
has() { h_assert_eq 1 "$(grep -cx "claude-code-$V/$1" "$H/sa.list")" "the archive holds $1"; }
has bin/claude
has libexec/drydock-macho-rewrite
for f in recipe recipe-id requires version settings.json mcp-config.json claude-env.sh; do has "share/claude-code/$f"; done
has share/doc/claude-code/LICENSE
has share/doc/claude-code/README.md
has deps/avxemu/lib/libavxemu.dylib
has deps/recaulk/lib/libRecaulkSystem.dylib
has deps/libcxx22/lib/libc++.1.dylib
has deps/icu/lib/libicucore.dylib
has deps/computer-use-macosx/bin/computer-use-macosx
has deps/agent-command-shims/bin/sed
h_assert_eq 0 "$(grep -c 'mavergreen\.plist$' "$H/sa.list" || :)" "the archive holds no product manifest, its own or a bundle's"
h_assert_eq 0 "$(grep -c '/libexec/mavergreen' "$H/sa.list" || :)" "the archive holds no pkg-only uninstall hook"
h_assert_eq 0 "$(grep -vc "^claude-code-$V\(/\|\$\)" "$H/sa.list" || :)" "everything is under claude-code-$V/"
mkdir "$H/sax"
tar -xzf "$H/saout/$SAN" -C "$H/sax" 2>/dev/null || :
h_assert_eq "$V" "$(cat "$H/sax/claude-code-$V/share/claude-code/version" 2>/dev/null)" "the archive says its version"
h_assert_eq "$(cat "$H/sax/claude-code-$V/share/claude-code/recipe" "$H/sax/claude-code-$V/libexec/drydock-macho-rewrite" 2>/dev/null | shasum -a 256 | cut -d' ' -f1)" \
  "$(cat "$H/sax/claude-code-$V/share/claude-code/recipe-id" 2>/dev/null)" "the archive's recipe-id is sha256 of its recipe and its drydock"
# spec: shipyard scripts/check-standalone-archive.sh -- given the requires in --plist, a bundled requirement's dylib may keep its own product's install name
h_assert_contains "$(cat "$H/csa.log" 2>/dev/null)" "--repo $R --plist " "build-standalone checks the archive against this repo and a manifest of its requires"
h_assert_eq "avxemu>=20261299.1 recaulk>=20261208.1 libcxx22>=22.1.8-mavericks.5 icu computer-use-macosx>=20261202.1 agent-command-shims>=20261214.2" \
  "$(sed -n 's|^ *<string>\(.*\)</string>$|\1|p' "$H/csa.plist" 2>/dev/null | sed 1d | sed 's/&gt;/>/g' | tr '\n' ' ' | sed 's/ $//')" "the manifest requires what the archive's requires names, in order"
rc=0; out="$(sh "$REAL_SHIPYARD/check-standalone-archive.sh" --repo "$R" "$H/saout/$SAN" 2>&1)" || rc=$?
h_assert_eq 0 "$rc" "check-standalone-archive.sh accepts the archive: $out"

rc=0; out="$(bp "$sa" 2>&1)" || rc=$?
h_assert_eq 0 "$rc" "build-pkg derives the pkg from the archive: $out"
h_assert_ok test -f "$H/pkgout/cc.pkg"
h_assert_contains "$(cat "$H/stage.log" 2>/dev/null)" "--slim-host libexec/drydock-macho-rewrite" "the bundled universal patcher is slimmed to the install host"
h_assert_contains "$(cat "$H/stage.log" 2>/dev/null)" "--version $V --requires avxemu>=20261299.1 --requires recaulk>=20261208.1 --requires libcxx22>=22.1.8-mavericks.5 --requires icu --requires computer-use-macosx>=20261202.1 --requires agent-command-shims>=20261214.2 --preinstall-hook " "build-pkg requires exactly the products render-recipe lists, in its order"
# spec: packaging/build-pkg.sh -- the pkg installs what it did before the archive: tree/ as committed, the drydock, the rendered recipe, and the docs
{ git -C "$R" ls-files tree | sed 's|^tree/||'
  printf '%s\n' libexec/drydock-macho-rewrite share/claude-code/recipe share/claude-code/recipe-id share/claude-code/requires \
    share/doc/claude-code/LICENSE share/doc/claude-code/README.md
} | sed 's|^|usr/local/mavergreen/claude-code/|' | LC_ALL=C sort > "$H/want.list"
rc=0; d="$(diff "$H/want.list" "$H/staged.list" 2>&1)" || rc=$?
h_assert_eq 0 "$rc" "the pkg's payload is what it was before the archive, without deps/: $d"
mkdir -p "$H/bad"
cp "$sa" "$H/bad/claude-code-20261010.2-macos-x86_64.tar.gz"
rc=0; out="$(bp "$H/bad/claude-code-20261010.2-macos-x86_64.tar.gz" 2>&1)" || rc=$?
h_assert_eq 1 "$rc" "an archive of another version is refused"
h_assert_contains "$out" "is not $SAN" "and build-pkg says why"

# spec: INGREDIENTS.md "Bundled" -- each requirement comes from its own pinned macOS standalone archive, never its pkg
cat > "$H/sy/fetch_product_tar.sh" <<STUB
#!/bin/sh
printf '%s\n' "\$*" >> "$H/fetch.log"
case "\$*" in "--platform macos-universal --thin x86_64 libcxx22 "*) shift 2 ;; "--platform macos-x86_64 libcxx22 "*) false ;; "--platform macos-x86_64 "*) ;; *) false ;; esac || { echo "not a macOS standalone archive: \$*" >&2; exit 2; }
rm -rf "\$5"; mkdir -p "\$5"; cp -Rp "$H/bundles/\$3/." "\$5/"; rm -f "\$5/mavergreen.plist"
# platform: fetch_product_tar.sh stamps each tree it verifies with these two files (product-tar.py)
: > "\$5/.mavergreen-archive-sha256"; : > "\$5/.mavergreen-tree-verified"; printf '%s\n' "\$5"
STUB
printf '#!/bin/sh\necho "fetch_product_pkg: not for the archive" >&2; exit 1\n' > "$H/sy/fetch_product_pkg.sh"
rc=0; sa3="$(SHIPYARD_SCRIPTS="$H/sy" sh "$R/packaging/build-standalone.sh" "$V" "$H/saout3" 2>"$H/bs.err")" || rc=$?
h_assert_eq 0 "$rc" "build-standalone fetches each requirement's standalone archive: $(cat "$H/bs.err")"
want=""
while read -r short _p; do case "$short" in libcxx22) p='macos-universal --thin x86_64' ;; *) p=macos-x86_64 ;; esac; want="$want--platform $p $short $(cat "$R/components/$short/version") "; done < "$R/packaging/claude-code.standalone-bundled"
h_assert_eq "$want" "$(sed 's/ [^ ]*$//' "$H/fetch.log" 2>/dev/null | tr '\n' ' ')" "one macOS standalone archive per bundled requirement, at its pin, in list order"
tar -tzf "${sa3:-/dev/null}" 2>/dev/null | sed 's|/$||' > "$H/sa3.list" || :
h_assert_eq 1 "$(grep -cx "claude-code-$V/deps/recaulk/lib/libRecaulkSystem.dylib" "$H/sa3.list")" "a fetched archive's tree lands under deps/SHORT"
h_assert_eq 0 "$(grep -c '/\.mavergreen-' "$H/sa3.list" || :)" "the fetcher's verification stamps stay out of the archive"
printf '# a local edit\n' >> "$R/tree/bin/claude"
: > "$R/tree/untracked"
rc=0; sa2="$(bs "$H/saout2" 2>"$H/bs.err")" || rc=$?
h_assert_eq 0 "$rc" "a tree/ with uncommitted changes still builds"
h_assert_contains "$(cat "$H/bs.err")" "build-standalone: tree/ has uncommitted changes, which this archive leaves out (it stages tree/ as committed at HEAD)" "and warns that they are not in the archive, nor the pkg derived from it"
h_assert_eq 0 "$(tar -tzf "$sa2" 2>/dev/null | grep -c untracked || :)" "an untracked file in tree/ stays out of the archive"
h_done
