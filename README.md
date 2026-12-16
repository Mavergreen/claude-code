# Claude Code for Mavericks

Anthropic's `claude` for Mac OS X 10.9 Mavericks.

Well, actually, it's just a script named `claude` that does these things for you:

- Fetch upstream binary
- Modify to run under Mavericks
- Repeat on update

This is the successor to Wowfunhappy's Mavericks Forever installer, on which it is very heavily based.

## How to use

Your CPU must support AVX instructions (or newer), as found in the 2013 Mac Pro and most other Macs since 2011.
The installer will check. If you’re upgrading from Mavericks Forever, quit Claude first.

```sh
curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh
```

Run the installer in each account that needs Claude. It unpacks the standalone archive under `~/.local/share/claude-code` and links `~/.local/bin/claude` without `sudo`. Run it again to update wrappers and dependencies.

Upgrading replaces your per-user Claude launcher and can replace older Claude binaries. The installer leaves `/usr/local/bin/claude`, `rg`, and your shell startup files alone.

Run `~/.local/bin/claude` directly or put `~/.local/bin` first in your `PATH`.

## Uninstall

Quit Claude. To remove the standalone launcher link, run

```sh
share="$HOME/.local/share/claude-code"
case "${XDG_DATA_HOME-}" in /*) share="$XDG_DATA_HOME/claude-code" ;; esac
[ "$(readlink ~/.local/bin/claude)" = "$share/current/bin/claude" ] && rm -f ~/.local/bin/claude
```

With only the standalone archive installed, run `rm -rf "$share"` in the same shell. If you also have the Mavergreen package, keep its state and cache by removing only `"$share"/claude-code-*` and `"$share/current"`.

Undo any PATH change you made for this install.

### System package

If you installed the package, remove it with

```sh
sudo mavergreen uninstall claude-code
```

Each user can clean up their home directory (with `XDG_DATA_HOME` set to an absolute path, use it in place of `~/.local/share`):

```sh
rm -rf ~/.local/share/claude-code/cache/*-pkg-* ~/.local/share/claude-code/state/rendered/pkg-*
rm -rf ~/Library/Caches/dev.mavergreen.claude-code ~/Library/Application\ Support/dev.mavergreen.claude-code
[ "$(readlink ~/.local/bin/claude)" = /usr/local/mavergreen/bin/claude ] && rm -f ~/.local/bin/claude
```
