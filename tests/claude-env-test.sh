#!/bin/sh
# platform: macOS-only -- the shell guards target Claude Code's Bash tool on Mac OS X 10.9, under its sh, zsh 5.0.2 and bash 3.2
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
TREE="$H/root/usr/local/mavergreen/claude-code"
E="$TREE/share/claude-code/claude-env.sh"
SB="$H/root/usr/local/mavergreen/agent-command-shims/bin"
NL='
'
mkdir -p "$H/work" "$H/tmp" "$H/my env"
h_assert_ok test -f "$E"

refusal() {
  case "$1" in
    pushd) _where="the stack's previous directory, or to \$HOME" ;;
    *) _where="\$HOME" ;;
  esac
  printf "claude-env: refusing '%s' with no directory or an empty one -- an unset or empty variable would send the rest of this command to %s (write '%s ~' to go home on purpose)" "$1" "$_where" "$1"
}
shells=/bin/sh
for s in /bin/zsh /bin/bash; do [ ! -x "$s" ] || shells="$shells $s"; done
srun() {
  _s=$1 _f=$2; shift 2
  (
    unset BASH_ENV ENV ZDOTDIR MAVERGREEN_USER_CLAUDE_ENV_FILE
    cd "$H/work" && HOME="$H/home" TMPDIR="$H/tmp/" CLAUDE_ENV_FILE="$_f" PATH=/usr/bin:/bin "$_s" -c "$@" 2>&1
  )
}
run() { _rs=$1; shift; srun "$_rs" "$E" '. "$CLAUDE_ENV_FILE"; '"$1"; }
for sh in $shells; do
  for cmd in cd pushd; do
    for line in "$cmd" "$cmd \"\"" "$cmd -L \"\"" "T=\"\"; $cmd \$T" "T=\"\"; $cmd -- \$T"; do
      rc=0; out="$(run "$sh" "$line; echo REACHED-NEXT")" || rc=$?
      h_assert_eq "1" "$rc" "[$sh] '$line' exits 1"
      h_assert_contains "$out" "$(refusal "$cmd")" "[$sh] '$line' refuses"
      case "$out" in *REACHED-NEXT*) n=yes ;; *) n=no ;; esac
      h_assert_eq "no" "$n" "[$sh] '$line' aborts the rest of the command"
    done
  done
  h_assert_eq "$H/home" "$(run "$sh" 'cd ~ && pwd')" "[$sh] cd ~ still goes home on purpose"
  h_assert_eq "$H/home" "$(run "$sh" 'cd "$HOME" && pwd')" "[$sh] cd to a real directory works"
  h_assert_eq "$H/work" "$(run "$sh" 'cd "$HOME" && cd - >/dev/null && pwd')" "[$sh] cd - works"
  h_assert_eq "$H/home" "$(run "$sh" 'pushd "$HOME" >/dev/null && pwd')" "[$sh] pushd to a real directory works"
  for f in sed head setsid; do
    h_assert_eq "$SB/$f" "$(run "$sh" "command -v $f")" "[$sh] $f resolves to the shim"
  done
  p="$(run "$sh" '. "$CLAUDE_ENV_FILE"; printf %s "$PATH"')"
  case "$p" in "$SB:"*) n=yes ;; *) n=no ;; esac
  h_assert_eq "yes" "$n" "[$sh] the shims go first on PATH: $p"
  case ":${p#"$SB:"}:" in *":$SB:"*) n=yes ;; *) n=no ;; esac
  h_assert_eq "no" "$n" "[$sh] the shims go on PATH once: $p"
done

# spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md -- a pkg whose shims are missing still prepends their directory; the launcher's start check refuses first
NP="$H/no shims/claude-code"
mkdir -p "$H/no shims"
cp -R "$TREE" "$NP"
p="$(srun /bin/sh "$NP/share/claude-code/claude-env.sh" '. "$CLAUDE_ENV_FILE"; printf %s "$PATH"')"
h_assert_eq "$H/no shims/agent-command-shims/bin:/usr/bin:/bin" "$p" "a pkg tree without its shims still puts their directory first"

# spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md "Addendum" -- ours sources the shims' own env.sh, from AGENT_COMMAND_SHIMS_BIN when the launcher exported it, else from our lookup
MK="$H/marked/agent-command-shims"
mkdir -p "$MK/bin" "$MK/share/agent-command-shims"
{ cat "$H_REPO/tests/lib/agent-command-shims-env.sh"; printf 'PATH="$PATH:/marked"\n'; } > "$MK/share/agent-command-shims/env.sh"
cp -R "$TREE" "$H/marked/claude-code"
ME="$H/marked/claude-code/share/claude-code/claude-env.sh"
for sh in $shells; do
  p="$(srun "$sh" "$ME" '. "$CLAUDE_ENV_FILE"; printf "%s|%s" "$PATH" "${AGENT_COMMAND_SHIMS_BIN-unset}"')"
  case "$p" in "$MK/bin:/usr/bin:/bin"*":/marked|unset") n=yes ;; *) n=no ;; esac
  h_assert_eq "yes" "$n" "[$sh] with no AGENT_COMMAND_SHIMS_BIN, ours sources the shims' env.sh beside the tree, and leaves the variable unset"
  p="$(AGENT_COMMAND_SHIMS_BIN="$MK/bin"; export AGENT_COMMAND_SHIMS_BIN; srun "$sh" "$NP/share/claude-code/claude-env.sh" '. "$CLAUDE_ENV_FILE"; printf "%s|%s" "$PATH" "${AGENT_COMMAND_SHIMS_BIN-unset}"')"
  case "$p" in "$MK/bin:/usr/bin:/bin"*":/marked|$MK/bin") n=yes ;; *) n=no ;; esac
  h_assert_eq "yes" "$n" "[$sh] an exported AGENT_COMMAND_SHIMS_BIN wins over the lookup, and is left as it came"
done
# spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md "Addendum" -- a shims pkg older than 20261214.2 has no env.sh; ours prepends quietly instead
OS="$H/old shims"
mkdir -p "$OS/agent-command-shims/bin"
cp "$SB/sed" "$SB/head" "$OS/agent-command-shims/bin/"
cp -R "$TREE" "$OS/claude-code"
OE="$OS/claude-code/share/claude-code/claude-env.sh"
for sh in $shells; do
  rc=0; out="$(srun "$sh" "$OE" 'set -u; . "$CLAUDE_ENV_FILE"; . "$CLAUDE_ENV_FILE"; command -v sed; printf "%s|%s\n" "${PATH%%:/usr/bin*}" "${AGENT_COMMAND_SHIMS_BIN-unset}"')" || rc=$?
  h_assert_eq "0|$OS/agent-command-shims/bin/sed${NL}$OS/agent-command-shims/bin|unset" "$rc|$out" "[$sh] without the shims' env.sh, ours still puts them first, once, quietly"
done

# spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md -- path_helper and a .zshenv PATH entry must not put 10.9's sed and head ahead of the shims
SA="$H/sa"
mkdir -p "$SA/claude-code-X/share/claude-code" "$SA/claude-code-X/deps/agent-command-shims/bin"
cp "$E" "$SA/claude-code-X/share/claude-code/"
cp "$SB/sed" "$SB/head" "$SA/claude-code-X/deps/agent-command-shims/bin/"
mkdir -p "$SA/claude-code-X/deps/agent-command-shims/share/agent-command-shims"
cp "$H_REPO/tests/lib/agent-command-shims-env.sh" "$SA/claude-code-X/deps/agent-command-shims/share/agent-command-shims/env.sh"
ln -s claude-code-X "$SA/current"
SAE="$SA/current/share/claude-code/claude-env.sh"
SAB="$SA/current/deps/agent-command-shims/bin"
mkdir -p "$H/zd" "$H/dot"
printf 'PATH="%s:$PATH"\n' "$H/dot" > "$H/zd/.zshenv"
for S in /bin/zsh /opt/pkg/bin/zsh; do
  [ -x "$S" ] || continue
  out="$(HOME="$H/home" ZDOTDIR="$H/zd" CLAUDE_ENV_FILE="$E" PATH=/usr/bin:/bin "$S" -c '. "$CLAUDE_ENV_FILE"; command -v sed; command -v head')"
  h_assert_eq "$SB/sed${NL}$SB/head" "$out" "$S with path_helper and a .zshenv PATH entry: the shims come first (pkg layout)"
  out="$(HOME="$H/home" ZDOTDIR="$H/zd" CLAUDE_ENV_FILE="$SAE" PATH=/usr/bin:/bin "$S" -c '. "$CLAUDE_ENV_FILE"; command -v sed; command -v head')"
  h_assert_eq "$SAB/sed${NL}$SAB/head" "$out" "$S with path_helper and a .zshenv PATH entry: the shims come first (standalone layout, through current)"
  # spec: .superpowers/specs/2026-12-14-adopt-agent-command-shims-design.md -- path_helper moves an inherited shims entry behind /usr/bin, so ours moves it back to the front
  out="$(HOME="$H/home" ZDOTDIR="$H/zd" CLAUDE_ENV_FILE="$E" PATH="$SB:/usr/bin:/bin" "$S" -c '. "$CLAUDE_ENV_FILE"; command -v sed; command -v head')"
  h_assert_eq "$SB/sed${NL}$SB/head" "$out" "$S with path_helper and the shims already inherited on PATH: the shims come first (pkg layout)"
  out="$(HOME="$H/home" ZDOTDIR="$H/zd" CLAUDE_ENV_FILE="$SAE" PATH="$SAB:/usr/bin:/bin" "$S" -c '. "$CLAUDE_ENV_FILE"; command -v sed; command -v head')"
  h_assert_eq "$SAB/sed${NL}$SAB/head" "$out" "$S with path_helper and the shims already inherited on PATH: the shims come first (standalone layout, through current)"
done
for sh in $shells; do
  p="$(cd "$H/work" && HOME="$H/home" CLAUDE_ENV_FILE="$E" PATH="/usr/bin:$SB:/bin:$SB" "$sh" -c '. "$CLAUDE_ENV_FILE"; . "$CLAUDE_ENV_FILE"; printf %s "$PATH"' 2>&1)"
  case "$p" in "$SB:"*) n=yes ;; *) n=no ;; esac
  h_assert_eq "yes" "$n" "[$sh] an inherited shims entry, even twice, moves to the front: $p"
  case ":${p#"$SB:"}:" in *":$SB:"*) n=yes ;; *) n=no ;; esac
  h_assert_eq "no" "$n" "[$sh] an inherited shims entry, even twice, ends up on PATH once: $p"
done

U="$H/my env/u.sh"
printf 'CC_T=user\necho sourced >> "$(dirname "$MAVERGREEN_USER_CLAUDE_ENV_FILE")/count"\n' > "$U"
CT="$H/chain tree"
cp -R "$TREE" "$CT"
CE="$CT/share/claude-code/claude-env.sh"
{ printf 'CC_T=ours\n'; cat "$E"; } > "$CE"
urun() { _us=$1 _uf=$2; shift 2; srun "$_us" "$CE" 'export MAVERGREEN_USER_CLAUDE_ENV_FILE="$1"; '"$1" "$_us" "$_uf"; }
count() { if [ -f "$H/my env/count" ]; then wc -l < "$H/my env/count" | tr -d ' '; else echo 0; fi; }
for sh in $shells; do
  rm -f "$H/my env/count"
  h_assert_eq "user" "$(urun "$sh" "$U" '. "$CLAUDE_ENV_FILE"; echo "$CC_T"')" "[$sh] the user's env file runs after ours and wins"
  h_assert_eq "1" "$(count)" "[$sh] the user's env file is sourced once per source of ours"
  rm -f "$H/my env/count"
  urun "$sh" "$U" '. "$CLAUDE_ENV_FILE"; . "$CLAUDE_ENV_FILE"' >/dev/null
  h_assert_eq "2" "$(count)" "[$sh] sourcing ours twice sources the user's twice"
  h_assert_eq "ours" "$(urun "$sh" "$H/my env/missing.sh" '. "$CLAUDE_ENV_FILE"; echo "$CC_T"')" "[$sh] a missing user file is skipped"
  h_assert_eq "ours" "$(srun "$sh" "$CE" '. "$CLAUDE_ENV_FILE"; echo "$CC_T"')" "[$sh] with no user file, ours alone runs"
done
cp "$U" "$H/my env/locked.sh"
chmod 000 "$H/my env/locked.sh"
locked_shells=$shells
if [ -r "$H/my env/locked.sh" ]; then
  echo "claude-env-test: skipping the unreadable-file checks: mode 000 is readable to this user" >&2
  locked_shells=""
fi
for sh in $locked_shells; do
  rc=0; out="$(urun "$sh" "$H/my env/locked.sh" '. "$CLAUDE_ENV_FILE"')" || rc=$?
  h_assert_eq "" "$out" "[$sh] an unreadable user file is skipped quietly"
  h_assert_eq "0" "$rc" "[$sh] an unreadable user file still exits 0"
done
chmod 600 "$H/my env/locked.sh"

rm -f "$H/my env/count"
out="$(
  unset MAVERGREEN_USER_CLAUDE_ENV_FILE BASH_ENV ENV
  . "$CT/libexec/claude-code/lib.sh"
  . "$CT/libexec/claude-code/env.sh"
  CC_TREE="$CT"
  CC_MG="$H"
  CLAUDE_ENV_FILE="$U"
  cc_setup_env
  cc_setup_env
  . "$CLAUDE_ENV_FILE"
  printf '%s|%s|%s' "$CLAUDE_ENV_FILE" "${MAVERGREEN_USER_CLAUDE_ENV_FILE-}" "$CC_T"
)"
h_assert_eq "$CE|$U|user" "$out" "a nested launch keeps ours and the user's, and chains once"
h_assert_eq "1" "$(count)" "a nested launch sources the user's env file once"
out="$(
  unset MAVERGREEN_USER_CLAUDE_ENV_FILE BASH_ENV ENV
  . "$CT/libexec/claude-code/lib.sh"
  . "$CT/libexec/claude-code/env.sh"
  CC_TREE="$CT"
  CC_MG="$H"
  cd "$H/my env"
  CLAUDE_ENV_FILE="u.sh"
  cc_setup_env
  cd "$H/work"
  . "$CLAUDE_ENV_FILE"
  printf '%s|%s' "${MAVERGREEN_USER_CLAUDE_ENV_FILE-}" "$CC_T"
)"
h_assert_eq "$U|user" "$out" "a relative user env file still chains after the Bash tool's cwd moves"

shape() {
  _ss=$1 _sf=$2 _sn=$3 _sc=$4 _su=${5-}
  _txt="$(cat "$_sf")"
  (
    unset BASH_ENV ENV ZDOTDIR MAVERGREEN_USER_CLAUDE_ENV_FILE
    if [ -n "$_su" ]; then MAVERGREEN_USER_CLAUDE_ENV_FILE="$_su"; export MAVERGREEN_USER_CLAUDE_ENV_FILE; fi
    cd "$H/work" && HOME="$H/home" TMPDIR="$H/tmp/" CLAUDE_ENV_FILE="$_sf" PATH=/usr/bin:/bin "$_ss" -c "source \"\$1\" 2>/dev/null || true && $_txt
: && eval '$_sc'" "$_ss" "$_sn" 2>&1
  )
}
dotted() {
  _ds=$1 _df=$2 _dn=$3 _dc=$4 _du=${5-}
  (
    unset BASH_ENV ENV ZDOTDIR MAVERGREEN_USER_CLAUDE_ENV_FILE
    if [ -n "$_du" ]; then MAVERGREEN_USER_CLAUDE_ENV_FILE="$_du"; export MAVERGREEN_USER_CLAUDE_ENV_FILE; fi
    cd "$H/work" && HOME="$H/home" TMPDIR="$H/tmp/" CLAUDE_ENV_FILE="$_df" PATH=/usr/bin:/bin "$_ds" -c "source \"\$1\" 2>/dev/null || true
. \"\$CLAUDE_ENV_FILE\"
eval '$_dc'" "$_ds" "$_dn" 2>&1
  )
}
printf "shopt -s expand_aliases\nalias cd='cd -P'\nalias pushd='pushd >/dev/null'\n" > "$H/snap-bash-both"
printf "shopt -s expand_aliases\nalias pushd='pushd >/dev/null'\n" > "$H/snap-bash-pushd"
printf "alias cd=z\nalias pushd='pushd -q'\n" > "$H/snap-zsh-both"
printf "alias pushd=z\n" > "$H/snap-zsh-pushd"
printf ':\n' > "$H/snap-plain"
printf 'setopt WARN_CREATE_GLOBAL\n' > "$H/snap-zsh-warn"
cshells=""
for s in /bin/bash /bin/zsh /opt/pkg/bin/zsh; do [ ! -x "$s" ] || cshells="$cshells $s"; done
for sh in $cshells; do
  case "$sh" in *zsh) snaps="snap-zsh-both snap-zsh-pushd" ;; *) snaps="snap-bash-both snap-bash-pushd" ;; esac
  for form in shape dotted; do
    for snap in $snaps; do
      tag="[$sh $form $snap]"
      for cmd in cd pushd; do
        rc=0; out="$($form "$sh" "$E" "$H/$snap" "$cmd \"\"; echo REACHED-NEXT")" || rc=$?
        h_assert_eq "1" "$rc" "$tag '$cmd \"\"' exits 1 under the user's aliases"
        h_assert_contains "$out" "$(refusal "$cmd")" "$tag '$cmd \"\"' refuses under the user's aliases"
        case "$out" in *REACHED-NEXT*) n=yes ;; *) n=no ;; esac
        h_assert_eq "no" "$n" "$tag '$cmd \"\"' aborts the rest of the command"
      done
      rc=0; out="$($form "$sh" "$E" "$H/$snap" "cd /usr && pwd")" || rc=$?
      h_assert_eq "0|/usr" "$rc|$out" "$tag cd to a real directory works under the user's aliases"
      rc=0; out="$($form "$sh" "$E" "$H/$snap" "pushd /usr >/dev/null && pwd")" || rc=$?
      h_assert_eq "0|/usr" "$rc|$out" "$tag pushd to a real directory works under the user's aliases"
      out="$($form "$sh" "$E" "$H/$snap" "if typeset -f z >/dev/null 2>&1; then echo z-defined; fi")" || :
      h_assert_eq "" "$out" "$tag an alias's target is never redefined"
    done
    case "$sh" in
      *zsh)
        out="$($form "$sh" "$E" "$H/snap-zsh-warn" "cd /usr && pushd /bin >/dev/null && pwd")" || :
        h_assert_eq "/bin" "$out" "[$sh $form] cd and pushd print nothing extra under the snapshot's WARN_CREATE_GLOBAL"
        ;;
    esac
    out="$($form "$sh" "$E" "$H/snap-plain" 'a="x y"; for i in $a; do echo "[$i]"; done')" || :
    h_assert_eq "[x]$NL[y]" "$out" "[$sh $form] an unquoted variable splits into words, as in bash"
    out="$($form "$sh" "$E" "$H/snap-plain" 'for g in /nonexistent-cc-test/*; do echo "[$g]"; done; echo after')" || :
    h_assert_eq "[/nonexistent-cc-test/*]${NL}after" "$out" "[$sh $form] an unmatched pattern reaches the command literally and the command goes on"
    out="$($form "$sh" "$E" "$H/snap-plain" 'f() { local v=$1; echo "[$v]"; }; f "p q"; v="r s"; export X=$v; echo "[$X]"')" || :
    h_assert_eq "[p q]${NL}[r s]" "$out" "[$sh $form] assignments to local and export keep their value whole"
    case "$sh" in
      *zsh)
        printf 'unsetopt SH_WORD_SPLIT\n' > "$H/my env/nosplit.sh"
        out="$($form "$sh" "$E" "$H/snap-plain" 'a="x y"; for i in $a; do echo "[$i]"; done' "$H/my env/nosplit.sh")" || :
        h_assert_eq "[x y]" "$out" "[$sh $form] the user's env file can turn SH_WORD_SPLIT back off"
        ;;
    esac
    rm -f "$H/my env/count"
    out="$($form "$sh" "$CE" "$H/snap-plain" "echo \$CC_T" "$U")" || :
    h_assert_eq "user" "$out" "[$sh $form] the user's env file runs after ours and wins"
    h_assert_eq "1" "$(count)" "[$sh $form] the user's env file is sourced once"
    rc=0; out="$($form "$sh" "$CE" "$H/snap-plain" "echo \$CC_T; cd \"\"" "$CE")" || rc=$?
    h_assert_eq "1" "$rc" "[$sh $form] ours chained to itself still ends, and still guards"
    h_assert_contains "$out" "ours$NL$(refusal cd)" "[$sh $form] ours chained to itself runs once more, then stops"
  done
done

TB="$H/tree b"
cp -R "$TREE" "$TB"
BE="$TB/share/claude-code/claude-env.sh"
out="$(
  unset MAVERGREEN_USER_CLAUDE_ENV_FILE BASH_ENV ENV
  . "$CT/libexec/claude-code/lib.sh"
  . "$CT/libexec/claude-code/env.sh"
  CC_TREE="$CT"
  CC_MG="$H"
  CLAUDE_ENV_FILE="$U"
  cc_setup_env
  . "$TB/libexec/claude-code/lib.sh"
  . "$TB/libexec/claude-code/env.sh"
  CC_TREE="$TB"
  CC_MG="$H"
  cc_setup_env
  printf '%s|%s' "$CLAUDE_ENV_FILE" "${MAVERGREEN_USER_CLAUDE_ENV_FILE-}"
)"
h_assert_eq "$BE|$U" "$out" "a launch from another tree, nested in ours, keeps the user's env file"
nest_file="${out%%|*}" nest_user="${out#*|}"
for sh in $cshells; do
  for form in shape dotted; do
    rm -f "$H/my env/count"
    rc=0; out="$($form "$sh" "$nest_file" "$H/snap-plain" "echo \$CC_T" "$nest_user")" || rc=$?
    h_assert_eq "0|user" "$rc|$out" "[$sh $form] a two-tree nest chains to the user's env file"
    h_assert_eq "1" "$(count)" "[$sh $form] a two-tree nest sources the user's env file once"
  done
done

h_done
