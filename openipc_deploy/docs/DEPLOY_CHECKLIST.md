# Deploy Checklist — OpenIPC T41N on Ingenic T41NQ + GC5603 + RTL8731BU

This guide walks sequentially through preparing the MicroSD card, flashing OpenIPC from the unlocked `isvp_t41#` U-Boot console (**without ever modifying `mtd0`**), running `post_install.sh`, verifying video/Wi-Fi, and rolling back to stock if needed.

---

## Pre-Flight Notes (Important Upstream Findings)

1. **Kernel Release:** `openipc.t41-nor-ultimate-split.tgz` (`nightly-20261206-c81d41a`), kernel **`Linux-4.4.94-t41`**, vermagic **`4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT`**.
2. **Binary Size Verification:**
   - `uImage.t41n`: **`1,917,569` bytes** (`0x1D4281`) — fits inside `3,145,728` B (`0x300000`) with **1.17 MiB headroom**.
   - `rootfs.squashfs.t41n`: **`5,894,144` bytes** (`0x59F000`) — fits inside `10,485,760` B (`0xA00000`) with **4.38 MiB headroom**.
3. **Two Required Out-of-Tree `.ko` Modules:**
   Official OpenIPC T41 releases omit **both** `8733bu.ko` (RTL8731BU Wi-Fi) **and** `sensor_gc5603_t41.ko` (GC5603 driver, omitted upstream because OpenIPC lacked a non-Zeratul IQ file — which we already extracted as `sd_card/gc5603-t41.bin`).
   - **Step 0 below builds both `.ko` modules cleanly in Docker** and drops them directly into `openipc_deploy/sd_card/`.
   - Without them, OpenIPC will still boot and give you full SSH/UART access over `eth0`, and you can install the `.ko` files later, but **both `wlan0` and GC5603 video require their respective `4.4.94` `.ko` modules**.
4. **Stock U-Boot Env Safety:** Because stock U-Boot (`mtd0`) is preserved, its 16 KiB environment resides inside `/dev/mtd0` at offset `0x3c000`. `post_install.sh` automatically configures `/etc/fw_env.config` with the exact `mtd0` eraseblock size from `/proc/mtd` and verifies CRC32 before calling `fw_setenv`.

---

## Step 0 — Build `8733bu.ko` and `sensor_gc5603_t41.ko` (Recommended Before Flashing)

From `openipc_deploy/wifi_build/`:

```powershell
# PowerShell (Windows with Docker Desktop)
cd openipc_deploy\wifi_build
docker build -t openipc-t41-modbuild .
docker run --rm -v "${PWD}\..\sd_card:/out" openipc-t41-modbuild
```

Verify that both modules appear in `openipc_deploy/sd_card/` with vermagic `4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT`:
- `openipc_deploy/sd_card/8733bu.ko`
- `openipc_deploy/sd_card/sensor_gc5603_t41.ko`

---

## Step 1 — Prepare the FAT32 MicroSD Card

1. Format a MicroSD card (<= 32 GiB recommended for U-Boot 2013.07) as **MBR + single FAT32 partition**.
2. Copy **all files** from `openipc_deploy/sd_card/` to the **root directory** of the MicroSD:
   - `uImage.t41n` (`1,917,569` B)
   - `rootfs.squashfs.t41n` (`5,894,144` B)
   - `gc5603-t41.bin` (`254,032` B)
   - `gc5603.yaml` (`79` B)
   - `majestic.yaml` (`1,101` B)
   - `post_install.sh` (`5,311` B, Unix LF)
   - `8733bu.ko` and `sensor_gc5603_t41.ko` (generated in Step 0)
3. *(Optional parachute)* Also copy your stock backup files `mtd1.bin`, `mtd2.bin`, `mtd3.bin`, `mtd4.bin` to the MicroSD root so rollback is immediately available from U-Boot if ever needed.
4. Safely eject the MicroSD and insert it into the camera.

---

## Step 2 — Flash OpenIPC via U-Boot UART (`isvp_t41#`)

1. Connect UART (`115200 8N1`, 3.3 V TTL) and Ethernet cable (`eth0`) to your LAN.
2. Power on the camera, interrupt U-Boot, and unlock the prompt with password **`HI2105CHIP`** to reach `isvp_t41#`.
3. Follow **`openipc_deploy/scripts/uboot_flash_openipc.txt`** one block at a time:
   - Verify `sf0 probe` detects the 16 MiB `FM25Q128A` flash and `fatls mmc 0:1` lists `uImage.t41n` and `rootfs.squashfs.t41n`.
   - Flash `uImage.t41n` to `0x40000` (erase `0x300000`, write `${filesize}`).
   - Flash `rootfs.squashfs.t41n` to `0x340000` (erase `0xA00000`, write `${filesize}`).
   - Erase `rootfs_data` at `0xD40000` (`0x2C0000`).
   - Double-check that **no command ever touches `0x000000`–`0x03FFFF` (`mtd0`)**.
   - Set `bootargs`, `bootcmd`, `ethaddr`, `sensor`, `wlandev`, `wlanssid`, `wlanpass`, verify with `printenv`, run `saveenv`, and run `reset`.
4. Watch the UART boot log:
   - Confirm `Linux version 4.4.94` boots cleanly.
   - Confirm `/proc/mtd` shows `mtd0 (boot)`, `mtd1 (kernel)`, `mtd2 (rootfs)`, `mtd3 (rootfs_data)`.
   - Confirm `/init` formats `rootfs_data` as JFFS2 and pivots into the OpenIPC overlay.
   - Note the DHCP IP assigned to `eth0` (MAC `YOUR_ETH_MAC`, e.g. from the stock sticker/dmesg).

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
   - `[2/7]` `/etc/fw_env.config` points to `/dev/mtd0 0x3c000 0x4000 <erasesize>` and `fw_printenv` passes CRC check.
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
