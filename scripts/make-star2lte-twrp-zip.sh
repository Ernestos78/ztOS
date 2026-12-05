#!/usr/bin/env bash
set -euo pipefail

BOOT_IMG="${BOOT_IMG:-out/ztos-star2lte-boot.img}"
ROOT_IMG="${ROOT_IMG:-build/ztos/star2lte/root.img}"
OUT_DIR="${OUT_DIR:-release-assets}"
PKG_DIR="${PKG_DIR:-ztos-star2lte-twrp}"
ZIP_NAME="${ZIP_NAME:-ztos-star2lte-twrp.zip}"

[ -s "$BOOT_IMG" ] || { echo "missing boot image: $BOOT_IMG" >&2; exit 1; }
[ -s "$ROOT_IMG" ] || { echo "missing root image: $ROOT_IMG" >&2; exit 1; }

rm -rf "$PKG_DIR" "$OUT_DIR"
mkdir -p "$PKG_DIR/META-INF/com/google/android" "$OUT_DIR"

cat > "$PKG_DIR/META-INF/com/google/android/updater-script" <<'SCRIPT'
#MAGISK
SCRIPT

cat > "$PKG_DIR/META-INF/com/google/android/update-binary" <<'BINARY'
#!/sbin/sh
# ztOS star2lte (SM-G965F Galaxy S9+) TWRP-flashable zip
# Flashes boot.img to BOOT and root.img to USERDATA. USERDATA WILL BE ERASED.
OUTFD="$2"
ZIPFILE="$3"

ui_print() {
  if [ -n "$OUTFD" ]; then
    echo "ui_print $1" >&"$OUTFD" 2>/dev/null || true
    echo "ui_print" >&"$OUTFD" 2>/dev/null || true
  fi
  echo "$1"
}

abort() {
  ui_print "ERROR: $1"
  exit 1
}

ui_print "======================================="
ui_print " ztOS star2lte (SM-G965F) - TWRP zip"
ui_print " EXPERIMENTAL / USE AT YOUR OWN RISK"
ui_print "======================================="
ui_print "This will:"
ui_print " - flash boot.img to BOOT"
ui_print " - flash root.img to USERDATA (ERASES DATA)"
ui_print "It will NOT touch EFS/modem/RECOVERY/vendor."

[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "zip file not found: $ZIPFILE"

DEVICE="$(getprop ro.product.device 2>/dev/null || true)"
[ "$DEVICE" = "star2lte" ] || abort "device is '$DEVICE', expected 'star2lte' (SM-G965F Galaxy S9+). Refusing to flash."

BOOT_DEV="/dev/block/by-name/BOOT"
USER_DEV="/dev/block/by-name/USERDATA"
[ -e "$BOOT_DEV" ] || abort "missing $BOOT_DEV"
[ -e "$USER_DEV" ] || abort "missing $USER_DEV"

UNZIP=""
if command -v unzip >/dev/null 2>&1; then UNZIP="unzip"; fi
if [ -z "$UNZIP" ] && command -v busybox >/dev/null 2>&1; then UNZIP="busybox unzip"; fi
[ -n "$UNZIP" ] || abort "no unzip found in recovery"

ui_print "Device OK: $DEVICE"
ui_print "BOOT -> $BOOT_DEV"
ui_print "USERDATA -> $USER_DEV"

ui_print "Flashing boot.img to BOOT..."
$UNZIP -p "$ZIPFILE" boot.img | dd of="$BOOT_DEV" bs=4M 2>/tmp/ztos-boot-dd.log || abort "boot flash failed"
sync

ui_print "Flashing root.img to USERDATA (this may take a while)..."
$UNZIP -p "$ZIPFILE" root.img | dd of="$USER_DEV" bs=4M 2>/tmp/ztos-root-dd.log || abort "root flash failed"
sync

ui_print "Done."
ui_print "Reboot system manually. Keep TWRP backup/EFS backup ready."
exit 0
BINARY
chmod 755 "$PKG_DIR/META-INF/com/google/android/update-binary"

cp "$BOOT_IMG" "$PKG_DIR/boot.img"
# Move (not copy) root to save disk space.
mv "$ROOT_IMG" "$PKG_DIR/root.img"

cat > "$PKG_DIR/README.txt" <<'TXT'
ztOS star2lte (Samsung Galaxy S9+, SM-G965F) - TWRP-flashable package
EXPERIMENTAL / NOT HARDWARE VERIFIED

Built following ztOS starlte structure + star2lte bring-up on GitHub Actions:
- boot image: scripts/build-boot.sh --device star2lte (DTB exynos9810-star2lte)
- rootfs built with: installer/ztos build --target star2lte

TWRP Install on star2lte only. It flashes:
  - boot.img  -> /dev/block/by-name/BOOT
  - root.img  -> /dev/block/by-name/USERDATA  (ERASES USER DATA)

It does NOT touch EFS/modem/RECOVERY/vendor.

Safety:
- Backup Boot + EFS before flashing. Keep TWRP in RECOVERY.
- Keep stock firmware / Odin-Heimdall restore path ready.
- If boot fails, restore Boot backup from TWRP.
- Verify ro.product.device == star2lte and partition mapping first.

NOTE: this is based on starlte structure, but star2lte (S9+) needs hardware verification:
boot/DTB reference, Wi-Fi/BT NVRAM, battery 3500mAh, panel/touch, modem/audio.
TXT

(cd "$PKG_DIR" && sha256sum boot.img root.img README.txt META-INF/com/google/android/update-binary META-INF/com/google/android/updater-script > SHA256SUMS.txt)

# store uncompressed; root.img is raw ext4. Move root to save disk.
(cd "$PKG_DIR" && zip -0 -r "../$OUT_DIR/$ZIP_NAME" META-INF README.txt SHA256SUMS.txt boot.img)
(cd "$PKG_DIR" && zip -0 -m "../$OUT_DIR/$ZIP_NAME" root.img)
ls -lh "$OUT_DIR/$ZIP_NAME"
