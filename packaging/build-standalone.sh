#!/bin/sh
# platform: host-agnostic -- shipyard's stage_standalone.sh, fetch_product_tar.sh (with python3) and check-standalone-archive.sh run on any host
#   usage: build-standalone.sh VERSION OUT-DIR
#          The standalone archive, the release's primary form: OUT-DIR/claude-code-VERSION-macos-x86_64.tar.gz,
#          whose path it prints. VERSION is the release's YYYYMMDD.N. It holds tree/ as committed at
#          HEAD (the launcher), less the pkg-only libexec/mavergreen, plus the pinned drydock, the
#          rendered recipe, recipe-id and requires, share/claude-code/version, the LICENSE and README,
#          and each requirement packaging/claude-code.standalone-bundled names, unpacked from that
#          product's own macOS standalone archive at its pin (components/SHORT/version). Unpacked anywhere,
#          it runs Claude Code with nothing else from Mavergreen. build-pkg.sh derives the pkg from it.
#          CC_STANDALONE_BUNDLES=DIR takes each SHORT's tree from DIR/SHORT instead of its release (the tests).
set -eu
U="usage: build-standalone.sh VERSION OUT-DIR"
[ $# -eq 2 ] || { echo "$U" >&2; exit 2; }
V=$1
OUTDIR=$2
REPO=$(cd "$(dirname "$0")/.." && pwd)
# spec: shipyard scripts/source-date-epoch.sh -- the archive's mtime is this repo's commit time
export MAVERICKS_ROOT="${MAVERICKS_ROOT:-$REPO}"
die() { echo "build-standalone: $*" >&2; exit 1; }
. "$REPO/build/msc.sh"
printf '%s\n' "$V" | grep -Eq '^[0-9]{8}\.[1-9][0-9]*$' || die "version '$V' is not YYYYMMDD.N"
work=$(mktemp -d "${TMPDIR:-/tmp}/claude-code-standalone.XXXXXX")
trap 'rm -rf "$work"' EXIT
ROOT=$work/root
T=$ROOT/usr/local/mavergreen/claude-code
install -d "$T" "$T/libexec" "$T/share/claude-code" "$T/share/doc/claude-code"
if command -v git >/dev/null 2>&1 && git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  if [ -n "$(git -C "$REPO" status --porcelain -- tree)" ]; then
    echo "build-standalone: tree/ has uncommitted changes, which this archive leaves out (it stages tree/ as committed at HEAD)" >&2
  fi
  git -C "$REPO" archive -o "$work/tree.tar" HEAD tree
  tar -xf "$work/tree.tar" -C "$work"
  rm -f "$work/tree.tar"
  cp -Rp "$work/tree/." "$T/"
  rm -rf "$work/tree"
else
  echo "build-standalone: no git here; staging tree/ as it is on disk, tracked or not" >&2
  cp -Rp "$REPO/tree/." "$T/"
fi
# spec: shipyard scripts/derive_pkg_tree.sh -- the uninstall hook names the install location; only the pkg carries it
rm -rf "$T/libexec/mavergreen"
sh "$REPO/packaging/fetch-drydock.sh" "$(cat "$REPO/components/drydock/version")" "$T/libexec" >&2
sh "$REPO/packaging/render-recipe.sh" "$T/libexec/drydock-macho-rewrite" "$T/share/claude-code"
cp "$REPO/LICENSE" "$REPO/README.md" "$T/share/doc/claude-code/"
# spec: tests/patch-test.sh -- the requires stamp reads this for each bundled requirement, which has no manifest
printf '%s\n' "$V" > "$T/share/claude-code/version"
while read -r short path || [ -n "$short" ]; do
  [ -n "$short" ] || continue
  if [ -n "${CC_STANDALONE_BUNDLES:-}" ]; then
    [ -d "$CC_STANDALONE_BUNDLES/$short" ] || die "no $short in CC_STANDALONE_BUNDLES ($CC_STANDALONE_BUNDLES)"
    src="$CC_STANDALONE_BUNDLES/$short"
  else
    pin="$REPO/components/$short/version"
    [ -f "$pin" ] || die "no components/$short/version to bundle $short from"
    src="$work/fetched/$short"
    mkdir -p "$work/fetched"
    # spec: INGREDIENTS.md "Bundled" -- each requirement's own standalone archive, never its pkg
    # platform: libcxx22's standalone archive is universal; this one ships x86_64 only
    case "$short" in libcxx22) set -- --platform macos-universal --thin x86_64 ;; *) set -- --platform macos-x86_64 ;; esac
    sh "$SHIPYARD_SCRIPTS/fetch_product_tar.sh" "$@" "$short" "$(tr -d '[:space:]' < "$pin")" "$src" >/dev/null
  fi
  mkdir -p "$T/$path"
  cp -Rp "$src/." "$T/$path/"
  # platform: fetch_product_tar.sh stamps the tree it verified (product-tar.py); a stand-in bundle may carry a manifest
  rm -f "$T/$path/mavergreen.plist" "$T/$path/.mavergreen-archive-sha256" "$T/$path/.mavergreen-tree-verified"
done < "$REPO/packaging/claude-code.standalone-bundled"
find "$ROOT" -name '._*' -delete
mkdir -p "$OUTDIR"
OUT=$OUTDIR/claude-code-$V-macos-x86_64.tar.gz
sh "$SHIPYARD_SCRIPTS/stage_standalone.sh" "$ROOT" claude-code "$V" x86_64 "$OUT" >&2
# spec: shipyard scripts/check-standalone-archive.sh -- a manifest of the requires, as stage_pkg_from_archive.sh
#       writes one, lets a bundled requirement's dylib keep its own product's install name; the bundled
#       list is the checker's default, packaging/claude-code.standalone-bundled
{
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n'
  printf '  <key>product</key>\n  <string>claude-code</string>\n  <key>requires</key>\n  <array>\n'
  while read -r short _url min || [ -n "$short" ]; do
    [ -n "$short" ] || continue
    printf '    <string>%s</string>\n' "$short${min:+&gt;=$min}"
  done < "$T/share/claude-code/requires"
  printf '  </array>\n</dict>\n</plist>\n'
} > "$work/mavergreen.plist"
sh "$SHIPYARD_SCRIPTS/check-standalone-archive.sh" --repo "$REPO" --plist "$work/mavergreen.plist" "$OUT" >&2 \
  || { rm -f "$OUT"; die "check-standalone-archive.sh refused $OUT"; }
echo "$OUT"
