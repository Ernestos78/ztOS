#!/usr/bin/env bash
set -euo pipefail

BOOT_IMG="${BOOT_IMG:-out/ztos-star2lte-boot.img}"
ROOT_IMG="${ROOT_IMG:-build/ztos/star2lte/root.img}"
OUT_DIR="${OUT_DIR:-release-assets}"
PKG_DIR="${PKG_DIR:-ztos-star2lte-twrp-xz}"
ZIP_NAME="${ZIP_NAME:-ztos-star2lte-twrp-xz.zip}"
XZ_PRESET="${XZ_PRESET:--9e}"
MAX_ZIP_BYTES="${MAX_ZIP_BYTES:-2147483647}"

[ -s "$BOOT_IMG" ] || { echo "missing boot image: $BOOT_IMG" >&2; exit 1; }
[ -s "$ROOT_IMG" ] || { echo "missing root image: $ROOT_IMG" >&2; exit 1; }

rm -rf "$PKG_DIR" "$OUT_DIR"
mkdir -p "$PKG_DIR/META-INF/com/google/android" "$OUT_DIR"

printf '# dummy\n' > "$PKG_DIR/META-INF/com/google/android/updater-script"

cat > "$PKG_DIR/META-INF/com/google/android/update-binary" <<'BINARY'
#!/sbin/sh
set -e
# a failed unzip or xz must fail the whole pipe, not only a failed dd
set -o pipefail

OUTFD="$2"
ZIPFILE="$3"
BOOT_DEV="/dev/block/by-name/BOOT"
USER_DEV="/dev/block/by-name/USERDATA"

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
ui_print " ztOS star2lte (SM-G965F) TWRP XZ zip"
ui_print " FULL: boot.img -> BOOT; root.img.xz -> USERDATA"
ui_print " USERDATA WILL BE ERASED. EFS/modem/RECOVERY/VENDOR untouched."
ui_print "======================================="

[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "zip file not found: $ZIPFILE"

DEVICE="$(getprop ro.product.device 2>/dev/null || true)"
[ "$DEVICE" = "star2lte" ] || abort "device is '$DEVICE', expected star2lte/SM-G965F; refusing"

[ -e "$BOOT_DEV" ] || abort "missing $BOOT_DEV"
[ -e "$USER_DEV" ] || abort "missing $USER_DEV"

UNZIP=""
if command -v unzip >/dev/null 2>&1; then UNZIP="unzip"; fi
if [ -z "$UNZIP" ] && command -v busybox >/dev/null 2>&1; then UNZIP="busybox unzip"; fi
[ -n "$UNZIP" ] || abort "no unzip found in TWRP"

XZ=""
if command -v xz >/dev/null 2>&1; then XZ="xz"; fi
if [ -z "$XZ" ] && command -v busybox >/dev/null 2>&1 && busybox xz -h >/dev/null 2>&1; then XZ="busybox xz"; fi
[ -n "$XZ" ] || abort "no xz support found in TWRP; use TWRP with xz or decompress root.img.xz on PC"

# /sdcard lives inside USERDATA: writing the root there would overwrite this zip
case "$ZIPFILE" in
  /data/*|/sdcard/*|/storage/emulated/*) abort "zip is on internal storage; use microSD, USB-OTG or adb sideload" ;;
esac
# a mounted /data writes its cached superblock back over the new filesystem
umount /sdcard 2>/dev/null || true
umount /data 2>/dev/null || true
REAL_USER="$(readlink -f "$USER_DEV")"
if grep -qE "^($USER_DEV|$REAL_USER) | /data " /proc/mounts; then
  abort "USERDATA is still mounted; unmount Data in TWRP > Mount and retry"
fi

ui_print "Device OK: $DEVICE; BOOT=$BOOT_DEV; USERDATA=$USER_DEV; XZ=$XZ"

ui_print "Flashing boot.img to BOOT..."
$UNZIP -p "$ZIPFILE" boot.img | dd of="$BOOT_DEV" bs=4M 2>/tmp/ztos-boot-dd.log || abort "boot flash failed"
sync

ui_print "Flashing compressed root.img.xz to USERDATA (slow, no progress)..."
$UNZIP -p "$ZIPFILE" root.img.xz | $XZ -dc | dd of="$USER_DEV" bs=4M 2>/tmp/ztos-root-dd.log || abort "root.img.xz flash failed"
sync

if command -v e2fsck >/dev/null 2>&1; then
  ui_print "Checking the written filesystem..."
  e2fsck -fn "$USER_DEV" >/tmp/ztos-fsck.log 2>&1 || abort "filesystem check failed, see /tmp/ztos-fsck.log"
fi

ui_print "Done. Reboot system manually. Keep backups ready."
exit 0
BINARY
chmod 755 "$PKG_DIR/META-INF/com/google/android/update-binary"

cp "$BOOT_IMG" "$PKG_DIR/boot.img"

xz -T0 "$XZ_PRESET" -c "$ROOT_IMG" > "$PKG_DIR/root.img.xz"

cat > "$PKG_DIR/README.txt" <<'TXT'
ztOS star2lte (Samsung Galaxy S9+, SM-G965F) - single-file TWRP FULL zip
EXPERIMENTAL / NOT HARDWARE VERIFIED

One unsplit zip. No GitHub artifact splitting.
Contents:
- boot.img (ztOS star2lte boot)
- root.img.xz (raw ext4 root.img 10 GiB compressed XZ; decompressed before dd)
- META-INF TWRP updater

Flash in TWRP 3.7.0_9-0 only on ro.product.device=star2lte.
FULL writes:
  boot.img -> /dev/block/by-name/BOOT (sda10)
  root.img.xz -> xz -dc -> /dev/block/by-name/USERDATA (sda25)
USERDATA IS ERASED. Backup Boot + EFS. Do NOT touch EFS/modem/RECOVERY/VENDOR.

Requires TWRP xz support (command -v xz). If TWRP cannot xz inside zip,
decompress root.img.xz on PC (xz -dc) and use Install Image/manual adb dd.

Built from ztOS starlte structure + star2lte target on GitHub Actions.
Hardware not fully verified: check boot/initramfs, partition mapping, NVRAM, etc.
TXT

(
  cd "$PKG_DIR"
  sha256sum boot.img root.img.xz README.txt \
    META-INF/com/google/android/update-binary \
    META-INF/com/google/android/updater-script > SHA256SUMS.txt
)

(
  cd "$PKG_DIR"
  zip -0 -r "../$OUT_DIR/$ZIP_NAME" META-INF README.txt SHA256SUMS.txt boot.img root.img.xz
)

SIZE="$(stat -c %s "$OUT_DIR/$ZIP_NAME")"
echo "zip_bytes=$SIZE max=$MAX_ZIP_BYTES"
if [ "$SIZE" -ge "$MAX_ZIP_BYTES" ]; then
  echo "ERROR: single zip exceeds max size; not splitting per request" >&2
  exit 1
fi

ls -lh "$OUT_DIR/$ZIP_NAME" "$PKG_DIR/root.img.xz"
