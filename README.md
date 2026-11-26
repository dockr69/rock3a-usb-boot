<h1 align="center">Radxa ROCK 3A – boot from USB with mainline U-Boot</h1>

<p align="center">
  Get rid of the slow SD card: <b>mainline U-Boot in SPI flash</b>, root filesystem on a <b>USB drive</b>,<br>
  no SD card needed at all. Built and flashed on the board itself, with a safe test step first.
</p>

<p align="center">
  <img alt="Board" src="https://img.shields.io/badge/board-ROCK%203A%20(RK3568)-c51a4a">
  <img alt="U-Boot" src="https://img.shields.io/badge/U--Boot-2026.10%20mainline-0a7ea4">
  <img alt="Boot" src="https://img.shields.io/badge/boot-SPI%20%E2%86%92%20USB-2ea44f">
  <img alt="License MIT" src="https://img.shields.io/badge/license-MIT-blue">
</p>

---

## The problem

The ROCK 3A has a 16 MB SPI NOR flash, and Radxa's tooling happily writes its
U-Boot there (`/usr/lib/u-boot/rock-3a/setup.sh update_spinor`). Its
environment even lists USB first – `boot_targets=usb0 mmc1 nvme0 …` – yet it
**never boots from a USB drive**:

- The vendor U-Boot (`2017.09`, package `u-boot-rock-3a`) has **no USB
  controller nodes in its own device tree**. As far as we can tell it relies on
  the kernel DTB for that, which it reads from the boot medium – the SD card.
- One of the two blue USB 3.0 ports is **OTG** (`usb@fcc00000`, `dr_mode = "otg"`),
  not host. Even on the real host port (`usb@fd000000`) the vendor U-Boot did not boot.

Without a serial console that's a dead end. **Mainline U-Boot** has proper USB
host support for the RK3568 and boots `extlinux.conf` from USB out of the box.

## Result

| | |
|---|---|
| Bootloader | U-Boot **2026.10** (`rock-3a-rk3568_defconfig`) in SPI NOR |
| Boot order | **USB first**, then SD, eMMC, NVMe … |
| Root filesystem | USB drive (`/dev/sda3`) |
| SD card | **not needed** – verified by booting with the card removed |
| Kernel | Debian `6.12.95+deb12-arm64` (bookworm-backports) |

## Before you start

- A ROCK 3A running the **Radxa Debian image from SD** (that's the starting point).
- A USB 3 drive, plugged into the **USB 3.0 host port** – check which bus it is on:
  ```bash
  for b in /sys/bus/usb/devices/usb*; do echo "$(basename $b) $(readlink -f $b | grep -o '[0-9a-f]*\.usb' | tail -1)"; done
  lsusb -t     # fd000000.usb = host port, fcc00000.usb = OTG port
  ```
- **Never unplug the USB root drive while the system runs** – doing it during an
  `apt` run left a half-configured dpkg and a `Bus error`.
- A way to recover if something goes wrong: a Mac/PC with an SD card reader and
  the Radxa image (see [Recovery](#recovery)).

## Step by step

```bash
git clone https://github.com/dockr69/rock3a-usb-boot.git && cd rock3a-usb-boot
```

**1. Clone the running SD system to the USB drive** (fresh UUIDs, so `root=` is unique):

```bash
sudo ./scripts/clone-to-usb.sh /dev/sda        # ERASES /dev/sda
```

**2. Build mainline U-Boot on the board** (~5 min, downloads U-Boot + Rockchip DDR/BL31 blobs, checksums pinned):

```bash
sudo ./scripts/build-uboot.sh
```

**3. Test it from the SD card first** – the SPI is backed up and emptied, so the
BootROM falls through to the SD card, which now carries mainline U-Boot:

```bash
sudo ./scripts/uboot-flash.sh backup
sudo ./scripts/uboot-flash.sh test-sd
sudo reboot
```

After the reboot, the system must come from the USB drive:

```bash
findmnt -no SOURCE /        # /dev/sda3
```

**4. Move U-Boot into SPI flash and drop the SD card:**

```bash
sudo ./scripts/uboot-flash.sh spi
# power off, remove the SD card, power on
```

Done – SPI → mainline U-Boot → USB drive.

> **Tip:** to prove *which* `extlinux.conf` was used, append a marker such as
> `bootsrc=usb` to `/etc/kernel/cmdline` on the USB system (`u-boot-update`
> afterwards) and `bootsrc=sd` to the copy on the SD card, then
> `grep -o 'bootsrc=[a-z]*' /proc/cmdline` after boot.

## Recovery

| Situation | Fix |
|---|---|
| Board stays dark after `test-sd` (SPI is empty) | Write the vendor U-Boot back to the SD card from the Radxa image and boot again: [`scripts/recover-sd-vendor-uboot.sh`](scripts/recover-sd-vendor-uboot.sh) (macOS) – or on Linux: `dd if=rock-3a_….img of=/dev/sdX bs=32k skip=1 seek=1 count=511`. Partitions stay untouched. |
| Want the vendor U-Boot back in SPI | `sudo ./scripts/uboot-flash.sh restore` (uses the backup from step 3) or Radxa's `setup.sh update_spinor` |
| SPI holds a broken loader | Maskrom mode + `rkdeveloptool` (see Radxa's docs). Not needed here – that's what the SD test step is for. |

## How the boot order is changed

Mainline's default for Rockchip is `mmc1 mmc0 nvme scsi usb pxe dhcp spi`.
`build-uboot.sh` puts USB first with a preboot command – no source patches:

```bash
./scripts/config --enable USE_PREBOOT \
  --set-str PREBOOT "setenv boot_targets 'usb mmc1 mmc0 nvme scsi pxe dhcp spi'"
```

Override it with `BOOT_ORDER="…" sudo ./scripts/build-uboot.sh`.

## Notes & learnings

- **Cloning needs new UUIDs.** A 1:1 copy has the same root UUID as the SD card –
  with both inserted the kernel finds `root=UUID=…` twice. `clone-to-usb.sh`
  formats fresh filesystems and rewrites `/etc/fstab`, `/etc/kernel/cmdline`
  and `extlinux.conf`. `/etc/kernel/cmdline` matters: `u-boot-update` rebuilds
  `extlinux.conf` from it on every kernel update.
- **The partitions keep the "legacy BIOS bootable" flag** (efi + rootfs) like
  the Radxa image – the vendor U-Boot only scans partitions marked bootable.
- **SPI under Linux:** the vendor kernel names it `sfc_nor`, Debian's 6.12
  kernel `spi4.0` – both as `/dev/mtd0`, 16 MB, writable with `flashcp`.
- **Ethernet MAC/IP stayed the same** after switching to mainline U-Boot
  (Debian 6.12 kernel).
- **Interim workaround** (before mainline U-Boot): keep the SD card as boot
  medium only – kernel, initrd, DTBs and `extlinux.conf` on the SD, `root=`
  pointing to the USB drive. Works, but every kernel update has to be mirrored
  to the SD card. Mainline U-Boot makes that obsolete.

## Tested with

- Radxa ROCK 3A, Radxa Debian 12 image (`rock-3a_bookworm_kde_r2`), desktop removed
- Debian kernel `6.12.95+deb12-arm64` from bookworm-backports
- U-Boot `v2026.10`, rkbin `rk3568_ddr_1560MHz_v1.26.bin` + `rk3568_bl31_v1.46.elf`
- SanDisk Ultra Fit USB 3.2 (32 GB) in the USB 3.0 host port

**Not tested:** Radxa's vendor 6.1 kernel with mainline U-Boot, booting from NVMe or eMMC.

## Related

- [mt7925-wifi7-ap](https://github.com/dockr69/mt7925-wifi7-ap) – the Wi-Fi 7 access point running on this board.

## License

[MIT](LICENSE) for the scripts. U-Boot (GPL-2.0+) and the Rockchip rkbin blobs
are downloaded at build time and keep their own licenses.
