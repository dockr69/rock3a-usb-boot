#!/usr/bin/env bash
# Clone the running Radxa Debian system (SD card) to a USB drive – with fresh UUIDs.
# Recreates the Radxa layout (config / efi / rootfs), copies everything with rsync and
# rewrites /etc/fstab, /etc/kernel/cmdline and extlinux.conf on the copy.
# Without new UUIDs the kernel would find root= twice (SD + USB).
#
#   sudo ./scripts/clone-to-usb.sh /dev/sdX      # ERASES /dev/sdX
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Please run as root: sudo $0 $*"; exit 1; }

DEV="${1:?usage: $0 /dev/sdX}"
MNT=/mnt/usbroot

[ "$(lsblk -dno TRAN "$DEV")" = "usb" ] || { echo "$DEV is not a USB disk"; exit 1; }
findmnt -rno SOURCE | grep -q "^$DEV" && { echo "$DEV is mounted"; exit 1; }
lsblk -o NAME,SIZE,MODEL,FSTYPE,LABEL "$DEV"
read -r -p "ERASE $DEV and clone the running system onto it? (yes) " a; [ "$a" = "yes" ] || exit 1

command -v rsync >/dev/null || { apt-get update -qq; apt-get install -y -qq rsync >/dev/null; }

# --- partition: same layout as the Radxa image ---
wipefs -qa "$DEV"?* 2>/dev/null || true
wipefs -qa "$DEV"
dd if=/dev/zero of="$DEV" bs=1M count=32 conv=fsync status=none
sfdisk -q "$DEV" <<'EOF'
label: gpt
start=32768, size=32768, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="config"
start=65536, size=614400, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="efi", attrs="LegacyBIOSBootable"
start=679936, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="rootfs", attrs="LegacyBIOSBootable"
EOF
partprobe "$DEV"; udevadm settle; sleep 2
P1="${DEV}1"; P2="${DEV}2"; P3="${DEV}3"
mkfs.vfat -F 16 -n config "$P1" >/dev/null
mkfs.vfat -F 16 -n efi "$P2" >/dev/null
mkfs.ext4 -q -F -L rootfs "$P3"
udevadm settle

uuid() { blkid -s UUID -o value "$1"; }
OLD_ROOT=$(findmnt -no UUID /)
OLD_CFG=$(awk '$2=="/config"{sub("UUID=","",$1); print $1}' /etc/fstab)
OLD_EFI=$(awk '$2=="/boot/efi"{sub("UUID=","",$1); print $1}' /etc/fstab)
NEW_ROOT=$(uuid "$P3"); NEW_CFG=$(uuid "$P1"); NEW_EFI=$(uuid "$P2")

# --- copy ---
mkdir -p "$MNT"; mount "$P3" "$MNT"
trap 'umount "$MNT/boot/efi" "$MNT/config" "$MNT" 2>/dev/null || true' EXIT
echo "==> copying rootfs (this takes a while from a slow SD card)"
rsync -aHAXx --numeric-ids --info=progress2 --exclude='/var/cache/apt/archives/*.deb' --exclude="$MNT" / "$MNT/"
mkdir -p "$MNT/config" "$MNT/boot/efi"
mount "$P1" "$MNT/config";   [ -d /config ]   && rsync -rt /config/   "$MNT/config/"   || true
mount "$P2" "$MNT/boot/efi"; [ -d /boot/efi ] && rsync -rt /boot/efi/ "$MNT/boot/efi/" || true

# --- fresh UUIDs on the copy ---
sed -i -e "s/$OLD_ROOT/$NEW_ROOT/g" \
       ${OLD_CFG:+-e "s/$OLD_CFG/$NEW_CFG/g"} ${OLD_EFI:+-e "s/$OLD_EFI/$NEW_EFI/g"} "$MNT/etc/fstab"
for f in "$MNT/etc/kernel/cmdline" "$MNT/boot/extlinux/extlinux.conf"; do
  [ -f "$f" ] && sed -i "s/$OLD_ROOT/$NEW_ROOT/g" "$f"
done
if grep -rqs "$OLD_ROOT" "$MNT/etc/fstab" "$MNT/etc/kernel/cmdline" "$MNT/boot/extlinux/extlinux.conf"; then
  echo "WARNING: old root UUID still referenced on the copy"
fi
sync
echo "Done: root=UUID=$NEW_ROOT on $P3"
