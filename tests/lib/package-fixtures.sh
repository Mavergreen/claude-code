# platform: host-agnostic
# spec: package tests exercise payload and identity independently of Apple Installer; runtime acceptance stays in the VM.
. "$H_REPO/build/msc.sh"
STEVEDORE="$(sh "$SHIPYARD_SCRIPTS/fetch_stevedore.sh")"
export STEVEDORE
: "${SOURCE_DATE_EPOCH:=1600000000}"
export SOURCE_DATE_EPOCH
fixture_component() {
  "$STEVEDORE" component --root "$1" --identifier "$2" --version 1 --install-location / \
    --mtime "$SOURCE_DATE_EPOCH" --out "$3"
}
fixture_product() {
  _fp_out=$1; shift
  printf '<installer-gui-script minSpecVersion="1"><choices-outline>\n' > "$H/Distribution"
  for _fp_pkg in "$@"; do
    [ "$_fp_pkg" != --package ] || continue
    _fp_id="$(sh "$SHIPYARD_SCRIPTS/pkg_read.sh" facts "$_fp_pkg" | awk '$3 == "version" {print $2}')"
    printf '<line choice="%s"/>\n' "$_fp_id" >> "$H/Distribution"
  done
  printf '</choices-outline>\n' >> "$H/Distribution"
  for _fp_pkg in "$@"; do
    [ "$_fp_pkg" != --package ] || continue
    _fp_id="$(sh "$SHIPYARD_SCRIPTS/pkg_read.sh" facts "$_fp_pkg" | awk '$3 == "version" {print $2}')"
    printf '<choice id="%s"><pkg-ref id="%s"/></choice>\n' "$_fp_id" "$_fp_id" >> "$H/Distribution"
    printf '<pkg-ref id="%s" version="1">#%s</pkg-ref>\n' "$_fp_id" "$(basename "$_fp_pkg")" >> "$H/Distribution"
  done
  printf '</installer-gui-script>\n' >> "$H/Distribution"
  "$STEVEDORE" product --distribution "$H/Distribution" --mtime "$SOURCE_DATE_EPOCH" "$@" --out "$_fp_out"
}
