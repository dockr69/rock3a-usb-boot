#!/bin/bash
# Emergency (macOS): write the Radxa vendor U-Boot (2017.09) from the official Radxa image
# back onto the SD card. Only sectors 64..32767 (idbloader + u-boot.itb) are written –
# partition table and partitions stay untouched.
# Use it if the board does not come up after "uboot-flash.sh test-sd" (SPI is empty then).
#
#   sudo ./scripts/recover-sd-vendor-uboot.sh /dev/diskN path/to/rock-3a_bookworm_*.img
set -euo pipefail
DISK=${1:?"disk, e.g. /dev/disk5 (see: diskutil list external physical)"}
IMG=${2:?"path to the Radxa ROCK 3A image (.img)"}
RDISK=${DISK/disk/rdisk}
[ -f "$IMG" ] || { echo "image not found: $IMG"; exit 1; }
diskutil info "$DISK" | grep -E "Media Name|Disk Size|Removable Media|Device Location"
read -r -p "Write vendor U-Boot to $DISK? (yes) " a; [ "$a" = "yes" ] || exit 1
diskutil unmountDisk "$DISK"
# 32 KiB blocks: skip/seek 1 = sector 64, count 511 = up to sector 32767
dd if="$IMG" of="$RDISK" bs=32k skip=1 seek=1 count=511
sync
diskutil eject "$DISK"
echo "Done – put the card back into the ROCK 3A; it boots with the vendor U-Boot from SD again."
