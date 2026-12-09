#!/bin/sh
# platform: macOS-only -- the launcher patches Claude Code for Mac OS X 10.9 with drydock-macho-rewrite

# spec: tests/patch-test.sh -- a patched copy's key covers the recipe as rendered for this tree and the
#       drydock that applies it. A pkg and an archive launcher share state/, so the key and drydock each
#       take a fresh rendering rather than state/rendered/recipe, which the other may be rewriting.
# platform: hashing drydock takes about 50 ms on a 10.9 Mac, so a launcher sets CC_RECIPE_KEY once,
#           unexported, and every later call in that process returns it
cc_recipe_key() {
  if [ -n "${CC_RECIPE_KEY-}" ]; then printf '%s\n' "$CC_RECIPE_KEY"; return 0; fi
  _cc_kd="$CC_TREE/libexec/drydock-macho-rewrite"
  cc_rendered recipe >/dev/null || cc_die "could not render $CC_TREE/share/claude-code/recipe into $CC_STATE/rendered"
  [ -f "$_cc_kd" ] || cc_die "missing $_cc_kd"
  { cc_render "$CC_TREE/share/claude-code/recipe" && cat "$_cc_kd"; } | shasum -a 256 | cut -c1-16
}

cc_entry() {
  _cc_ek="$(cc_recipe_key)" || return 1
  printf '%s/%s-%s-%s/claude\n' "$CC_CACHE" "$1" "$(cc_flavour)" "$_cc_ek"
}

cc_entry_version() {
  _cc_ev="${1%/claude}"
  _cc_ev="${_cc_ev##*/}"
  _cc_ev="${_cc_ev%-*}"
  printf '%s\n' "${_cc_ev%-*}"
}

# platform: the patched copy depends on every required product: drydock's announce-colliding
#           reads libcxx22's bytes, and the start check runs against all of them. So an entry
#           records their installed mavergreen.plists, in requires order, and a changed product
#           rebuilds it once at the next launch and retries a version that did not start.
# spec: tests/patch-test.sh -- a bundled requirement without a plist is fixed per release, so the
#       archive's version stands in
cc_requires_stamp() (
  set --
  while read -r _cc_qs _cc_qrest || [ -n "$_cc_qs" ]; do
    [ -n "$_cc_qs" ] || continue
    _cc_qp="$(cc_product_dir "$_cc_qs")/mavergreen.plist"
    if [ -f "$_cc_qp" ] || [ ! -d "$CC_TREE/deps/$_cc_qs" ]; then set -- "$@" "$_cc_qp"
    else set -- "$@" "$CC_TREE/share/claude-code/version"; fi
  done < "$CC_TREE/share/claude-code/requires"
  [ $# -eq 0 ] || cat "$@" 2>/dev/null
  :
)

cc_requires_key() { cc_requires_stamp | shasum -a 256 | cut -d' ' -f1; }

cc_build() {
  _cc_bv="$1"
  _cc_be="$(cc_entry "$_cc_bv")" || exit 1
  _cc_bs="$(dirname "$_cc_be")/requires.stamp"
  if [ -f "$_cc_be" ] && cc_requires_stamp | cmp -s - "$_cc_bs"; then return 0; fi
  # spec: tests/patch-test.sh -- a version whose patched copy did not start, with this recipe and
  #       these products, falls back at once rather than being patched on every launch
  _cc_bf="$CC_STATE/failed/$(basename "$(dirname "$_cc_be")")"
  _cc_bq="$(cc_requires_key)"
  if [ -f "$_cc_bf" ]; then
    _cc_bfq=""
    IFS= read -r _cc_bfq < "$_cc_bf" || :
    if [ "$_cc_bfq" = "$_cc_bq" ]; then
      tail -n +2 "$_cc_bf" > "$CC_STATE/last-patch-error" 2>/dev/null || :
      return 5
    fi
  fi
  _cc_vr=0
  cc_verified "$_cc_bv" || _cc_vr=$?
  case "$_cc_vr" in
    0) ;;
    1) rm -f "$CC_VERSIONS/$_cc_bv"
       (cc_fetch "$_cc_bv") || return 2 ;;
    3) return 4 ;;
    *) return 2 ;;
  esac
  _cc_bd="$(dirname "$_cc_be")"
  mkdir -p "$CC_STATE" || return 3
  mkdir -p "$_cc_bd" || { echo "could not create $_cc_bd" > "$CC_STATE/last-patch-error"; return 3; }
  find "$_cc_bd" -name 'claude.*' -type f -mmin +60 -exec rm -f {} + 2>/dev/null
  _cc_bt="$(mktemp "$_cc_bd/claude.$$.XXXXXX")" || { echo "could not create a temporary file in $_cc_bd" > "$CC_STATE/last-patch-error"; return 3; }
  if ! cc_render "$CC_TREE/share/claude-code/recipe" > "$_cc_bt.recipe"; then
    echo "could not render $CC_TREE/share/claude-code/recipe" > "$CC_STATE/last-patch-error"
    rm -f "$_cc_bt" "$_cc_bt.recipe"
    return 3
  fi
  if ! "$CC_TREE/libexec/drydock-macho-rewrite" "$CC_VERSIONS/$_cc_bv" "$_cc_bt" \
      < "$_cc_bt.recipe" > "$_cc_bt.log" 2>&1; then
    mv -f "$_cc_bt.log" "$CC_STATE/last-patch-error"
    rm -f "$_cc_bt" "$_cc_bt.log" "$_cc_bt.recipe"
    return 3
  fi
  rm -f "$_cc_bt.log" "$_cc_bt.recipe"
  if ! chmod +x "$_cc_bt"; then
    echo "could not install the patched copy as $_cc_be" > "$CC_STATE/last-patch-error"
    rm -f "$_cc_bt"
    return 3
  fi
  # platform: a copy drydock patched cleanly can still refuse to start on 10.9, as 2.1.339 did
  #           (avxemu, the build id, getsegmentdata). Run it once before it becomes the entry, so
  #           the fallback below covers that too; perl's alarm survives the exec and ends a hang.
  _cc_sr=0
  perl -e 'alarm shift; exec {$ARGV[0]} @ARGV or die "$!\n"' 120 "$_cc_bt" --version \
    < /dev/null > "$_cc_bt.log" 2>&1 || _cc_sr=$?
  if [ "$_cc_sr" -ne 0 ]; then
    { echo "the patched copy of Claude Code $_cc_bv exited $_cc_sr running --version:"
      cat "$_cc_bt.log"; } > "$CC_STATE/last-patch-error"
    rm -f "$_cc_bt" "$_cc_bt.log"
    if mkdir -p "$CC_STATE/failed"; then
      { printf '%s\n' "$_cc_bq"; cat "$CC_STATE/last-patch-error"; } > "$_cc_bf.$$" &&
        mv -f "$_cc_bf.$$" "$_cc_bf" || rm -f "$_cc_bf.$$"
    fi
    return 5
  fi
  rm -f "$_cc_bt.log"
  if ! mv -f "$_cc_bt" "$_cc_be"; then
    echo "could not install the patched copy as $_cc_be" > "$CC_STATE/last-patch-error"
    rm -f "$_cc_bt"
    return 3
  fi
  cc_requires_stamp > "$_cc_bs.$$" && mv -f "$_cc_bs.$$" "$_cc_bs" || rm -f "$_cc_bs.$$"
  rm -f "$_cc_bf"
  return 0
}

cc_cached_newest() {
  _cc_ck="$(cc_flavour)-$(cc_recipe_key)"
  _cc_cb=""
  for _cc_ce in "$CC_CACHE"/*-"$_cc_ck"/claude; do
    [ -f "$_cc_ce" ] || continue
    _cc_cn="${_cc_ce%/claude}"
    _cc_cn="${_cc_cn##*/}"
    _cc_cn="${_cc_cn%-"$_cc_ck"}"
    cc_is_version "$_cc_cn" || continue
    if [ -z "$_cc_cb" ] || cc_ver_gt "$_cc_cn" "$_cc_cb"; then _cc_cb="$_cc_cn"; fi
  done
  [ -z "$_cc_cb" ] || printf '%s\n' "$_cc_cb"
}

cc_runnable() {
  _cc_rv="$1"
  _cc_rr=0
  cc_recipe_key >/dev/null || exit 1
  cc_build "$_cc_rv" || _cc_rr=$?
  if [ "$_cc_rr" -eq 0 ]; then
    cc_entry "$_cc_rv"
    return 0
  fi
  if [ "$_cc_rr" -eq 4 ]; then
    _cc_why="Claude Code $_cc_rv is not published at $CC_CDN"
    _cc_rl="$(cc_latest 2>/dev/null)" || _cc_rl=""
    if [ -n "$_cc_rl" ] && [ "$_cc_rl" != "$_cc_rv" ]; then
      cc_note "$_cc_why; running the latest, $_cc_rl"
      cc_runnable "$_cc_rl"
      return
    fi
  elif [ "$_cc_rr" -eq 5 ]; then
    _cc_why="the patched Claude Code $_cc_rv does not start (see $CC_STATE/last-patch-error)"
  elif [ "$_cc_rr" -eq 2 ]; then
    _cc_why="could not verify Claude Code $_cc_rv while offline"
  else
    _cc_why="could not patch Claude Code $_cc_rv (see $CC_STATE/last-patch-error)"
  fi
  _cc_ro="$(cc_cached_newest)"
  [ -n "$_cc_ro" ] || cc_die "cannot run Claude Code $_cc_rv: $_cc_why"
  cc_note "$_cc_why; running $_cc_ro"
  cc_entry "$_cc_ro"
}
