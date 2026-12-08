# Out-of-Tree Kernel Module Builder (OpenIPC T41 — Linux 4.4.94)

The official OpenIPC T41 NOR Ultimate release (`openipc.t41-nor-ultimate-split.tgz`, kernel `4.4.94`) omits two kernel modules required by this camera:

1. **`8733bu.ko`** — Realtek RTL8731BU / RTL8733BU USB Wi-Fi driver (`VID:PID` `0bda:f72b` and `0bda:b733`, from `OpenIPC/realtek-wlan` branch `rtl8733bu`).
2. **`sensor_gc5603_t41.ko`** — GalaxyCore GC5603 ISP sensor driver (from `OpenIPC/openingenic`, intentionally omitted from stock OpenIPC T41 images because upstream lacks non-Zeratul IQ tuning; this camera provides the genuine stock ISVP `gc5603-t41.bin`).

The stock modules extracted from `mtd3.bin` (`work/8733bu_stock.ko` and `work/ipc_stock/modules/sensor_gc5603_t41.ko`) were compiled for Linux `3.10.14__isvp_marmot_1.0__` and **cannot** be loaded on OpenIPC's `4.4.94` kernel.

## Usage (Docker)

From `openipc_deploy/wifi_build/`:

```bash
docker build -t openipc-t41-modbuild .
docker run --rm -v "$(pwd)/../sd_card:/out" openipc-t41-modbuild
```

On Windows PowerShell:

```powershell
docker build -t openipc-t41-modbuild .
docker run --rm -v "${PWD}\..\sd_card:/out" openipc-t41-modbuild
```

The container verifies that every built `.ko` has exact vermagic:
`4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT`
and exports stripped `8733bu.ko` and `sensor_gc5603_t41.ko` directly into `openipc_deploy/sd_card/`, where `post_install.sh` installs them automatically.
