#!/usr/bin/env bash
set -euo pipefail
PKG_DIR="ztos-starlte-twrp"
rm -rf "$PKG_DIR" release-assets
mkdir -p "$PKG_DIR/META-INF/com/google/android" release-assets

cat > "$PKG_DIR/META-INF/com/google/android/updater-script" <<'SCRIPT'
#MAGISK
SCRIPT

cat > "$PKG_DIR/META-INF/com/google/android/update-binary" <<'BINARY'
#!/sbin/sh
# ztOS starlte (SM-G960F/N) TWRP-flashable zip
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
ui_print " ztOS starlte (SM-G960F/N) - TWRP zip"
ui_print " Reference package (built from starlte guide flow)"
ui_print "======================================="
ui_print "This will:"
ui_print " - flash boot.img to BOOT"
ui_print " - flash root.img to USERDATA (ERASES DATA)"
ui_print "It will NOT touch EFS/modem/RECOVERY/vendor."

[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "zip file not found: $ZIPFILE"

DEVICE="$(getprop ro.product.device 2>/dev/null || true)"
[ "$DEVICE" = "starlte" ] || abort "device is '$DEVICE', expected 'starlte' (SM-G960F/N). Refusing to flash."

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

cp prebuilts/boot/ztos-starlte-boot.img "$PKG_DIR/boot.img"
# Move (not copy) to avoid 10GB duplication on runner disk.
mv build/ztos/starlte/root.img "$PKG_DIR/root.img"

cat > "$PKG_DIR/README.txt" <<'TXT'
ztOS starlte (Samsung Galaxy S9, SM-G960F/N) - TWRP-flashable package

Built following the official starlte guide flow:
- boot image from prebuilts/boot/ztos-starlte-boot.img
- rootfs built with: installer/ztos build --target starlte

This zip is intended for TWRP Install on starlte only.
It flashes:
  - boot.img  -> /dev/block/by-name/BOOT
  - root.img  -> /dev/block/by-name/USERDATA  (ERASES USER DATA)

It does NOT touch EFS/modem/RECOVERY/vendor.

Safety:
- Backup Boot + EFS before flashing.
- Keep stock firmware / Odin-Heimdall restore path ready.
- If boot fails, restore Boot backup from TWRP.
TXT

(cd "$PKG_DIR" && sha256sum boot.img root.img README.txt META-INF/com/google/android/update-binary META-INF/com/google/android/updater-script > SHA256SUMS.txt)
# -0 store: root.img is already a raw ext4 image; compression would be slow and wasteful.
# Add small files first, then move root.img into zip (-m) to save disk.
(cd "$PKG_DIR" && zip -0 -r ../release-assets/ztos-starlte-twrp.zip META-INF README.txt SHA256SUMS.txt boot.img)
(cd "$PKG_DIR" && zip -0 -m ../release-assets/ztos-starlte-twrp.zip root.img)
sha256sum "$PKG_DIR/SHA256SUMS.txt" > release-assets/SHA256SUMS-inside.txt
cp "$PKG_DIR/SHA256SUMS.txt" release-assets/SHA256SUMS-inside.txt
ls -lh release-assets/
