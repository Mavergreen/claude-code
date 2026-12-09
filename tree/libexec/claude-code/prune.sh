#!/bin/sh
# platform: macOS-only -- the launcher owns the version cleanup Anthropic's updater skips on 10.9

cc_prune() {
  cc_is_version "${1-}" || return 0
  _cc_pr="$1"
  _cc_ptop="$1"
  _cc_pch=""
  if cc_is_version "${2-}"; then
    _cc_pch="$2"
    if cc_ver_gt "$2" "$1"; then _cc_ptop="$2"; fi
  fi
  _cc_pp=""
  _cc_pi="$(cc_installed)"
  for _cc_pv in $_cc_pi; do
    if cc_ver_gt "$_cc_pr" "$_cc_pv"; then
      if [ -z "$_cc_pp" ] || cc_ver_gt "$_cc_pv" "$_cc_pp"; then _cc_pp="$_cc_pv"; fi
    fi
  done
  _cc_keep=" $_cc_pr $_cc_pp $_cc_pch "
  for _cc_pv in $_cc_pi; do
    if cc_ver_gt "$_cc_pv" "$_cc_ptop"; then _cc_keep="$_cc_keep$_cc_pv "; fi
  done
  for _cc_pv in $_cc_pi; do
    case "$_cc_keep" in *" $_cc_pv "*) continue ;; esac
    rm -f "$CC_VERSIONS/$_cc_pv" "$CC_STATE/verified/$_cc_pv" 2>/dev/null || :
  done
  _cc_pk="$(cc_recipe_key 2>/dev/null)" || return 0
  _cc_pf="$(cc_flavour)"
  _cc_pk="$_cc_pf-$_cc_pk"
  for _cc_pd in "$CC_CACHE"/*; do
    [ -d "$_cc_pd" ] && [ ! -L "$_cc_pd" ] || continue
    _cc_pn="${_cc_pd##*/}"
    case "$_cc_pn" in
      *-pkg-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
      *-standalone-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
      *) continue ;;
    esac
    _cc_pe="${_cc_pn%-*}"
    _cc_pc="${_cc_pe##*-}-${_cc_pn##*-}"
    _cc_pe="${_cc_pe%-*}"
    # spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- the other flavour's copies are not this launcher's to prune
    [ "${_cc_pc%%-*}" = "$_cc_pf" ] || continue
    cc_is_version "$_cc_pe" || continue
    case "$_cc_keep" in *" $_cc_pe "*) [ "$_cc_pc" != "$_cc_pk" ] || continue ;; esac
    cc_unheld "$_cc_pd/claude" || continue
    rm -rf "$_cc_pd" 2>/dev/null || :
  done
  return 0
}

# spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- a rendered dir is stale only when the tree it was rendered for (its tree file) is gone; one with no tree file predates that, as do the flat files
cc_prune_rendered() {
  [ -n "${CC_RENDERED_DIR-}" ] || return 0
  _cc_rr="$CC_STATE/rendered"
  for _cc_rn in recipe settings.json mcp-config.json; do
    if [ -f "$_cc_rr/$_cc_rn" ] && [ ! -L "$_cc_rr/$_cc_rn" ]; then rm -f "$_cc_rr/$_cc_rn" 2>/dev/null || :; fi
  done
  for _cc_rd in "$_cc_rr"/*; do
    [ -d "$_cc_rd" ] && [ ! -L "$_cc_rd" ] || continue
    [ "$_cc_rd" != "$CC_RENDERED_DIR" ] || continue
    case "${_cc_rd##*/}" in
      pkg-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
      standalone-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
      *) continue ;;
    esac
    _cc_rt=""
    if [ -f "$_cc_rd/tree" ]; then IFS= read -r _cc_rt < "$_cc_rd/tree" || :; fi
    if [ -n "$_cc_rt" ] && [ -d "$_cc_rt" ]; then continue; fi
    rm -rf "$_cc_rd" 2>/dev/null || :
  done
  return 0
}

cc_unheld() {
  [ -e "$1" ] || [ -L "$1" ] || return 0
  CC_LSOF="${CC_LSOF:-/usr/sbin/lsof}"
  [ -f "$CC_LSOF" ] && [ -x "$CC_LSOF" ] || return 1
  _cc_uo="$("$CC_LSOF" -a -c claude -w -t "$1" 2>&1)"
  [ "$?" -eq 1 ] && [ -z "$_cc_uo" ]
}
