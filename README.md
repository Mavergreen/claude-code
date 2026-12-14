# Claude Code for Mavericks

Anthropic's `claude` for Mac OS X 10.9 Mavericks.

Well, actually, it's just a script named `claude` that does these things for you:

- Fetch upstream binary
- Modify to run under Mavericks
- Repeat on update

This is the successor to Wowfunhappy's Mavericks Forever installer, on which it is very heavily based.

## How to use

Your CPU must support AVX instructions (or newer), as found in the 2013 Mac Pro and most other Macs since 2011.
The installer will check.

```sh
curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh
```

That installs the standalone archive in your home directory, as you: it unpacks under `~/.local/share/claude-code` and links `~/.local/bin/claude`, which must be in your `PATH`. Its only use of `sudo` is to remove Mavericks Forever's `/usr/local/bin/claude` and `rg`, when they are there. Run it again to update.

To install the `.pkg` products instead, system-wide with `sudo` and kept current by their updaters:

```sh
curl -fsSL https://github.com/Mavergreen/claude-code/releases/latest/download/install.sh | sh -s -- --pkg
```

With both installed, `~/.local/bin/claude` runs whichever ran last, and the installer without `--pkg` says the pkg is there too.

If you're upgrading from the Mavericks Forever installer:

- Quit every running `claude` first
- Note that `claude`'s location is no longer `/usr/local/bin`

## Go back to Mavericks Forever

With only the standalone archive installed, `rm -rf ~/.local/share/claude-code` uninstalls it, in place of `sudo mavergreen uninstall claude-code`. It also removes the state a pkg install on the same Mac would use, so with both installed, remove only the `claude-code-*` directories and `current` inside it.

This shouldn't be needed, but just in case:

```sh
sudo mavergreen uninstall claude-code
curl mavericksforever.com/claude/install.sh | sh
```

Each user can clean up their home directory (with `XDG_DATA_HOME` set to an absolute path, use it in place of `~/.local/share`):

```sh
rm -rf ~/.local/share/claude-code/cache/*-pkg-* ~/.local/share/claude-code/state/rendered/pkg-*
rm -rf ~/Library/Caches/dev.mavergreen.claude-code ~/Library/Application\ Support/dev.mavergreen.claude-code
[ "$(readlink ~/.local/bin/claude)" = /usr/local/mavergreen/bin/claude ] && rm -f ~/.local/bin/claude
```

Builds use shipyard’s `x86_64` preset on Linux or macOS; release packaging and portable tests run on Linux, and installed launcher, patching, the env file and its PATH tests, and computer-use acceptance run in a Mavericks VM.
