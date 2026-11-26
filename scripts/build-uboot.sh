#!/usr/bin/env bash
# Build mainline U-Boot for the Radxa ROCK 3A natively on the board (arm64).
# Uses Rockchip's DDR init blob (TPL) and BL31 from rkbin; USB comes first in the boot order.
#
#   sudo ./scripts/build-uboot.sh
#   -> /usr/local/src/uboot/u-boot-<ver>/u-boot-rockchip.bin       (SD/eMMC, sector 64)
#   -> /usr/local/src/uboot/u-boot-<ver>/u-boot-rockchip-spi.bin   (SPI NOR, offset 0)
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Please run as root: sudo $0"; exit 1; }

UBOOT_VER="${UBOOT_VER:-2026.10}"
DDR="rk3568_ddr_1560MHz_v1.26.bin"
BL31="rk3568_bl31_v1.46.elf"
BOOT_ORDER="${BOOT_ORDER:-usb mmc1 mmc0 nvme scsi pxe dhcp spi}"
W=/usr/local/src/uboot
RKBIN=https://raw.githubusercontent.com/rockchip-linux/rkbin/master/bin/rk35

# checksums of the files this was tested with
SUMS="f943a88389c8fd70a6b0d061a88267465e143c7ca6ea2b75837ab20f5b60c739  u-boot-2026.10.tar.gz
acb4e054298f0f0c8471dd3d45de07a1c77b67e687ec6e77ede365a087f1d95a  $DDR
c81ac7e8e1fd727cf7f0db62a9aaea760bde2b270e34d98eb264a264b86df749  $BL31"

export DEBIAN_FRONTEND=noninteractive
echo "==> Build dependencies"
apt-get update -qq
apt-get install -y -qq build-essential bc bison flex libssl-dev libgnutls28-dev python3-dev \
  python3-pyelftools python3-setuptools swig uuid-dev device-tree-compiler curl >/dev/null

echo "==> Downloading U-Boot $UBOOT_VER + rkbin blobs"
mkdir -p "$W" && cd "$W"
[ -s "u-boot-$UBOOT_VER.tar.gz" ] || \
  curl -fsSL -o "u-boot-$UBOOT_VER.tar.gz" "https://github.com/u-boot/u-boot/archive/refs/tags/v$UBOOT_VER.tar.gz"
[ -s "$DDR" ]  || curl -fsSL -o "$DDR"  "$RKBIN/$DDR"
[ -s "$BL31" ] || curl -fsSL -o "$BL31" "$RKBIN/$BL31"
if [ "$UBOOT_VER" = "2026.10" ]; then
  sha256sum -c - <<<"$SUMS"
else
  sha256sum "u-boot-$UBOOT_VER.tar.gz"; sha256sum -c - <<<"$(tail -2 <<<"$SUMS")"
fi

rm -rf "u-boot-$UBOOT_VER"
tar xzf "u-boot-$UBOOT_VER.tar.gz"
cd "u-boot-$UBOOT_VER"

echo "==> Configuring rock-3a-rk3568 (boot order: $BOOT_ORDER)"
export BL31="$W/$BL31" ROCKCHIP_TPL="$W/$DDR"
make rock-3a-rk3568_defconfig >/dev/null
./scripts/config --enable USE_PREBOOT --set-str PREBOOT "setenv boot_targets '$BOOT_ORDER'"
make olddefconfig >/dev/null

echo "==> Compiling (about 5 min on the board)"
make -j"$(nproc)" > build.log 2>&1 || { tail -40 build.log; exit 1; }
ls -l "$PWD/u-boot-rockchip.bin" "$PWD/u-boot-rockchip-spi.bin"
