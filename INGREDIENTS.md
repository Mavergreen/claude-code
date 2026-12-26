# Build ingredients

Everything baked into what Claude Code for Mavericks ships, and how a change to it reaches a release.

This product is **its own upstream**: nothing external releases it.

| Ingredient | Pinned in | Renovate | On a bump |
|---|---|---|---|
| our own source (own upstream) | `UPSTREAM_VERSION`: the declared release intent, bumped by hand | ❌ untrackable: nothing external releases it | bumping it on `main` is the decision to release |
| MacOSX10.9 SDK, CMake modules, compat guard, packaging and signing scripts | `Mavergreen/shipyard@v1` | ✅ github-actions manager tracks the tag | `@v1` moves without the pin changing, so nothing repackages by itself |
| Sparkle, in the updater | shipyard's `fetch_sparkle_framework.sh`, pinned by hash there | ❌ untrackable here: shipyard owns that pin | follows shipyard |
| drydock-macho-rewrite, the patcher the launcher runs on Claude Code | `components/drydock/version`, verified against its release's `SHA256SUMS` at package time | ✅ github-releases manager tracks `Mavergreen/drydock` | a bump repackages via the ingredient-bump workflow |
| avxemu, the AVX emulator the launcher preloads | `components/avxemu/version`, a release tag `YYYYMMDD.N`, fetched with `fetch_product_tar.sh` | ✅ github-releases manager tracks `Mavergreen/avxemu` | a bump repackages the archive |
| Recaulk, the compatibility library | `components/recaulk/version`, a release tag `YYYYMMDD.N` | ✅ github-releases manager tracks `Mavergreen/recaulk` | a bump repackages the archive |
| libcxx22, the libc++ runtime | `components/libcxx22/version`, a `Mavergreen/clang-22` release tag | ✅ github-releases manager tracks `Mavergreen/clang-22` | a bump repackages the archive |
| icu, the ICU libraries | `components/icu/version`, a release tag `<major>.<minor>-mavericks.N` | ✅ github-releases manager tracks `Mavergreen/icu` | a bump repackages the archive |
| computer-use-macosx, the MCP server | `components/computer-use-macosx/version`, a release tag `YYYYMMDD.N` | ✅ github-releases manager tracks `Mavergreen/computer-use-macosx` | a bump repackages the archive |
| agent-command-shims, the GNU-style shell commands | `components/agent-command-shims/version`, a release tag `YYYYMMDD.N` | ✅ github-releases manager tracks `Mavergreen/agent-command-shims` | a bump repackages the archive |

Bundled, so ingredients: avxemu, recaulk, libcxx22, icu, computer-use-macosx and agent-command-shims are still required at install time
(`--requires`), and the standalone archive also bundles each one's own macOS standalone archive,
`SHORT-VERSION-macos-x86_64.tar.gz`, unpacked under `deps/SHORT`, as `packaging/claude-code.standalone-bundled`
lists. The pkg does not ship them. Each is fetched with shipyard's
`fetch_product_tar.sh --platform macos-x86_64 SHORT VERSION DEST` at its pin, verified against that release's
`SHA256SUMS`, with no pkg fallback; libcxx22's comes from the Mavergreen/clang-22 release, whose archive is
universal, so it is fetched with `--platform macos-universal --thin x86_64`.
Claude Code is fetched on the user's Mac, verified, and never shipped.

## Versioning

- self-upstream-date

The date comes from the newest own-code commit through shipyard’s `release-version.sh`; ingredient-only releases keep that date and advance N.

## Declared state

- upstream: UPSTREAM_VERSION
- drydock: components/drydock/version
- avxemu: components/avxemu/version
- recaulk: components/recaulk/version
- libcxx22: components/libcxx22/version
- icu: components/icu/version
- computer-use-macosx: components/computer-use-macosx/version
- agent-command-shims: components/agent-command-shims/version

## Trust

- trust: deviates: QUEUE 318: Bun's bundled roots unverified against ca-certs' outputs

## Conformance deviations

- unpinned:packaging/install.sh: the shared launcher prints the latest installer command for a new account. It fetches nothing itself. Reconsider if the README pins the install command.
- unpinned:tests/readme-test.sh: it asserts that the README gives the end-user install one-liner, which installs the newest release by design; the test fetches nothing. Reconsider if the README's install command ever pins a version.
- standalone-text:libexec/claude-code/takeover.sh: it names the pkg's link target, /usr/local/mavergreen/bin/claude, only to recognize a link the pkg made and replace it with the installed archive's; it never reads or runs anything there. Reconsider if the pkg stops linking ~/.local/bin/claude.
- standalone-install-name:deps/libcxx22/lib/libc++abi.1.dylib: the family ABI forwarding library uses one identity per process and is loaded by its companion through @loader_path. Retire with the corresponding clang-22 exception.
- cxxabi:claude-code-*/deps/libcxx22/lib/libc++abi.1.dylib: the archive carries one copy of the verified family ABI forwarding library, its x86_64 slice, which the patched Claude Code loads through the bundled libc++. Retire with the corresponding libcxx22 conformance declaration.
- cxxabi:claude-code-*/deps/recaulk/lib/librecaulk-cxxabi-exports.a: the archive carries Recaulk's own standalone archive unchanged, and with it this static archive, which deliberately defines the two C++ ABI vtables the system exports, `__ZTVN10__cxxabiv119__pointer_type_infoE` and `__ZTVN10__cxxabiv129__pointer_to_member_type_infoE`, so that libcxx22's `libc++abi.1.dylib`, its one intended consumer, exports them; nothing in this archive links it. Retire with the corresponding recaulk conformance declaration.

## Upstream release notes

No upstream release notes: this repo is its own upstream; Claude Code's own notes are Anthropic's and are not tied to our releases.
