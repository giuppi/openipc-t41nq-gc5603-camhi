# Deploy Checklist — OpenIPC T41N on Ingenic T41NQ + GC5603 + RTL8731BU

This guide walks sequentially through preparing the MicroSD card, flashing OpenIPC from the unlocked `isvp_t41#` U-Boot console (**without ever modifying `mtd0`**), running `post_install.sh`, verifying video/Wi-Fi, and rolling back to stock if needed.

---

## Pre-Flight Notes (Important Upstream Findings)

1. **Kernel Release:** `openipc.t41-nor-ultimate-split.tgz` (`nightly-20261215-809027d`), kernel **`Linux-4.4.94-t41`**, vermagic **`4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT`**.
2. **Recommended Flash Layout — Split NOR (`256k(boot),-(firmware)`):**
   - Uses `firmware.bin.t41` (`7,929,856` B = `0x790000`) directly at `0x40000`, giving **`~8.2 MiB` of JFFS2 overlay (`rootfs_data`)** and enabling **native 1-click Web UI / CLI `sysupgrade`** without ever touching `mtd0`.
   - *(Alternative fixed-slot layout `uboot_flash_openipc.txt` uses `uImage.t41n` + `rootfs.squashfs.t41n` with `2.8 MiB` overlay, but Web UI `sysupgrade` requires Split NOR.)*
3. **Required Out-of-Tree `.ko` Modules & WPA Tools:**
   Official OpenIPC T41 releases omit **`8733bu.ko`** (RTL8731BU Wi-Fi), **`sensor_gc5603_t41.ko`** (GC5603 driver), **`wpa_supplicant`**, **`wpa_passphrase`**, and **`depmod`**.
   - **Step 0 below builds all 4 artifacts cleanly in Docker** into `openipc_deploy/sd_card/`.
   - `post_install.sh` installs them into `/overlay`, updates `/lib/modules/$(uname -r)/modules.dep` directly (no `depmod` required), and auto-configures `/etc/fw_env.config` (`/dev/mtdblock1 0xc000 0x4000` on Split NOR, or `/dev/mtdblock0 0x3c000 0x4000` on legacy fixed-slot).
4. **Stock U-Boot Env Safety (`0x3c000`):** Linux `4.4.94` reports `FM25Q128A` erase blocks as **32 KiB (`0x8000`)**, while stock HiChip U-Boot stores its 16 KiB env at absolute `0x3c000` (not 32 KiB aligned). On Split NOR, the kernel splits `0..0x40000` into `mtd0` (`boot`, `0..0x30000`) + `mtd1` (`env`, `0x30000..0x40000`), so `0x3c000` is `/dev/mtdblock1 0xc000 0x4000` (on legacy fixed-slot, `/dev/mtdblock0 0x3c000 0x4000`). `post_install.sh` auto-detects `/proc/mtd` and skips `fw_setenv` for variables already saved in U-Boot.

---

## Step 0 — Build Kernel Modules & `wpa_supplicant` (Recommended Before Flashing)

From `openipc_deploy/wifi_build/`:

```powershell
# PowerShell (Windows with Docker Desktop)
cd openipc_deploy\wifi_build
docker build -t openipc-t41-modbuild .
# 1. Build 8733bu.ko + sensor_gc5603_t41.ko (vermagic: 4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT)
docker run --rm -v "${PWD}\..\sd_card:/out" openipc-t41-modbuild
# 2. Build wpa_supplicant (nl80211 + wext, static libnl-tiny) + wpa_passphrase
docker run --rm --entrypoint /bin/bash `
  -v "${PWD}\..\sd_card:/out" `
  -v "${PWD}\build_wpa.sh:/work/build_wpa.sh:ro" `
  openipc-t41-modbuild /work/build_wpa.sh
```

Verify that all 4 artifacts appear in `openipc_deploy/sd_card/`:
- `openipc_deploy/sd_card/8733bu.ko`
- `openipc_deploy/sd_card/sensor_gc5603_t41.ko`
- `openipc_deploy/sd_card/wpa_supplicant`
- `openipc_deploy/sd_card/wpa_passphrase`

---

## Step 1 — Prepare the FAT32 MicroSD Card

1. Format a MicroSD card (<= 32 GiB recommended for U-Boot 2013.07) as **MBR + single FAT32 partition**.
2. Copy **all files** from `openipc_deploy/sd_card/` to the **root directory** of the MicroSD:
   - `firmware.bin.t41` (for Split NOR — **recommended**) *(or `uImage.t41n` + `rootfs.squashfs.t41n` for fixed-slot)*
   - `gc5603-t41.bin` (`254,032` B, extracted from your camera's stock `mtd3`)
   - `gc5603.yaml`, `majestic.yaml`, `post_install.sh` (Unix LF, with your `ETH_MAC` / `WIFI_SSID` / `WIFI_PASS`)
   - `8733bu.ko`, `sensor_gc5603_t41.ko`, `wpa_supplicant`, `wpa_passphrase` (built in Step 0)
3. *(Optional parachute)* Also copy your stock backup files `mtd1.bin`, `mtd2.bin`, `mtd3.bin`, `mtd4.bin` to the MicroSD root so rollback is immediately available from U-Boot if ever needed.
4. Safely eject the MicroSD and insert it into the camera.

---

## Step 2 — Flash OpenIPC via U-Boot UART (`isvp_t41#`)

1. Connect UART (`115200 8N1`, 3.3 V TTL). Ethernet is **optional** (the entire setup works over UART + MicroSD + Wi-Fi).
2. Power on the camera, interrupt U-Boot, and unlock the prompt with password **`HI2105CHIP`** to reach `isvp_t41#`.
3. Follow **`openipc_deploy/scripts/uboot_flash_openipc_split.txt`** *(recommended Split NOR layout)* one block at a time:
   - Verify `sf0 probe` detects the 16 MiB `FM25Q128A` / `FS25Q128F2TFI` flash and `fatls mmc 0:1` lists `firmware.bin.t41`.
   - Load `firmware.bin.t41`, erase `0x40000` length `0xFC0000` (16 MiB − 256 KiB), and write `${filesize}` at `0x40000`.
   - Double-check that **no command ever touches `0x000000`–`0x03FFFF` (`mtd0`)**.
   - Set `bootargs` (`mtdparts=sfc0_nor:256k(boot),-(firmware)`), `bootcmd`, `ethaddr`, `sensor`, `wlandev`, `wlanssid`, `wlanpass`, verify with `printenv`, run `saveenv`, and run `reset`.
4. Watch the UART boot log:
   - Confirm `Linux version 4.4.94` boots cleanly and logs `split NOR layout: root on mtdblock...`.
   - Confirm `/init` formats `rootfs_data` (~8.2 MiB) as JFFS2 and pivots into the OpenIPC overlay.

---

## Step 3 — First-Boot Post-Install (SSH or UART)

1. Log in as `root` via UART or SSH (`ssh root@<camera-ip>`, default OpenIPC password `12345` — change immediately with `passwd`!).
2. Mount the MicroSD and execute `post_install.sh`:
   ```sh
   mkdir -p /mnt/mmcblk0p1
   mount /dev/mmcblk0p1 /mnt/mmcblk0p1
   sh /mnt/mmcblk0p1/post_install.sh
   ```
3. Verify the script completes all 7 stages without error:
   - `[2/7]` `/etc/fw_env.config` points to `/dev/mtdblock1 0xc000 0x4000` (Split NOR) or `/dev/mtdblock0 0x3c000 0x4000` (legacy) and `fw_printenv` passes CRC check.
   - `[3/7]` `fw_setenv` writes `sensor=gc5603`, `ethaddr=<YOUR_ETH_MAC>`, `wlandev=rtl8733bu-t31-camhipro`, `wlanssid=<YOUR_WIFI_SSID>`, `wlanpass=<YOUR_WIFI_PASSWORD>`.
   - `[4/7]` `gc5603-t41.bin` installed to `/etc/sensor/gc5603-t41.bin` and `/etc/sensors/gc5603_t41.bin`, `gc5603.yaml` to `/etc/sensor/gc5603.yaml`, and `majestic.yaml` to `/etc/majestic.yaml`.
   - `[5/7]` `sensor_gc5603_t41.ko` and `8733bu.ko` installed into `/lib/modules/4.4.94/` + `depmod -a`.
   - `[6/7]` `/etc/wlan.conf` written and `wlan0` brought up (GPIO 61 cleared LOW).
   - `[7/7]` `majestic` restarted and confirmed listening on TCP `:80` and `:554`.
4. Reboot cleanly (`reboot`) and verify cold-boot persistence!

---

## Step 4 — Post-Boot Hardware & Stream Verification

Run these quick checks via SSH after reboot:

```sh
# 1. Verify sensor and kernel modules
lsmod | grep -E 'tx_isp|gc5603|8733bu|audio|gpio'
dmesg | grep -iE 'gc5603|isp|8733|wlan0|eth0'

# 2. Verify network (eth0 MAC + wlan0 IP)
ip addr show eth0 wlan0

# 3. Verify Majestic status & streams
pidof majestic
logread | grep -i majestic | tail -n 20
# Main stream (H.265 2880x1620@25): rtsp://<camera-ip>:554/stream=0
# Sub stream  (H.264 800x448@15):   rtsp://<camera-ip>:554/stream=1
# Web UI:                           http://<camera-ip>/

# 4. Test IR-Cut, IR LED (PC17 = GPIO 81), and White LED (PC18 = GPIO 82)
#    (Verify IR LED turns ON when cleared LOW under adctype=0; if inverted,
#     run: cli -s .nightMode.backlightInvert false && /etc/init.d/S95majestic restart)
gpio clear 81 && sleep 2 && gpio set 81
gpio set 82 && sleep 2 && gpio clear 82
```

---

## Step 5 — Emergency Rollback to Stock Firmware

Because `mtd0` (U-Boot `isvp_t41#`) is untouched:
1. Ensure `mtd1.bin`, `mtd2.bin`, `mtd3.bin`, `mtd4.bin` are on the FAT32 MicroSD root.
2. Enter `isvp_t41#` via UART (`HI2105CHIP`).
3. Execute **`openipc_deploy/scripts/uboot_restore_stock.txt`** block by block (`0x40000`, `0x1a0000`, `0x540000`, `0xf70000` + exact original `bootargs`/`bootcmd` + `saveenv` + `reset`).

---

## Step 6 — Handling a Future Upstream Kernel / `vermagic` Change

With the **Split NOR layout**, routine OpenIPC updates (`sysupgrade` via Web UI or SSH) keep your `/overlay` intact automatically as long as the kernel stays on `4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT` (which is stable across T41 builds).

Follow this procedure if a future OpenIPC release ever changes the kernel version, `vermagic`, or kernel ABI:

### 1. How to recognize a kernel / `vermagic` change
After an upgrade, if `wlan0` or `GC5603` video fails to come up, connect via **Ethernet SSH** (or **UART** if no Ethernet cable is available) and check:

```sh
uname -r
strings /lib/modules/$(uname -r)/ingenic/tx-isp-t41.ko | grep '^vermagic='
dmesg | grep -iE 'vermagic|disagrees|invalid module|8733bu|gc5603'
```

Typical signs:
- `uname -r` changed (e.g., from `4.4.94` to a new version), so `/lib/modules/<new-kver>/` does not contain your old `.ko` modules, **or**
- `dmesg` logs `version magic '...' should be '...'` or `disagrees about version of symbol`.
*(Note: `wpa_supplicant` and `wpa_passphrase` are userspace musl ELF binaries and normally do **not** need rebuilding unless OpenIPC switches C library/ABI.)*

### 2. Rebuild `8733bu.ko` and `sensor_gc5603_t41.ko` for the new kernel
1. Read the new target vermagic reported by `strings /lib/modules/<new-kver>/ingenic/tx-isp-t41.ko | grep '^vermagic='` (or from `openipc.t41-nor-ultimate-split.tgz` extracted locally before upgrading!).
2. Update `openipc_deploy/wifi_build/build_modules.sh`:
   - Set `EXPECTED_VERMAGIC` to the exact new vermagic string (without trailing space).
   - Set `KVER=` inside the `realtek-wlan` `make` call to the new `uname -r`.
   - If `OpenIPC/firmware` changed `OPENIPC_KERNEL`, `OPENIPC_TOOLCHAIN`, or `t41.generic.config` path, update `KERNEL_URL`, `TOOLCHAIN_URL`, or `KCONFIG_URL` accordingly (check `br-ext-chip-ingenic/configs/t41_ultimate_defconfig` on GitHub).
3. Rebuild in Docker:
   ```powershell
   cd openipc_deploy\wifi_build
   docker build -t openipc-t41-modbuild .
   docker run --rm -v "${PWD}\..\sd_card:/out" openipc-t41-modbuild
   ```

### 3. Deploy the rebuilt `.ko` modules (via SSH or MicroSD + UART)
Transfer the new `8733bu.ko` and `sensor_gc5603_t41.ko` to the camera (via `scp` over `eth0`, or via FAT32 MicroSD over UART if `wlan0` is down), then run on the camera:

```sh
KVER="$(uname -r)"
SRC="/mnt/mmcblk0p1"   # or /tmp if uploaded via scp

mkdir -p "/lib/modules/${KVER}/extra" "/lib/modules/${KVER}/ingenic"
cp -f "${SRC}/8733bu.ko" "/lib/modules/${KVER}/extra/8733bu.ko"
cp -f "${SRC}/sensor_gc5603_t41.ko" "/lib/modules/${KVER}/ingenic/sensor_gc5603_t41.ko"

MODDEP="/lib/modules/${KVER}/modules.dep"
# Start from fresh SquashFS modules.dep (removes stale overlay entries from older builds)
cp -f "/rom${MODDEP}" "${MODDEP}" 2>/dev/null || true
grep -qF "extra/8733bu.ko:" "${MODDEP}" || echo "extra/8733bu.ko: kernel/net/wireless/cfg80211.ko" >> "${MODDEP}"
grep -qF "ingenic/sensor_gc5603_t41.ko:" "${MODDEP}" || echo "ingenic/sensor_gc5603_t41.ko: ingenic/tx-isp-t41.ko" >> "${MODDEP}"

# Clean up old kernel module directory from /overlay if kernel version changed
for d in /overlay/root/lib/modules/* /overlay/lib/modules/*; do
    [ -d "$d" ] && [ "$(basename "$d")" != "${KVER}" ] && rm -rf "$d"
done

sync
reboot
```

### 4. Bonus tip: Keeping `/overlay` `modules.dep` clean even on same-kernel upgrades
If a same-kernel (`4.4.94`) OpenIPC update ever adds new upstream `.ko` modules that are hidden by your `/overlay` copy of `modules.dep`, just run:
```sh
cp -f /rom/lib/modules/$(uname -r)/modules.dep /lib/modules/$(uname -r)/modules.dep
echo "extra/8733bu.ko: kernel/net/wireless/cfg80211.ko" >> /lib/modules/$(uname -r)/modules.dep
echo "ingenic/sensor_gc5603_t41.ko: ingenic/tx-isp-t41.ko" >> /lib/modules/$(uname -r)/modules.dep
sync
```
