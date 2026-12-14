#!/bin/sh
# platform: macOS-only -- runs with Mac OS X 10.9's curl, tar, shasum, perl and PlistBuddy
#   usage: curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh
#          curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh -s -- --pkg
#          By default it installs or updates Claude Code for Mavericks from its standalone archive, the
#          latest release's claude-code-<version>-macos-x86_64.tar.gz, checked against that release's
#          SHA256SUMS, as the user. It is unpacked into ~/.local/share/claude-code/claude-code-<version>
#          ($XDG_DATA_HOME, when absolute, in place of ~/.local/share), current points at it, and
#          ~/.local/bin/claude at current's launcher. The older release is removed; state/ and cache/ are
#          left alone. The archive bundles what Claude Code requires. Its one use of sudo is to remove
#          Mavericks Forever's /usr/local/bin/claude and rg; refused, it prints the command and finishes.
#          With --pkg it instead installs or updates avxemu, recaulk, libcxx22, icu, computer-use-macosx,
#          agent-command-shims and Claude Code for Mavericks as .pkg products, in that order, each from
#          its repo's latest release, with sudo. MAVERGREEN_RELEASES overrides the base URL that holds
#          <repo>/releases/latest/download/; MAVERGREEN_INSTALL_ROOT prefixes /usr/local when reading or
#          removing what is already installed. With the pkg installed, the default still installs the
#          archive, and says the pkg is there too.

note() { printf 'Claude Code for Mavericks: %s\n' "$*"; }
die() { printf 'Claude Code for Mavericks: ERROR: %s\n' "$*" >&2; exit 1; }
usage() { printf 'usage: install.sh [--pkg]\n' >&2; exit 2; }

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
  curl -fsSL --proto-redir =https -o "$tmp/SHA256SUMS" "$url/SHA256SUMS" || die "could not fetch $url/SHA256SUMS"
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
    curl -fL --proto-redir =https --progress-bar -o "$tmp/$asset" "$url/$asset" || die "could not download $url/$asset"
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

  if [ -L "$link" ] && [ "$(readlink "$link")" = "$share/current/bin/claude" ]; then
    :
  elif [ -L "$link" ] || [ ! -e "$link" ]; then
    ln -s "$share/current/bin/claude" "$tmp/link"
    perl -e 'rename($ARGV[0], $ARGV[1]) or die "$!\n"' "$tmp/link" "$link" || die "could not link $link"
  else
    note "$link is not a link this installer made, so it is left alone; run $share/current/bin/claude"
  fi

  # spec: packaging/postinstall-hook.sh -- Mavericks Forever's root-owned claude and rg come before
  #       ~/.local/bin in PATH, so they go as the pkg's postinstall removes them; refused, the install still finishes
  bin="${MAVERGREEN_INSTALL_ROOT-}/usr/local/bin"
  mfrg="${MF_RG_SHA256:-7f7640eedc1dd6dcc04d6ebb34733622cf982e8121c3e0cc68f86b49606fdb07}"
  set --
  if [ -f "$bin/claude" ] && [ ! -L "$bin/claude" ] && grep -q '^MF_GEN=' "$bin/claude" 2>/dev/null; then
    set -- "$bin/claude"
  fi
  if [ -f "$bin/rg" ] && [ ! -L "$bin/rg" ] && [ "$(shasum -a 256 "$bin/rg" | cut -d' ' -f1)" = "$mfrg" ]; then
    set -- "$@" "$bin/rg"
  fi
  if [ "$#" -gt 0 ]; then
    note "Mavericks Forever is installed here. Quit every running claude now: installing removes files it uses."
    note "removing Mavericks Forever's $*, which would run before ~/.local/bin"
    if ! sudo rm -f "$@"; then
      note "could not remove them; to finish, run: sudo rm -f $*"
    fi
  fi

  # spec: README.md How to use -- with the pkg installed too, the archive installs anyway, and says so and how to update the pkg
  if [ -f "${MAVERGREEN_INSTALL_ROOT-}/usr/local/mavergreen/claude-code/mavergreen.plist" ]; then
    note "the claude-code pkg is also installed; its updater keeps it current, and install.sh --pkg updates it here"
  fi
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) note "done. Open a new Terminal window, then run claude." ;;
    *) note "done. Add ~/.local/bin to your PATH, then open a new Terminal window and run claude." ;;
  esac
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
    # spec: packaging/postinstall-hook.sh removes Mavericks Forever's claude and rg as it installs, so a
    #       claude still running from it loses them now, not at the next launch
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

  note "done. Open a new Terminal window, then run claude."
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
