#!/bin/sh
# platform: macOS-only -- the old per-user files lived in ~/Library; hosts without them have nothing to move

cc_migrate() {
  _cc_mo="$HOME/Library/Application Support/dev.mavergreen.claude-code"
  _cc_mc="$HOME/Library/Caches/dev.mavergreen.claude-code"
  _cc_mm=""
  if [ -d "$_cc_mo" ] && [ ! -L "$_cc_mo" ]; then
    mkdir -p "$CC_STATE" || return 0
    for _cc_me in "$_cc_mo"/* "$_cc_mo"/.[!.]* "$_cc_mo"/..?*; do
      [ -e "$_cc_me" ] || [ -L "$_cc_me" ] || continue
      _cc_mn="${_cc_me##*/}"
      if [ -e "$CC_STATE/$_cc_mn" ] || [ -L "$CC_STATE/$_cc_mn" ]; then
        # spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- an entry of that name was already in state, so the old one is redundant
        rm -rf "$_cc_me" 2>/dev/null || :
        continue
      fi
      # platform: mv across volumes is copy-then-delete, and an interruption can leave either half partial; copy to a temporary name, rename it into place, and only then delete the original, so a leftover temporary is always partial or redundant
      _cc_mt="$CC_STATE/.migrating.$_cc_mn"
      rm -rf "$_cc_mt" 2>/dev/null || :
      if cp -pPR "$_cc_me" "$_cc_mt" 2>/dev/null && [ ! -e "$CC_STATE/$_cc_mn" ] && [ ! -L "$CC_STATE/$_cc_mn" ] && mv "$_cc_mt" "$CC_STATE/$_cc_mn" 2>/dev/null; then
        rm -rf "$_cc_me" 2>/dev/null || :
        _cc_mm=1
      else
        rm -rf "$_cc_mt" 2>/dev/null || :
      fi
    done
    rmdir "$_cc_mo" 2>/dev/null || :
  fi
  # spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- the patched copies are re-made on demand, so the old cache is deleted, not moved; one a running session holds open waits for a later launch
  if [ -L "$_cc_mc" ]; then
    rm -f "$_cc_mc" 2>/dev/null && _cc_mm=1
  elif [ -d "$_cc_mc" ]; then
    for _cc_me in "$_cc_mc"/* "$_cc_mc"/.[!.]* "$_cc_mc"/..?*; do
      [ -e "$_cc_me" ] || [ -L "$_cc_me" ] || continue
      if [ -d "$_cc_me" ] && [ ! -L "$_cc_me" ]; then cc_unheld "$_cc_me/claude" || continue; fi
      rm -rf "$_cc_me" 2>/dev/null && _cc_mm=1
    done
    rmdir "$_cc_mc" 2>/dev/null || :
  fi
  if [ -n "$_cc_mm" ]; then
    echo "claude: the launcher's files now live in $(cc_data_home)/claude-code" >&2
  fi
  return 0
}
