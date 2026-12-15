# Out-of-Tree Kernel Modules & WPA Builder (OpenIPC T41 — Linux 4.4.94)

The official OpenIPC T41 NOR Ultimate release (`openipc.t41-nor-ultimate-split.tgz`, kernel `4.4.94`) omits four components required by this camera:

1. **`8733bu.ko`** — Realtek RTL8731BU / RTL8733BU USB Wi-Fi driver (`VID:PID` `0bda:f72b` and `0bda:b733`, from `OpenIPC/realtek-wlan` branch `rtl8733bu`).
2. **`sensor_gc5603_t41.ko`** — GalaxyCore GC5603 ISP sensor driver (from `OpenIPC/openingenic`, omitted upstream because OpenIPC lacked non-Zeratul IQ tuning; this camera provides the genuine stock ISVP `gc5603-t41.bin`).
3. **`wpa_supplicant`** (compiled with `nl80211` + `wext`, static `libnl-tiny`, internal crypto — depends only on musl `libc.so`).
4. **`wpa_passphrase`** (required by OpenIPC's `/usr/sbin/wlan_conf` when `wlanpass` is a plaintext passphrase).

## Usage (Docker)

From `openipc_deploy/wifi_build/`:

```powershell
# 1. Build the compiler image once
docker build -t openipc-t41-modbuild .

# 2. Build 8733bu.ko + sensor_gc5603_t41.ko (verifies exact vermagic)
docker run --rm -v "${PWD}\..\sd_card:/out" openipc-t41-modbuild

# 3. Build wpa_supplicant + wpa_passphrase (mipsel musl, static libnl-tiny)
docker run --rm --entrypoint /bin/bash `
  -v "${PWD}\..\sd_card:/out" `
  -v "${PWD}\build_wpa.sh:/work/build_wpa.sh:ro" `
  openipc-t41-modbuild /work/build_wpa.sh
```

On Linux/macOS replace `${PWD}\..` with `$(pwd)/..` and backticks with `\`.

## Rebuilding After a Future Kernel / `vermagic` Change

If a future OpenIPC T41 release changes `uname -r` or `vermagic`:
1. Check the new `vermagic` on the camera (`strings /lib/modules/$(uname -r)/ingenic/tx-isp-t41.ko | grep '^vermagic='`).
2. Update `EXPECTED_VERMAGIC`, `KVER`, and (if changed upstream) `KERNEL_URL` / `KCONFIG_URL` / `TOOLCHAIN_URL` in `build_modules.sh`.
3. Re-run `docker build` + `docker run` above and follow **Step 6** in `../docs/DEPLOY_CHECKLIST.md`.
