#!/usr/bin/env bash
# Install mainline U-Boot on a Radxa ROCK 3A – safely, in two steps.
#
#   sudo ./scripts/uboot-flash.sh backup     # save vendor SPI + SD boot area to /root/bootloader-backup
#   sudo ./scripts/uboot-flash.sh test-sd    # mainline U-Boot -> SD card, erase SPI  (then reboot + check)
#   sudo ./scripts/uboot-flash.sh spi        # mainline U-Boot -> SPI NOR             (then the SD is optional)
#   sudo ./scripts/uboot-flash.sh restore    # vendor U-Boot back into SPI (from the backup)
#
# Env: UBOOT_DIR (build dir), SD_DEV (default /dev/mmcblk1), MTD (default /dev/mtd0)
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Please run as root: sudo $0 $*"; exit 1; }

UBOOT_DIR="${UBOOT_DIR:-$(ls -d /usr/local/src/uboot/u-boot-*/ 2>/dev/null | sort -V | tail -1)}"
SD_DEV="${SD_DEV:-/dev/mmcblk1}"
MTD="${MTD:-/dev/mtd0}"
BK=/root/bootloader-backup

need() { [ -e "$1" ] || { echo "missing: $1"; exit 1; }; }

case "${1:-}" in
  backup)
    need "$MTD"; mkdir -p "$BK"
    dd if="$MTD" of="$BK/spi.img" bs=1M status=none
    [ -b "$SD_DEV" ] && dd if="$SD_DEV" of="$BK/sd-sectors64-32767.bin" bs=512 skip=64 count=32704 status=none
    sha256sum "$BK"/*
    ;;

  test-sd)
    IMG="$UBOOT_DIR/u-boot-rockchip.bin"; need "$IMG"; need "$SD_DEV"; need "$MTD"
    [ -e "$BK/spi.img" ] || { echo "run '$0 backup' first"; exit 1; }
    SZ=$(stat -c %s "$IMG")
    FIRST=$(sfdisk -d "$SD_DEV" 2>/dev/null | awk -F'start= *' '/start=/{split($2,a,","); print a[1]; exit}')
    [ -z "$FIRST" ] || [ $(( 64 + (SZ+511)/512 )) -le "$FIRST" ] || { echo "U-Boot would overlap the first partition"; exit 1; }
    dd if="$IMG" of="$SD_DEV" bs=512 seek=64 conv=fsync,notrunc status=none
    cmp -n "$SZ" "$IMG" <(dd if="$SD_DEV" bs=512 skip=64 count=$(( (SZ+511)/512 )) status=none)
    flash_erase "$MTD" 0 0 >/dev/null
    echo "Mainline U-Boot is on the SD card, SPI is empty."
    echo "Reboot now. If the board comes back, run: $0 spi"
    ;;

  spi)
    IMG="$UBOOT_DIR/u-boot-rockchip-spi.bin"; need "$IMG"; need "$MTD"
    flashcp "$IMG" "$MTD"
    cmp -n "$(stat -c %s "$IMG")" "$IMG" "$MTD"
    echo "Mainline U-Boot is in SPI flash (verified). The SD card is no longer needed for booting."
    ;;

  restore)
    need "$MTD"; need "$BK/spi.img"
    flashcp "$BK/spi.img" "$MTD"
    cmp "$BK/spi.img" "$MTD" && echo "Vendor SPI content restored."
    ;;

  *)
    sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
