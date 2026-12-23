#!/bin/sh
# platform: macOS-only -- runs with Mac OS X 10.9's curl, tar, shasum, perl and PlistBuddy
#   usage: curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh
#          curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh -s -- --pkg
#          By default it installs or updates Claude Code for Mavericks from its standalone archive, the
#          latest release's claude-code-<version>-macos-x86_64.tar.gz, checked against that release's
#          SHA256SUMS, as the user. It is unpacked into ~/.local/share/claude-code/claude-code-<version>
#          ($XDG_DATA_HOME, when absolute, in place of ~/.local/share), current points at it, and
#          ~/.local/bin/claude at current's launcher. The older release is removed; state/ and cache/ are
#          left alone. The archive bundles what Claude Code requires. It leaves /usr/local/bin
#          and shell startup files alone.
#          With --pkg it instead installs or updates avxemu, recaulk, libcxx22, icu, computer-use-macosx,
#          agent-command-shims and Claude Code for Mavericks as .pkg products, in that order, each from
#          its repo's latest release, with sudo. MAVERGREEN_RELEASES overrides the base URL that holds
#          <repo>/releases/latest/download/; MAVERGREEN_INSTALL_ROOT prefixes /usr/local when reading or
#          removing what is already installed. With the pkg installed, the default still installs the
#          archive, and says the pkg is there too.

note() { printf 'Claude Code for Mavericks: %s\n' "$*"; }
die() { printf 'Claude Code for Mavericks: ERROR: %s\n' "$*" >&2; exit 1; }
usage() { printf 'usage: install.sh [--pkg]\n' >&2; exit 2; }

mg_cmd=claude mg_name='Claude Code' mg_dir=claude-code mg_repo=Mavergreen/claude-code
# spec: tests/install-standalone-test.sh -- this text runs as the caller, never the installer.
# spec: shipyard scripts/templates/shared-launcher.sh begin -- the shared-launcher region; change the template, then run "sh $SHIPYARD_SCRIPTS/shared-launcher-splice.sh <this file>", never edit it here
# spec: shipyard tests/shared-launcher-test.sh -- the product defines note() and sets mg_cmd, mg_name, mg_dir and mg_repo (mg_first_run optional) before calling these.
shared_launcher() {
  sed -e "s|@CMD@|$mg_cmd|g" -e "s|@NAME@|$mg_name|g" -e "s|@DIR@|$mg_dir|g" -e "s|@REPO@|$mg_repo|g" <<'LAUNCHER'
#!/bin/sh
case ${XDG_DATA_HOME-} in
  /*) data=$XDG_DATA_HOME ;;
  *) case ${HOME-} in /*) data=$HOME/.local/share ;; *) data= ;; esac ;;
esac
archive=$data/@DIR@/current/bin/@CMD@
if [ -n "$data" ] && [ -f "$archive" ] && [ -x "$archive" ]; then
  exec "$archive" "$@"
fi
pkg=/usr/local/mavergreen/bin/@CMD@
if [ -f "$pkg" ] && [ -x "$pkg" ]; then exec "$pkg" "$@"; fi
echo '@CMD@: To install @NAME@ for Mavericks in this account, run' >&2
echo 'curl -fsSL https://github.com/@REPO@/releases/latest/download/install.sh | sh' >&2
exit 1
LAUNCHER
}

shared_instructions() {
  shared="${MAVERGREEN_INSTALL_ROOT-}/usr/local/bin/$mg_cmd"
  if [ -f "$shared" ] && [ -x "$shared" ] && shared_launcher | cmp -s - "$shared"; then
    note "The shared /usr/local/bin/$mg_cmd already exists. It prefers the current account’s standalone install over the package."
    return
  fi
  note "Alternatively, create /usr/local/bin/$mg_cmd for all users. It runs the current account’s standalone install or falls back to the system package."
  case ":$PATH:" in
    *:/usr/local/bin:*) ;;
    *) note "Your PATH also omits /usr/local/bin, so use /usr/local/bin/$mg_cmd directly." ;;
  esac
  if [ -e "$shared" ] || [ -L "$shared" ]; then
    note "Move the existing /usr/local/bin/$mg_cmd aside first if you intend to replace it."
  fi
  # spec: shipyard tests/shared-launcher-test.sh -- create the destination exclusively, including when an existing link is dangling.
  mg_end="$(printf '%s' "$mg_cmd" | tr '[:lower:]-' '[:upper:]_')"
  sed -e "s|@CMD@|$mg_cmd|g" -e "s|@END@|$mg_end|g" <<'COMMAND'
sudo /bin/mkdir -p /usr/local/bin && sudo /usr/bin/perl -MFcntl=:DEFAULT -e '
  umask 022;
  sysopen(F, "/usr/local/bin/@CMD@", O_WRONLY|O_CREAT|O_EXCL, 0755) or die "$!\n";
  print F <STDIN> or die "$!\n";
  close F or die "$!\n";
' <<'@END@'
COMMAND
  shared_launcher
  printf '%s\n' "$mg_end"
}

# spec: shipyard tests/shared-launcher-test.sh -- report_path TARGET LINK SHARE: done when PATH finds the installation, its link or the shared launcher; else the link left alone, or off PATH.
report_path() {
  selected="$(command -v "$mg_cmd" || :)"
  if [ "$selected" = "$1" ] || { [ "$selected" = "$2" ] && [ "$(readlink "$2" 2>/dev/null || :)" = "$1" ]; } ||
    { [ "$selected" = "${MAVERGREEN_INSTALL_ROOT-}/usr/local/bin/$mg_cmd" ] && shared_launcher | cmp -s - "$selected"; }; then
    note "done. Run $mg_cmd."
  elif [ "$(readlink "$2" 2>/dev/null || :)" != "$1" ]; then
    note "Leaving $2 alone. Put this installation first in this shell with"
    printf '%s\n' "export PATH='$(printf '%s' "$3/current/bin" | sed "s/'/'\\\\''/g")':\"\$PATH\""
    shared_instructions
    note "Run '$(printf '%s' "$1" | sed "s/'/'\\\\''/g")'"
  else
    note "Run ~/.local/bin/$mg_cmd directly, or put it first in this shell with"
    printf '%s\n' 'export PATH="$HOME/.local/bin:$PATH"'
    shared_instructions
  fi
  [ -z "${mg_first_run-}" ] || note "$mg_first_run"
}
# spec: shipyard scripts/templates/shared-launcher.sh end

install_standalone() {
  case "${HOME-}" in /*[!/.]*) ;; *) die "HOME must be an absolute path other than / (it is '${HOME-}')" ;; esac
  # spec: tree/libexec/claude-code/lib.sh cc_data_home -- the launcher looks for current in the same place
  case "${XDG_DATA_HOME-}" in
    /*) share="$XDG_DATA_HOME/claude-code" ;;
    *) share="$HOME/.local/share/claude-code" ;;
  esac
  link="$HOME/.local/bin/claude"

  mkdir -p "$share" "$(dirname "$link")"
  tmp="$(mktemp -d "$share/.install.XXXXXX")" || die "could not create a temporary directory in $share"
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  url="$base/claude-code/releases/latest/download"
  case "$base" in
    http://*) redirects='=http' ;;
    https://*|file://*) redirects='=https' ;;
    *) die "expected an https://, http:// or file:// release URL" ;;
  esac
  curl -fsSL --proto-redir "$redirects" -o "$tmp/SHA256SUMS" "$url/SHA256SUMS" || die "could not fetch $url/SHA256SUMS"
  awk '
    { n = $2; sub(/^\*/, "", n) }
    NF == 2 && $1 ~ /^[0-9a-f]+$/ && length($1) == 64 && n ~ /^claude-code-[0-9][0-9A-Za-z.+-]*-macos-x86_64\.tar\.gz$/ { print $1, n }
  ' "$tmp/SHA256SUMS" > "$tmp/match"
  count="$(wc -l < "$tmp/match" | tr -d ' ')"
  [ "$count" -eq 1 ] || die "the latest release lists $count claude-code-<version>-macos-x86_64.tar.gz in SHA256SUMS, not one"
  read -r want asset < "$tmp/match"
  ver="${asset#claude-code-}"; ver="${ver%-macos-x86_64.tar.gz}"
  dir="claude-code-$ver"

  if [ "$(readlink "$share/current" 2>/dev/null || :)" = "$dir" ] && [ -x "$share/$dir/bin/claude" ]; then
    note "$ver is already installed"
  else
    note "downloading $asset"
    curl -fL --proto-redir "$redirects" --progress-bar -o "$tmp/$asset" "$url/$asset" || die "could not download $url/$asset"
    got="$(shasum -a 256 "$tmp/$asset" | cut -d' ' -f1)"
    [ -n "$got" ] && [ "$got" = "$want" ] || die "$asset does not match $url/SHA256SUMS (wanted $want, got ${got:-nothing})"
    mkdir "$tmp/x"
    tar -xzf "$tmp/$asset" -C "$tmp/x" || die "could not unpack $asset"
    [ -x "$tmp/x/$dir/bin/claude" ] || die "$asset holds no $dir/bin/claude"
    rm -rf "$share/$dir"
    mv "$tmp/x/$dir" "$share/$dir"
    ln -s "$dir" "$tmp/current"
    # platform: 10.9's mv has neither -T nor -h, so perl's rename(2) swaps the link in one step
    perl -e 'rename($ARGV[0], $ARGV[1]) or die "$!\n"' "$tmp/current" "$share/current" || die "could not point $share/current at $dir"
    # spec: tree/libexec/claude-code/lib.sh cc_init -- state/ and cache/ are the launcher's; only older releases go, after current has moved
    for old in "$share"/claude-code-*; do
      [ "$old" = "$share/$dir" ] || rm -rf "$old"
    done
    note "installed $ver in $share/$dir"
  fi

  target="$share/current/bin/claude"
  previous="$(readlink "$link" 2>/dev/null || :)"
  if [ "$previous" != "$target" ] && ! [ "$HOME/.local/bin" -ef "${MAVERGREEN_INSTALL_ROOT-}/usr/local/bin" ]; then
    # spec: tests/install-standalone-test.sh -- keep foreign launchers, including symlinks.
    #       The archive link may point through a previous XDG_DATA_HOME.
    case "$previous" in
      /*/claude-code/current/bin/claude|/usr/local/mavergreen/bin/claude|*/claude/versions/*) replace=yes ;;
      '') if [ -e "$link" ]; then replace=no; else replace=yes; fi ;;
      *) replace=no ;;
    esac
    if [ "$replace" = yes ]; then
      ln -s "$target" "$tmp/link"
      perl -e 'rename($ARGV[0], $ARGV[1]) or die "$!\n"' "$tmp/link" "$link" || die "could not link $link"
    fi
  fi

  # spec: tests/install-standalone-test.sh -- installing the archive leaves the package in place
  if [ -f "${MAVERGREEN_INSTALL_ROOT-}/usr/local/mavergreen/claude-code/mavergreen.plist" ]; then
    note "the claude-code pkg is also installed; its updater keeps it current, and install.sh --pkg updates it here"
  fi
  report_path "$target" "$link" "$share"
}

install_pkg() {
  root="${MAVERGREEN_INSTALL_ROOT-}"
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/mavergreen-install.XXXXXX")" || die "could not create a temporary directory"
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  plan=""
  for pair in avxemu:avxemu recaulk:recaulk libcxx22:clang-22 icu:icu computer-use-macosx:computer-use-macosx agent-command-shims:agent-command-shims claude-code:claude-code; do
    short="${pair%%:*}"; repo="${pair#*:}"
    url="$base/$repo/releases/latest/download"
    sums="$tmp/$repo.SHA256SUMS"
    curl -fsSL --proto-redir =https -o "$sums" "$url/SHA256SUMS" || die "$repo: could not fetch $url/SHA256SUMS"
    awk -v s="$short" '
      { n = $2; sub(/^\*/, "", n) }
      NF == 2 && $1 ~ /^[0-9a-f]+$/ && length($1) == 64 && n ~ ("^" s "-[0-9][0-9A-Za-z.+-]*\\.pkg$") { print $1, n }
    ' "$sums" > "$sums.match"
    count="$(wc -l < "$sums.match" | tr -d ' ')"
    [ "$count" -ne 0 ] || die "$repo: its latest release lists no $short-<version>.pkg in SHA256SUMS"
    [ "$count" -eq 1 ] || die "$repo: its latest release lists $count $short-<version>.pkg in SHA256SUMS, not one"
    read -r want asset < "$sums.match"
    ver="${asset#"$short"-}"; ver="${ver%.pkg}"
    plist="$root/usr/local/mavergreen/$short/mavergreen.plist"
    have=""
    if [ -f "$plist" ]; then
      have="$(/usr/libexec/PlistBuddy -c 'Print :version' "$plist" 2>/dev/null || :)"
    fi
    if [ "$have" = "$ver" ]; then
      note "$short $ver is already installed"
      continue
    fi
    note "downloading $asset"
    curl -fL --proto-redir =https --progress-bar -o "$tmp/$asset" "$url/$asset" || die "$repo: could not download $url/$asset"
    got="$(shasum -a 256 "$tmp/$asset" | cut -d' ' -f1)"
    [ -n "$got" ] && [ "$got" = "$want" ] || die "$asset does not match $url/SHA256SUMS (wanted $want, got ${got:-nothing})"
    plan="$plan $asset"
  done

  if [ -n "$plan" ]; then
    # spec: packaging/postinstall-hook.sh removes the Mavericks Forever launcher during package installation
    case " $plan " in
      *" claude-code-"*)
        if [ -d "$HOME/.local/share/claude-mavericks" ] || grep -q '^MF_GEN=' "$root/usr/local/bin/claude" 2>/dev/null; then
          note "Mavericks Forever is installed here. Quit every running claude now: installing removes files it uses."
        fi
        ;;
    esac
    # platform: sudo -v wants a tty even when every command needs no password (verifypw=all),
    #       so a passwordless or recently-validated sudo is asked first, non-interactively
    if ! sudo -n true 2>/dev/null; then
      note "installing needs an administrator's password"
      sudo -v || die "could not get administrator rights"
    fi
    for asset in $plan; do
      note "installing $asset"
      sudo /usr/sbin/installer -pkg "$tmp/$asset" -target / || die "installer failed on $asset"
    done
  else
    note "everything is up to date"
  fi

  if [ "$(command -v claude || :)" != /usr/local/mavergreen/bin/claude ]; then
    note 'To run the package directly, use /usr/local/mavergreen/bin/claude or put it first in this shell with'
    printf '%s\n' 'export PATH="/usr/local/mavergreen/bin:$PATH"'
    shared_instructions
  else
    note "done. Run claude."
  fi
}

main() {
  set -eu
  mode=standalone
  case "$#:${1-}" in
    0:) ;;
    1:--pkg) mode=pkg ;;
    *) usage ;;
  esac
  base="${MAVERGREEN_RELEASES:-https://github.com/Mavergreen}"

  case "$(uname -s)" in Darwin) ;; *) die "only macOS is supported" ;; esac
  osver="$(sw_vers -productVersion 2>/dev/null || :)"
  case "$osver" in
    10.9.[5-9]|10.9.[1-9][0-9]*) ;;
    *) die "Mac OS X 10.9.5 is required; this Mac runs ${osver:-an unknown version}" ;;
  esac
  case "$(uname -m)" in x86_64|amd64) ;; *) die "unsupported arch: $(uname -m)" ;; esac
  cpu="$(PATH="$PATH:/usr/sbin" sysctl -n machdep.cpu.features 2>/dev/null || :)"
  case "$cpu" in
    *[![:space:]]*) ;;
    *) die "could not read this Mac's CPU features" ;;
  esac
  case " $cpu " in
    *" AVX1.0 "*) ;;
    *) die "Your CPU has no AVX support. This machine is too old to run Claude Code." ;;
  esac

  install_$mode
}

main "$@"
