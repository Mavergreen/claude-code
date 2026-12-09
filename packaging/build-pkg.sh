#!/bin/sh
# platform: host-agnostic -- shipyard's stage_pkg_from_archive.sh, stage_product.sh, build_component_pkg.sh and set_install_floor.sh run on any host
#   usage: build-pkg.sh BUILD-DIR VERSION OUT.pkg STANDALONE-ARCHIVE
#          The pkg is derived from the standalone archive build-standalone.sh made for VERSION:
#          shipyard's stage_pkg_from_archive.sh checks it, drops the requirements it bundles under
#          deps/ (the pkg requires their products instead, each --requires read from the archive's
#          share/claude-code/requires) and adds tree/libexec/mavergreen as committed at HEAD. The
#          result is what the pkg installed before the archive: tree/, the pinned drydock, the
#          rendered recipe and the docs under /usr/local/mavergreen/claude-code. With BUILD-DIR's
#          updater it is wrapped in a 10.9.5-floored product archive at OUT.pkg.
set -eu
U="usage: build-pkg.sh BUILD-DIR VERSION OUT.pkg STANDALONE-ARCHIVE"
[ $# -eq 4 ] || { echo "$U" >&2; exit 2; }
B=$1
V=$2
OUT=$3
SA=$4
REPO=$(cd "$(dirname "$0")/.." && pwd)
# spec: shipyard scripts/source-date-epoch.sh -- the pkg's mtime is this repo's commit time
export MAVERICKS_ROOT="${MAVERICKS_ROOT:-$REPO}"
die() { echo "build-pkg: $*" >&2; exit 1; }
. "$REPO/build/msc.sh"
SHIPYARD=$SHIPYARD_SCRIPTS
[ -d "$B/claude-code-updater.app" ] || die "no updater; configure with -DCLAUDE_CODE_BUILD_UPDATER=ON"
[ "${SA##*/}" = "claude-code-$V-macos-x86_64.tar.gz" ] || die "$SA is not claude-code-$V-macos-x86_64.tar.gz"
[ -f "$SA" ] || die "no standalone archive at $SA"
work=$(mktemp -d "${TMPDIR:-/tmp}/claude-code-pkg.XXXXXX")
trap 'rm -rf "$work"' EXIT
ROOT=$work/root
T=$ROOT/usr/local/mavergreen/claude-code
mkdir -p "$ROOT"
if command -v git >/dev/null 2>&1 && git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  git -C "$REPO" archive -o "$work/hooks.tar" HEAD tree/libexec/mavergreen
  tar -xf "$work/hooks.tar" -C "$work"
  rm -f "$work/hooks.tar"
else
  mkdir -p "$work/tree/libexec"
  cp -Rp "$REPO/tree/libexec/mavergreen" "$work/tree/libexec/"
fi
# spec: render-recipe.sh -- the requires the archive was rendered with are the pkg's --requires, in their order
tar -xzf "$SA" -C "$work" "claude-code-$V/share/claude-code/requires" || die "$SA holds no share/claude-code/requires"
set --
while read -r short _url min || [ -n "$short" ]; do
  [ -n "$short" ] || continue
  set -- "$@" --requires "$short${min:+>=$min}"
done < "$work/claude-code-$V/share/claude-code/requires"
[ $# -gt 0 ] || die "the archive's share/claude-code/requires names no product"
REQS="$*"
sh "$SHIPYARD/stage_pkg_from_archive.sh" --repo "$REPO" "$@" \
  --pkg-only "$work/tree/libexec/mavergreen=libexec/mavergreen" \
  "$SA" "$REPO/packaging/claude-code.standalone-bundled" "$ROOT" >&2
[ "$(tr -d '[:space:]' < "$T/share/claude-code/version")" = "$V" ] || die "the archive's share/claude-code/version is not $V"
# spec: patch.sh cc_requires_stamp -- only bundled requirements read the version file; the pkg's are
#       installed products with manifests, so it installs no version file, as before the archive
rm -f "$T/share/claude-code/version"
find "$ROOT" -name '._*' -delete
# shellcheck disable=SC2086
set -- $REQS
sh "$SHIPYARD/stage_product.sh" --stage "$ROOT" --product claude-code --name "Mavericks Claude Code" \
  --slim-host libexec/drydock-macho-rewrite --version "$V" "$@" \
  --preinstall-hook "$REPO/packaging/preinstall-hook.sh" --postinstall-hook "$REPO/packaging/postinstall-hook.sh" \
  --scripts-out "$work/scripts" --updater-app "$B/claude-code-updater.app"
sh "$SHIPYARD/build_component_pkg.sh" --root "$ROOT" --identifier dev.mavergreen.claude-code \
  --version "$V" --install-location / --scripts "$work/scripts" --out "$work/claude-code-component.pkg" >&2
mkdir -p "$(dirname "$OUT")"
sh "$SHIPYARD/set_install_floor.sh" --identifier dev.mavergreen.claude-code --title "Claude Code for Mavericks" \
  --component "$work/claude-code-component.pkg" --out "$OUT" --require-scripts --host-arch x86_64 >&2
echo "built $OUT"
