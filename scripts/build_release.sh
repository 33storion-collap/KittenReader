#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_SRC="$ROOT/build/KittenReader.app"
DIST_DIR="$ROOT/dist"

cd "$ROOT"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/macos/Info.plist")"
ARCH="arm64"
DMG_NAME="KittenReader-${VERSION}-${ARCH}.dmg"
ZIP_NAME="KittenReader-${VERSION}-${ARCH}.zip"
SHA_NAME="SHA256SUMS.txt"

echo "=== 1. Building standalone signed app (v${VERSION}) ==="
"$ROOT/scripts/build_app.sh" --standalone
codesign --verify --deep --strict "$APP_SRC"

PYC_COUNT="$(find "$APP_SRC" \( -name '*.pyc' -o -name '__pycache__' \) | wc -l | tr -d ' ')"
if [[ "$PYC_COUNT" != "0" ]]; then
  echo "ERROR: Found $PYC_COUNT Python bytecode entries inside $APP_SRC" >&2
  exit 1
fi

mkdir -p "$DIST_DIR"

echo "=== 2. Building ${ZIP_NAME} (ditto preserves macOS signatures & symlinks) ==="
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_SRC" "$DIST_DIR/$ZIP_NAME"

echo "=== 3. Building ${DMG_NAME} (styled Smoky Fire Retina installer + UDZO compressed) ==="
STAGE="$(mktemp -d /tmp/kittenreader_dmg_stage.XXXXXX)"
RW_DMG="$(mktemp -u /tmp/kittenreader_dmg_rw.XXXXXX).dmg"
BG_BIN="$(mktemp -u /tmp/kittenreader_make_dmg_bg.XXXXXX)"
VOL_NAME="KittenReader ${VERSION}"
DMG_THEME="${DMG_THEME:-smokyFire}"
MNT=""
RW_DEV=""
UNZIP_TMP=""
cleanup() {
  if [[ -n "$RW_DEV" ]]; then
    hdiutil detach "$RW_DEV" -quiet >/dev/null 2>&1 || hdiutil detach "$RW_DEV" -force -quiet >/dev/null 2>&1 || true
  fi
  if [[ -n "$MNT" ]]; then
    hdiutil detach "$MNT" -quiet >/dev/null 2>&1 || true
    rmdir "$MNT" 2>/dev/null || true
  fi
  [[ -z "$UNZIP_TMP" ]] || rm -rf "$UNZIP_TMP"
  rm -f "$RW_DMG" "$BG_BIN"
  rm -rf "$STAGE"
}
trap cleanup EXIT

/usr/bin/ditto "$APP_SRC" "$STAGE/KittenReader.app"
ln -s /Applications "$STAGE/Applications"

# Render Retina (@1x+@2x) Smoky Fire installer background directly matching app theme
mkdir -p "$STAGE/.background"
clang -O2 -fobjc-arc -Wall -Wextra -Werror -mmacosx-version-min=14.0 -framework Cocoa \
  "$ROOT/scripts/make_dmg_bg.m" -o "$BG_BIN"
"$BG_BIN" --out "$STAGE/.background/dmg-background.tiff" --version "$VERSION" --theme "$DMG_THEME"
rm -f "$BG_BIN"

if [[ -f "$ROOT/assets/AppIcon.icns" ]]; then
  cp "$ROOT/assets/AppIcon.icns" "$STAGE/.VolumeIcon.icns"
fi

# Create temporary read-write DMG with comfortable headroom for Finder .DS_Store styling
STAGE_MB="$(du -sm "$STAGE" | awk '{print $1}')"
RW_SIZE_MB="$((STAGE_MB + 40))"
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size "${RW_SIZE_MB}m" \
  -ov \
  "$RW_DMG" >/dev/null

# Attach browsable so Finder can write the styled .DS_Store (window size, background, icon positions)
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
RW_DEV="$(echo "$ATTACH_OUT" | awk '/^\/dev\/disk/ {print $1; exit}')"
RW_MNT="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -n "$RW_MNT" && -d "$RW_MNT" ]]; then
  RW_VOL="$(basename "$RW_MNT")"
  # Style Finder window only when a macOS GUI session with Finder is available
  if pgrep -x Finder >/dev/null 2>&1; then
    osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "${RW_VOL}"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    delay 0.4
    set bounds of w to {220, 140, 860, 624}
    delay 0.3
    set viewOptions to the icon view options of w
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set text size of viewOptions to 13
    set label position of viewOptions to bottom
    set background picture of viewOptions to file ".background:dmg-background.tiff"
    set position of item "KittenReader.app" of w to {178, 217}
    set position of item "Applications" of w to {462, 217}
    set bounds of w to {220, 140, 860, 624}
    update without registering applications
    delay 1.2
    close
  end tell
end tell
APPLESCRIPT
  fi
  # Apply custom volume icon AFTER Finder closes (Finder update can strip pre-staged .VolumeIcon.icns)
  if [[ -f "$ROOT/assets/AppIcon.icns" ]]; then
    cp "$ROOT/assets/AppIcon.icns" "$RW_MNT/.VolumeIcon.icns"
  fi
  if command -v SetFile >/dev/null 2>&1; then
    [[ -f "$RW_MNT/.VolumeIcon.icns" ]] && SetFile -a C "$RW_MNT" 2>/dev/null || true
    [[ -d "$RW_MNT/.background" ]] && SetFile -a V "$RW_MNT/.background" 2>/dev/null || true
  fi
  sync
  sleep 0.4
  # In-place exact-length bplist00 polish inside .DS_Store:
  # - Force ShowTabView=False so Finder never adds a stray tab bar onto the 640x400 installer canvas
  # - Match icvp fallback backgroundColor to the active dark theme (instead of blinding white)
  if [[ -f "$RW_MNT/.DS_Store" ]]; then
    python3 -B - "$RW_MNT/.DS_Store" "$DMG_THEME" <<'PY'
import plistlib, struct, sys

ds_path, theme = sys.argv[1], sys.argv[2]
bg_rgb = {
    "pineEmber": (16 / 255.0, 36 / 255.0, 36 / 255.0),
    "obsidianPlum": (32 / 255.0, 18 / 255.0, 27 / 255.0),
}.get(theme, (16 / 255.0, 12 / 255.0, 8 / 255.0))

data = bytearray(open(ds_path, "rb").read())

def patch_bplist_inplace(buf: bytearray, start: int, length: int):
    blob = bytearray(buf[start:start + length])
    if len(blob) < 40 or not blob.startswith(b"bplist00"):
        return
    try:
        obj = plistlib.loads(bytes(blob))
    except Exception:
        return
    if not isinstance(obj, dict):
        return

    # Parse bplist00 trailer & root dict object references
    offset_size, ref_size, num_objs, top_obj, off_table = struct.unpack(">6xBBQQQ", blob[-32:])
    def obj_off(i: int) -> int:
        p = off_table + i * offset_size
        return int.from_bytes(blob[p:p + offset_size], "big")
    def read_int(pos: int):
        marker = blob[pos]
        if (marker & 0xF0) != 0x10:
            raise ValueError("not int")
        nbytes = 1 << (marker & 0x0F)
        return int.from_bytes(blob[pos + 1:pos + 1 + nbytes], "big"), pos + 1 + nbytes
    def read_str(i: int):
        p = obj_off(i)
        m = blob[p]
        kind, count = m & 0xF0, m & 0x0F
        p += 1
        if count == 0x0F:
            count, p = read_int(p)
        if kind == 0x50:
            return blob[p:p + count].decode("ascii", "replace")
        if kind == 0x60:
            return blob[p:p + count * 2].decode("utf-16-be", "replace")
        return None

    rp = obj_off(top_obj)
    rm = blob[rp]
    if (rm & 0xF0) != 0xD0:
        return
    cnt = rm & 0x0F
    rp += 1
    if cnt == 0x0F:
        cnt, rp = read_int(rp)
    k_refs = [int.from_bytes(blob[rp + j * ref_size:rp + (j + 1) * ref_size], "big") for j in range(cnt)]
    v_start = rp + cnt * ref_size
    v_refs = [int.from_bytes(blob[v_start + j * ref_size:v_start + (j + 1) * ref_size], "big") for j in range(cnt)]

    from collections import Counter
    ref_counts = Counter(v_refs)
    changed = False
    color_targets = {
        "backgroundColorRed": bg_rgb[0],
        "backgroundColorGreen": bg_rgb[1],
        "backgroundColorBlue": bg_rgb[2],
    }
    color_refs = {k: vr for kr, vr in zip(k_refs, v_refs) if (k := read_str(kr)) in color_targets}
    shared_color_ref = None
    if len(color_refs) == 3 and len(set(color_refs.values())) == 1:
        only_vr = next(iter(color_refs.values()))
        if ref_counts[only_vr] == 3:
            shared_color_ref = only_vr

    for kr, vr in zip(k_refs, v_refs):
        kname = read_str(kr)
        vp = obj_off(vr)
        if kname == "ShowTabView" and blob[vp] == 0x09 and ref_counts[vr] == 1:
            blob[vp] = 0x08  # True -> False (exact same 1-byte length)
            changed = True
        elif kname in color_targets and blob[vp] == 0x23:
            if ref_counts[vr] == 1:
                blob[vp + 1:vp + 9] = struct.pack(">d", color_targets[kname])
                changed = True
            elif vr == shared_color_ref:
                lum = sum(bg_rgb) / 3.0
                blob[vp + 1:vp + 9] = struct.pack(">d", lum)
                changed = True

    if changed:
        verified = plistlib.loads(bytes(blob))
        if "ShowTabView" in verified:
            assert verified["ShowTabView"] is False
        buf[start:start + length] = blob

idx = data.find(b"bplist00")
while idx >= 0:
    if idx >= 4:
        length = int.from_bytes(data[idx - 4:idx], "big")
        if 40 <= length <= len(data) - idx:
            patch_bplist_inplace(data, idx, length)
    idx = data.find(b"bplist00", idx + 8)

open(ds_path, "wb").write(data)
PY
  fi
  # Clean Finder fsevents noise and ensure .DS_Store is flushed to disk before detaching
  rm -rf "$RW_MNT/.fseventsd" 2>/dev/null || true
  sync
  sleep 0.4
fi

hdiutil detach "$RW_DEV" -quiet || { sleep 2; hdiutil detach "$RW_DEV" -force -quiet; }
RW_DEV=""

rm -f "$DIST_DIR/$DMG_NAME"
hdiutil convert "$RW_DMG" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "$DIST_DIR/$DMG_NAME"
rm -f "$RW_DMG"

echo "=== 4. Generating ${SHA_NAME} ==="
(
  cd "$DIST_DIR"
  shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > "$SHA_NAME"
)

echo "=== 5. Verifying release artifacts ==="
(
  cd "$DIST_DIR"
  shasum -a 256 -c "$SHA_NAME"
)

MNT="$(mktemp -d /tmp/kittenreader_dmg_mnt.XXXXXX)"
hdiutil attach "$DIST_DIR/$DMG_NAME" -mountpoint "$MNT" -nobrowse -readonly >/dev/null
codesign --verify --deep --strict "$MNT/KittenReader.app"
test -L "$MNT/Applications"
test -f "$MNT/.background/dmg-background.tiff"
tiffutil -info "$MNT/.background/dmg-background.tiff" | grep -q "Resolution: 144, 144"
test -f "$MNT/.VolumeIcon.icns"
if pgrep -x Finder >/dev/null 2>&1; then
  test -f "$MNT/.DS_Store"
fi
hdiutil detach "$MNT" >/dev/null
rmdir "$MNT"
MNT=""

UNZIP_TMP="$(mktemp -d /tmp/kittenreader_zip_chk.XXXXXX)"
/usr/bin/ditto -x -k "$DIST_DIR/$ZIP_NAME" "$UNZIP_TMP"
codesign --verify --deep --strict "$UNZIP_TMP/KittenReader.app"
rm -rf "$UNZIP_TMP"
UNZIP_TMP=""

echo ""
echo "Release artifacts ready in $DIST_DIR:"
ls -lh "$DIST_DIR"
cat "$DIST_DIR/$SHA_NAME"
