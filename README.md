# OpenIPC on Ingenic T41NQ + GC5603 + RTL8731BU (CamHi / HX `C6F0SoZ0N0P0L2`)

Complete hardware reverse-engineering map, calibrated Majestic configuration, U-Boot flash/rollback scripts, and reproducible Docker kernel-module builder for deploying **OpenIPC** (Linux `4.4.94`) on 16 MiB SPI NOR Ingenic **T41NQ** IP cameras equipped with a **GalaxyCore GC5603** 5 MP sensor and an internal **Realtek RTL8731BU** USB Wi-Fi dongle.

> **Safety & Legal Note:** This repository intentionally excludes proprietary stock firmware dumps (`mtd*.bin`), extracted OEM binaries, and the stock ISP IQ tuning blob (`gc5603-t41.bin`). Extract `gc5603-t41.bin` from your own camera's `mtd3` (`ipc`) partition before flashing, and never overwrite `mtd0` (the unlocked stock U-Boot bootloader).

---

## Verified Hardware Summary

| Subsystem | Hardware / Pinout |
|---|---|
| **SoC / RAM / Flash** | Ingenic T41NQ (`XBurst2`, 128 MiB RAM), 16 MiB SPI NOR (`FM25Q128A`) |
| **Optical Sensor** | GalaxyCore **GC5603** (`2880x1620@25`), `i2c0` (`PA12`/`PA13`, addr `0x31`), `MCLK0` `PA15` (27 MHz), `RSTN` `PA18` (GPIO 18, active-low) |
| **IR-Cut (dual-coil)** | `PB17` (GPIO 49, Day / filter IN), `PB18` (GPIO 50, Night / filter OUT) — 300 ms active-high pulse |
| **IR / White LEDs** | IR 850 nm: `PC17` (GPIO 81, active-low under `adctype=0`); White LED: `PC18` (GPIO 82, active-high) |
| **Light Sensor** | SARADC `AUX0` (`/dev/jz_adc_aux_0`) + ISP Soft-IR (`nightMode.lightMonitor: true`) |
| **Audio** | Internal T41 codec (mono left mic), speaker amp enable `PB31` (GPIO 63, active-high) |
| **Ethernet (`eth0`)** | Integrated GMAC + external 100M RMII PHY (`gmac_pb`) |
| **Wi-Fi (`wlan0`)** | Realtek **RTL8731BU** (`0bda:f72b` / `0bda:b733`) on USB, power enable `PB29` (GPIO 61, active-low — OpenIPC profile `rtl8733bu-t31-camhipro`) |
| **Stock U-Boot Env** | Inside `mtd0` at offset `0x3c000`, size `0x4000` (16 KiB) |

See [HARDWARE_MAP.md](openipc_deploy/docs/HARDWARE_MAP.md) for the full GPIO table (including PTZ stepper, RS-485, relay, and reset button) and disassembly evidence.

---

## Repository Layout

```text
openipc_deploy/
├── configs/
│   ├── fw_env.config            # Stock U-Boot env descriptor (mtd0 @ 0x3c000)
│   ├── gc5603.yaml              # OpenIPC /etc/sensor/gc5603.yaml descriptor
│   ├── majestic.yaml            # Fully commented Majestic config for T41NQ + GC5603
│   └── wlan.conf                # Template WPA2-PSK fallback config
├── docs/
│   ├── HARDWARE_MAP.md          # Complete GPIO, peripheral, and Flash layout map
│   └── DEPLOY_CHECKLIST.md      # Step-by-step flashing, setup, and rollback guide
├── scripts/
│   ├── post_install.sh          # First-boot setup script (run on camera from MicroSD)
│   ├── uboot_flash_openipc.txt  # U-Boot commands to flash OpenIPC (preserves mtd0)
│   └── uboot_restore_stock.txt  # U-Boot commands to restore stock mtd1..mtd4
└── wifi_build/
    ├── Dockerfile               # Reproducible Debian + OpenIPC T41 toolchain builder
    ├── build_modules.sh         # Builds 8733bu.ko + sensor_gc5603_t41.ko (4.4.94)
    └── README.md                # Docker build instructions
```

---

## Quick Start

1. **Download OpenIPC T41 NOR Ultimate** from [OpenIPC/firmware releases](https://github.com/OpenIPC/firmware/releases) (`openipc.t41-nor-ultimate-split.tgz`) and split `firmware.bin.t41` into `uImage.t41n` (offset `0x0`) and `rootfs.squashfs.t41n` (offset `0x1E0000`).
2. **Build the two missing kernel modules** (`8733bu.ko` and `sensor_gc5603_t41.ko`) with exact vermagic `4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT`:
   ```bash
   cd openipc_deploy/wifi_build
   docker build -t openipc-t41-modbuild .
   docker run --rm -v "$(pwd)/../sd_card:/out" openipc-t41-modbuild
   ```
3. **Copy your own `gc5603-t41.bin`** (extracted from your stock `mtd3` dump), the OpenIPC images, both `.ko` modules, `configs/majestic.yaml`, `configs/gc5603.yaml`, and a customized copy of `scripts/post_install.sh` (with your `ETH_MAC`, `WIFI_SSID`, `WIFI_PASS`) to a FAT32 MicroSD card.
4. **Follow [DEPLOY_CHECKLIST.md](openipc_deploy/docs/DEPLOY_CHECKLIST.md)** to flash from `isvp_t41#` without touching `mtd0`.
