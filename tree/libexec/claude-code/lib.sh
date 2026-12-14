#!/bin/sh
# platform: macOS-only -- the launcher exists to run Claude Code on Mac OS X 10.9

cc_die() { echo "claude: $*" >&2; exit 1; }
cc_note() { echo "claude: $*" >&2; }

cc_resolve() {
  _cc_rp="$1"
  _cc_hops=0
  while [ -L "$_cc_rp" ]; do
    _cc_hops=$((_cc_hops+1))
    [ "$_cc_hops" -le 40 ] || cc_die "too many symlinks: $1"
    _cc_rt="$(readlink "$_cc_rp")"
    case "$_cc_rt" in
      /*) _cc_rp="$_cc_rt" ;;
      *) _cc_rp="$(dirname "$_cc_rp")/$_cc_rt" ;;
    esac
  done
  _cc_rd="$(CDPATH= cd -P "$(dirname "$_cc_rp")" 2>/dev/null && pwd -P)" || return 1
  printf '%s/%s\n' "$_cc_rd" "$(basename "$_cc_rp")"
}

cc_data_home() {
  case "${XDG_DATA_HOME-}" in
    /*) printf '%s\n' "$XDG_DATA_HOME" ;;
    *) printf '%s\n' "$HOME/.local/share" ;;
  esac
}

cc_init() {
  case "${HOME-}" in /*[!/.]*) ;; *) cc_die "HOME must be an absolute path other than / (it is '${HOME-}')" ;; esac
  _cc_p="$(cc_resolve "$1")" || exit 1
  _cc_d="$(dirname "$_cc_p")"
  CC_TREE="$(dirname "$_cc_d")"
  CC_MG="$(dirname "$CC_TREE")"
  CC_VERSIONS="$(cc_data_home)/claude/versions"
  CC_STATE="$(cc_data_home)/claude-code/state"
  CC_CACHE="$(cc_data_home)/claude-code/cache"
  CC_LINK="$HOME/.local/bin/claude"
  CC_CDN="${CLAUDE_CODE_CDN:-https://downloads.claude.ai/claude-code-releases}"
  CC_RECIPE_KEY=""
  CC_RENDERED_DIR=""
}

# spec: tests/lib-test.sh -- an archive bundles each requirement under deps/SHORT; the pkg finds it installed beside itself
cc_product_dir() {
  if [ -d "$CC_TREE/deps/$1" ]; then printf '%s\n' "$CC_TREE/deps/$1"; else printf '%s\n' "$CC_MG/$1"; fi
}

# spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md "Addendum" -- the directory of the GNU-style commands the agent and prepare use;
#       a bundled copy is named through current, as cc_render names it, so a session outlives an update
cc_shims_bin() {
  if [ -d "$CC_TREE/deps/agent-command-shims" ]; then printf '%s/deps/agent-command-shims/bin\n' "$(cc_tree_ref)"
  else printf '%s/bin\n' "$(cc_product_dir agent-command-shims)"; fi
}

cc_flavour() {
  if [ -d "$CC_TREE/deps" ]; then echo standalone; else echo pkg; fi
}

# spec: tests/launcher-test.sh -- the installed archive names its tree through current, so an update
#       keeps the cache key and a running session reads the new release's files, not a deleted directory's
cc_tree_ref() {
  _cc_tc="$(cc_data_home)/claude-code/current"
  if [ -e "$_cc_tc" ] && [ "$(cc_resolve "$_cc_tc" 2>/dev/null)" = "$CC_TREE" ]; then
    printf '%s\n' "$_cc_tc"
  else
    printf '%s\n' "$CC_TREE"
  fi
}

# spec: tests/lib-test.sh -- FILE with each @SHORT@ that requires names, and @TREE@, filled in, on
#       stdout; in a .json file a value is escaped as a JSON string's contents, control characters
#       included. Claude Code runs settings.json's hook command in a shell, so there a value is first
#       quoted for the single quotes around it, each ' as '\''. awk takes the values as operands, not
#       -v, so it reads every other byte literally.
# platform: drydock splits a recipe line into fields as a shell would (its src/script.c, ms_split), so
#           elsewhere, in the recipe, a value gets a backslash before each blank, quote, backslash or #
cc_render() (
  _cc_ns="$CC_TREE/share/claude-code/requires"
  [ -f "$1" ] && [ -f "$_cc_ns" ] || exit 1
  _cc_nf="$1"
  _cc_nt="$(cc_tree_ref)"
  case "$_cc_nf" in
    settings.json|*/settings.json) set -- shell-json ;;
    *.json) set -- json ;;
    *) set -- recipe ;;
  esac
  while read -r _cc_nq _cc_nrest || [ -n "$_cc_nq" ]; do
    [ -n "$_cc_nq" ] || continue
    if [ -d "$CC_TREE/deps/$_cc_nq" ]; then set -- "$@" "$_cc_nq" "$_cc_nt/deps/$_cc_nq"
    else set -- "$@" "$_cc_nq" "$(cc_product_dir "$_cc_nq")"; fi
  done < "$_cc_ns"
  set -- "$@" TREE "$_cc_nt"
  awk '
    function recipe(v,   o, i, c) {
      o = ""
      for (i = 1; i <= length(v); i++) { c = substr(v, i, 1); o = o (index(" \t'"'"'\"\\#", c) ? "\\" : "") c }
      return o
    }
    function shell(v,   o, i, c) {
      o = ""
      for (i = 1; i <= length(v); i++) { c = substr(v, i, 1); o = o (c == "'"'"'" ? "'"'"'\\'"'"''"'"'" : c) }
      return o
    }
    function json(v,   o, i, c) {
      o = ""
      for (i = 1; i <= length(v); i++) {
        c = substr(v, i, 1)
        if (c == "\\" || c == "\"") o = o "\\" c
        else if (c == "\t") o = o "\\t"
        else if (c == "\n") o = o "\\n"
        else if (c == "\r") o = o "\\r"
        else if (c in ctl) o = o sprintf("\\u%04x", ctl[c])
        else o = o c
      }
      return o
    }
    BEGIN {
      for (k = 1; k < 32; k++) ctl[sprintf("%c", k)] = k
      mode = ARGV[1]
      for (i = 2; i + 1 < ARGC; i += 2) {
        v = ARGV[i + 1]
        if (mode == "recipe") v = recipe(v)
        else { if (mode == "shell-json") v = shell(v); v = json(v) }
        m[ARGV[i]] = v
      }
      ARGC = 1
    }
    {
      s = $0; o = ""
      while ((i = index(s, "@")) > 0) {
        r = substr(s, i + 1); j = index(r, "@")
        if (j > 1 && (substr(r, 1, j - 1) in m)) { o = o substr(s, 1, i - 1) m[substr(r, 1, j - 1)]; s = substr(r, j + 1) }
        else { o = o substr(s, 1, i); s = r }
      }
      print o s
    }' "$@" < "$_cc_nf"
)

# spec: tests/launcher-test.sh -- each tree renders into its own directory, so the pkg, the installed
#       archive and a trial archive, which share state/, never rewrite each other's rendered files
# platform: shasum is a perl start on a 10.9 Mac, so a launcher sets CC_RENDERED_DIR once, unexported
cc_rendered_dir() {
  if [ -n "${CC_RENDERED_DIR-}" ]; then printf '%s\n' "$CC_RENDERED_DIR"; return 0; fi
  printf '%s/rendered/%s-%s\n' "$CC_STATE" "$(cc_flavour)" "$(printf '%s' "$(cc_tree_ref)" | shasum -a 256 | cut -c1-16)"
}

# spec: tests/lib-test.sh -- the rendered copy of share/claude-code/NAME in this tree's rendered
#       directory, rewritten only when it differs; prints its path
cc_rendered() {
  _cc_dd="$(cc_rendered_dir)"
  _cc_dn="$_cc_dd/$1"
  _cc_ds="$CC_TREE/share/claude-code/$1"
  [ -f "$_cc_ds" ] || return 1
  mkdir -p "$_cc_dd" || return 1
  # spec: .superpowers/specs/2026-12-08-standalone-archive-design.md -- the tree file comes first, so a concurrent prune never sees a new dir without one
  _cc_dr="$(cc_tree_ref)"
  _cc_dx=""
  if [ -f "$_cc_dd/tree" ]; then IFS= read -r _cc_dx < "$_cc_dd/tree" || :; fi
  if [ "$_cc_dx" != "$_cc_dr" ]; then
    _cc_dt="$(mktemp "$_cc_dd/.tree.XXXXXX")" || return 1
    if printf '%s\n' "$_cc_dr" > "$_cc_dt" && chmod 644 "$_cc_dt" && mv -f "$_cc_dt" "$_cc_dd/tree"; then :
    else rm -f "$_cc_dt"; return 1; fi
  fi
  if ! cc_render "$_cc_ds" 2>/dev/null | cmp -s - "$_cc_dn"; then
    _cc_dt="$(mktemp "$_cc_dd/.$1.XXXXXX")" || return 1
    if cc_render "$_cc_ds" > "$_cc_dt" && chmod 644 "$_cc_dt" && mv -f "$_cc_dt" "$_cc_dn"; then :
    else rm -f "$_cc_dt"; return 1; fi
  fi
  printf '%s\n' "$_cc_dn"
}

cc_is_version() {
  case "$1" in
    ''|*[!0-9.]*|.*|*.|*..*) return 1 ;;
  esac
  return 0
}

cc_ver_gt() {
  _cc_a="$1"; _cc_b="$2"
  while [ -n "$_cc_a" ] || [ -n "$_cc_b" ]; do
    _cc_fa="${_cc_a%%.*}"; _cc_fb="${_cc_b%%.*}"
    case "$_cc_a" in *.*) _cc_a="${_cc_a#*.}" ;; *) _cc_a="" ;; esac
    case "$_cc_b" in *.*) _cc_b="${_cc_b#*.}" ;; *) _cc_b="" ;; esac
    while :; do case "$_cc_fa" in 0?*) _cc_fa="${_cc_fa#0}" ;; *) break ;; esac; done
    while :; do case "$_cc_fb" in 0?*) _cc_fb="${_cc_fb#0}" ;; *) break ;; esac; done
    : "${_cc_fa:=0}" "${_cc_fb:=0}"
    [ "${#_cc_fa}" -gt "${#_cc_fb}" ] && return 0
    [ "${#_cc_fa}" -lt "${#_cc_fb}" ] && return 1
    while [ -n "$_cc_fa" ]; do
      _cc_da="${_cc_fa%"${_cc_fa#?}"}"; _cc_db="${_cc_fb%"${_cc_fb#?}"}"
      [ "$_cc_da" -gt "$_cc_db" ] && return 0
      [ "$_cc_da" -lt "$_cc_db" ] && return 1
      _cc_fa="${_cc_fa#?}"; _cc_fb="${_cc_fb#?}"
    done
  done
  return 1
}

cc_sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }

cc_truthy() {
  _cc_v="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
  case "$_cc_v" in 1|true|yes|on) return 0 ;; esac
  return 1
}
