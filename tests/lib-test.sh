#!/bin/sh
# platform: host-agnostic
set -eu
. "$(dirname "$0")/lib/harness.sh"
h_setup
. "$H/root/usr/local/mavergreen/claude-code/libexec/claude-code/lib.sh"

h_assert_ok cc_ver_gt 2.1.289 2.1.288
h_assert_ok cc_ver_gt 2.1.1000 2.1.999
h_assert_ok cc_ver_gt 2.10.0 2.9.9
h_assert_ok cc_ver_gt 2.1 2.0.9
h_assert_fails cc_ver_gt 2.1.288 2.1.289
h_assert_fails cc_ver_gt 2.1.289 2.1.289
h_assert_fails cc_ver_gt 2.1 2.1.0
L1=100000000000000000000000; L9=99999999999999999999999
h_assert_ok cc_ver_gt "2.1.$L1" "2.1.$L9"
h_assert_fails cc_ver_gt "2.1.$L9" "2.1.$L1"
h_assert_ok cc_ver_gt 2.1.123456789012345678902 2.1.123456789012345678901
h_assert_fails cc_ver_gt 2.1.123456789012345678901 2.1.123456789012345678902
h_assert_fails cc_ver_gt 2.1.000000000000000000000001 2.1.1
h_assert_fails cc_ver_gt 2.1.1 2.1.000000000000000000000001
h_assert_ok cc_ver_gt 2.1.010 2.1.9
h_assert_eq "" "$(cc_ver_gt "2.1.$L1" 2.1.5 2>&1; cc_ver_gt 2.1.5 "2.1.$L1" 2>&1)" "a field too long for test's integers is compared without an error"

h_assert_ok cc_is_version 2.1.289
h_assert_fails cc_is_version 2.1.289.tmp.123
h_assert_fails cc_is_version 2.1.289.new
h_assert_fails cc_is_version staging
h_assert_fails cc_is_version ''

for v in 1 TRUE Yes on; do h_assert_ok cc_truthy "$v"; done
for v in 0 false '' off; do h_assert_fails cc_truthy "$v"; done

printf 'abc' > "$H/sum"
h_assert_eq ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad "$(cc_sha256 "$H/sum")" "cc_sha256"

T="$H/root/usr/local/mavergreen/claude-code"
mkdir -p "$T/bin" "$H/links"
: > "$T/bin/claude"
ln -s "$T/bin/claude" "$H/links/hop2"
ln -s hop2 "$H/links/hop1"
cc_init "$H/links/hop1"
PT="$(cd "$T" && pwd -P)"
h_assert_eq "$PT" "$CC_TREE" "cc_init CC_TREE through two hops"
h_assert_eq "$(dirname "$PT")" "$CC_MG" "cc_init CC_MG"
h_assert_eq "$HOME/.local/bin/claude" "$CC_LINK" "cc_init CC_LINK"
h_assert_eq "$HOME/.local/share/claude-code/cache" "$CC_CACHE" "cc_init CC_CACHE"
h_assert_eq "$HOME/.local/share/claude-code/state" "$CC_STATE" "cc_init CC_STATE"
h_assert_eq "$H/x y/claude-code/state" "$(XDG_DATA_HOME="$H/x y"; cc_init "$H/links/hop1"; printf %s "$CC_STATE")" "cc_init CC_STATE honours XDG_DATA_HOME"
h_assert_eq "$H/x y/claude-code/cache" "$(XDG_DATA_HOME="$H/x y"; cc_init "$H/links/hop1"; printf %s "$CC_CACHE")" "cc_init CC_CACHE honours XDG_DATA_HOME"
h_assert_eq "$HOME/.local/share/claude/versions" "$CC_VERSIONS" "cc_init CC_VERSIONS"
h_assert_eq "$CLAUDE_CODE_CDN" "$CC_CDN" "cc_init takes CC_CDN from CLAUDE_CODE_CDN"
h_assert_eq "https://downloads.claude.ai/claude-code-releases" "$(unset CLAUDE_CODE_CDN; cc_init "$H/links/hop1"; printf %s "$CC_CDN")" "without CLAUDE_CODE_CDN, CC_CDN is Anthropic's release CDN"

# spec: tree/libexec/claude-code/lib.sh cc_render -- each requirement's @SHORT@ and the tree's @TREE@ filled in
h_assert_eq "$CC_MG/avxemu" "$(cc_product_dir avxemu)" "an installed requirement is the pkg's"
h_assert_eq "pkg" "$(cc_flavour)" "a tree without deps/ is the pkg flavour"
h_assert_eq "$PT" "$(cc_tree_ref)" "a tree no current link names is its own"
printf '%s\n' '@avxemu@/lib @fakert@/x @TREE@/y @nope@ @@ a@b @TREE@@avxemu@' 'second @icu@ line' > "$H/tpl.json"
h_assert_eq "$CC_MG/avxemu/lib $CC_MG/fakert/x $PT/y @nope@ @@ a@b $PT$CC_MG/avxemu
second @icu@ line" "$(cc_render "$H/tpl.json")" "cc_render fills in what requires names and @TREE@, and leaves the rest"
mkdir -p "$PT/deps/fakert"
h_assert_eq "$PT/deps/fakert" "$(cc_product_dir fakert)" "a bundled requirement is the tree's"
h_assert_eq "standalone" "$(cc_flavour)" "a tree with deps/ is the standalone flavour"
h_assert_eq "$CC_MG/avxemu/lib $PT/deps/fakert/x $PT/y @nope@ @@ a@b $PT$CC_MG/avxemu
second @icu@ line" "$(cc_render "$H/tpl.json")" "cc_render fills a bundled requirement in from the tree"
mkdir -p "$HOME/.local/share/claude-code"
ln -s "$T" "$HOME/.local/share/claude-code/current"
CUR="$HOME/.local/share/claude-code/current"
h_assert_eq "$CUR" "$(cc_tree_ref)" "the tree current names is reached through current"
h_assert_eq "$CC_MG/avxemu/lib $CUR/deps/fakert/x $CUR/y @nope@ @@ a@b $CUR$CC_MG/avxemu
second @icu@ line" "$(cc_render "$H/tpl.json")" "so are its bundled requirements and @TREE@"
rm "$CUR"
mkdir -p "$H/other"
ln -s "$H/other" "$CUR"
h_assert_eq "$PT" "$(cc_tree_ref)" "a tree current does not name is its own"
rm -rf "$CUR" "$PT/deps"
printf '@avxemu@/lib\n' > "$H/tpl2.json"
h_assert_eq '/a b/&|\\x\\n%s\"#'"'"'/avxemu/lib' "$(CC_MG='/a b/&|\x\n%s"#'"'"; cc_render "$H/tpl2.json")" "in a .json file a value's backslashes and quotes are escaped for a JSON string, and its /, &, |, % and the rest are literal"
printf 'dylib insert @avxemu@/lib\n' > "$H/recipe2"
h_assert_eq 'dylib insert /a\ b/&|\\x\\n%s\"\#\'"'"'\	/avxemu/lib' "$(CC_MG="/a b/&|\\x\\n%s\"#'$(printf '\t')"; cc_render "$H/recipe2")" "in the recipe a value's blanks, quotes, backslashes and # are escaped as drydock reads them, and the rest is literal"
printf '@avxemu@/lib\n' > "$H/tpl3.json"
h_assert_eq '/t\tn\nr\rc\u0001e\u001f/avxemu/lib' "$(CC_MG="$(printf '/t\tn\nr\rc\001e\037')"; cc_render "$H/tpl3.json")" "in a .json file a tab, newline, carriage return and other control characters are escaped for a JSON string"
h_assert_fails cc_render "$H/no such template"

# spec: tree/libexec/claude-code/lib.sh cc_render -- settings.json's hook runs in a shell, so its value is quoted for one, then escaped for JSON
Q="$H/it's \"q\" \\b	t"
mkdir -p "$Q/claude-code"
ln -s "$T" "$Q/claude-code/current"
hookcmd="$(XDG_DATA_HOME="$Q"; cc_render "$T/share/claude-code/settings.json" | "$CC_PYTHON" -c 'import json,sys; print(json.load(sys.stdin)["hooks"]["SessionEnd"][0]["hooks"][0]["command"])')"
h_assert_eq "1 $Q/claude-code/current/libexec/claude-code/prepare" "$(sh -c "set -- $hookcmd; printf '%s %s' \"\$#\" \"\$1\"")" "under a data home holding ', \", \\ and a tab, the hook is valid JSON whose command a shell runs as the one word naming prepare"
rm -rf "$Q"

# spec: tree/libexec/claude-code/lib.sh cc_rendered_dir -- each tree renders into its own directory
RDP="$CC_STATE/rendered/pkg-$(printf '%s' "$PT" | shasum -a 256 | cut -c1-16)"
h_assert_eq "$RDP" "$(cc_rendered_dir)" "the pkg renders into pkg-<16 hex of sha256 of its tree>"
mkdir -p "$PT/deps"
h_assert_eq "$CC_STATE/rendered/standalone-$(printf '%s' "$PT" | shasum -a 256 | cut -c1-16)" "$(cc_rendered_dir)" "an archive renders into standalone-<16 hex of sha256 of its tree>"
h_assert_eq "$CC_STATE/rendered/pkg-0123" "$(CC_RENDERED_DIR="$CC_STATE/rendered/pkg-0123"; cc_rendered_dir)" "a launcher's CC_RENDERED_DIR stands for it, computed once"
rmdir "$PT/deps"
h_assert_eq "$RDP/settings.json" "$(cc_rendered settings.json)" "cc_rendered writes into that directory"
h_assert_eq "" "$(CC_RENDERED_DIR=x; cc_init "$H/links/hop1"; printf %s "$CC_RENDERED_DIR")" "cc_init forgets any inherited CC_RENDERED_DIR"

h_cdn_publish 2.1.5
h_cdn_latest 2.1.5
h_assert_eq 2.1.5 "$(cat "$H/cdn/latest")" "cdn latest"
h_assert_contains "$(cat "$H/cdn/2.1.5/manifest.json")" "\"checksum\": \"$(cc_sha256 "$H/cdn/2.1.5/darwin-x64/claude")\"" "manifest checksum"
out="$("$H/cdn/2.1.5/darwin-x64/claude" a "b c")"
h_assert_contains "$out" "fake-claude 2.1.5" "fake claude banner"
h_assert_contains "$out" "arg:b c" "fake claude argv"
h_assert_contains "$out" "env:CLAUDE_ENV_FILE=" "fake claude env"

h_cdn_publish 2.1.6 extra-content-marker
h_assert_contains "$(cat "$H/cdn/2.1.6/darwin-x64/claude")" "# extra-content-marker" "publish CONTENT"
h_assert_fails test "$(cc_sha256 "$H/cdn/2.1.6/darwin-x64/claude")" = "$(cc_sha256 "$H/cdn/2.1.5/darwin-x64/claude")"
h_assert_contains "$(grep -c checksum "$H/cdn/2.1.5/manifest.json")" 2 "manifest has two platform checksums"
h_assert_eq "darwin-arm64" "$(grep -o "darwin-[a-z0-9]*" "$H/cdn/2.1.5/manifest.json" | head -n 1)" "arm64 listed first"

r=$(cc_note hello 2>&1 >/dev/null)
h_assert_eq "claude: hello" "$r" "cc_note"
rc=0; r=$( (cc_die boom) 2>&1 ) || rc=$?
h_assert_eq 1 "$rc" "cc_die status"
h_assert_eq "claude: boom" "$r" "cc_die message"

R="$T/share/claude-code"
h_assert_eq "$(cc_sha256 "$R/recipe")" "$(cat "$R/recipe-id")" "recipe-id is recipe sha"
h_assert_eq "avxemu https://example.invalid/avxemu/releases
fakert https://example.invalid/fakert/releases" "$(cat "$R/requires")" "requires lines"
h_assert_eq 2 "$(wc -l < "$R/requires" | tr -d " ")" "requires has two lines"
h_assert_ok test -f "$H/root/usr/local/mavergreen/avxemu/mavergreen.plist"
h_assert_ok test -f "$H/root/usr/local/mavergreen/fakert/mavergreen.plist"

h_fake_drydock
printf '# fake recipe\n' | "$T/libexec/drydock-macho-rewrite" "$H/sum" "$H/sum.out"
h_assert_contains "$(tail -n 1 "$H/sum.out")" "# patched-by-fake $(cc_sha256 "$T/share/claude-code/recipe")" "drydock marker"
h_assert_eq 1 "$(wc -l < "$H/drydock.log" | tr -d ' ')" "drydock log"
echo sum > "$H/drydock-refuses"
rc=0; printf 'x\n' | "$T/libexec/drydock-macho-rewrite" "$H/sum" "$H/sum.out2" || rc=$?
h_assert_eq 3 "$rc" "drydock refuses"
h_assert_absent "$H/sum.out2" "refused writes nothing"
h_assert_contains "$(sysctl -n machdep.cpu.features)" " AVX1.0 " "fake sysctl features"
h_assert_contains "$(sysctl -n machdep.cpu.leaf7_features)" " AVX2 " "fake sysctl leaf7"
h_done
