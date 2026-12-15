#!/bin/sh
# ==============================================================================
# OpenIPC T41NQ (GC5603 + RTL8731BU) First-Boot Post-Install Script
# Run on the camera after first boot into OpenIPC:
#   mkdir -p /mnt/mmcblk0p1 && mount /dev/mmcblk0p1 /mnt/mmcblk0p1
#   sh /mnt/mmcblk0p1/post_install.sh
# ==============================================================================

set -eu

SD_DIR="${1:-/mnt/mmcblk0p1}"
KVER="$(uname -r)"
MOD_BASE="/lib/modules/${KVER}"

# Customize these values (or pass via environment variables) before copying to SD:
ETH_MAC="${ETH_MAC:-00:C8:7D:XX:XX:XX}"
WIFI_SSID="${WIFI_SSID:-YOUR_WIFI_SSID}"
WIFI_PASS="${WIFI_PASS:-YOUR_WIFI_PASSWORD}"
WIFI_DEV="${WIFI_DEV:-rtl8733bu-t31-camhipro}"

case "${ETH_MAC}" in
    *XX*) echo "ERROR: set ETH_MAC to your camera's MAC address before running." >&2; exit 1 ;;
esac
if [ "${WIFI_SSID}" = "YOUR_WIFI_SSID" ] || [ "${WIFI_PASS}" = "YOUR_WIFI_PASSWORD" ]; then
    echo "ERROR: set WIFI_SSID and WIFI_PASS before running." >&2
    exit 1
fi

echo "=== [1/7] Checking MicroSD mount at ${SD_DIR} ==="
if [ ! -d "${SD_DIR}" ] || [ ! -f "${SD_DIR}/majestic.yaml" ]; then
    mkdir -p "${SD_DIR}"
    mount /dev/mmcblk0p1 "${SD_DIR}" 2>/dev/null || true
fi
for f in gc5603-t41.bin majestic.yaml; do
    if [ ! -f "${SD_DIR}/${f}" ]; then
        echo "ERROR: missing ${SD_DIR}/${f}" >&2
        exit 1
    fi
done

echo "=== [2/7] Configuring /etc/fw_env.config for stock U-Boot (env @ 0x3c000) ==="
# CRITICAL: Stock HiChip U-Boot stores its 16 KiB env at absolute 0x3c000..0x40000
# (not 32 KiB aligned for FM25Q128A).
# - Split NOR kernel splits 0..0x40000 into mtd0 (boot 0..0x30000) + mtd1 (env 0x30000..0x40000),
#   so 0x3c000 is at offset 0xc000 inside /dev/mtdblock1.
# - Legacy fixed-slot kernel exposes 0..0x40000 as mtd0, so 0x3c000 is in /dev/mtdblock0.
if grep -q '^mtd1: 00010000 .* "env"' /proc/mtd 2>/dev/null; then
    printf '/dev/mtdblock1 0xc000 0x4000\n' > /etc/fw_env.config
else
    printf '/dev/mtdblock0 0x3c000 0x4000\n' > /etc/fw_env.config
fi
echo "Wrote /etc/fw_env.config: $(cat /etc/fw_env.config)"

if ! fw_printenv >/tmp/fw_env_check.txt 2>&1 || grep -q "Bad CRC" /tmp/fw_env_check.txt; then
    echo "ERROR: fw_printenv CRC check failed! Aborting to protect mtd0." >&2
    cat /tmp/fw_env_check.txt >&2
    exit 1
fi
echo "U-Boot environment CRC verified OK."

echo "=== [3/7] Verifying U-Boot environment variables ==="
set_env_if_needed() {
    cur="$(fw_printenv -n "$1" 2>/dev/null || true)"
    if [ "${cur}" = "$2" ]; then
        echo "  $1 already set in U-Boot env (skipping mtd0 write)"
    else
        echo "  Updating $1 in U-Boot env..."
        fw_setenv "$1" "$2"
    fi
}
set_env_if_needed sensor gc5603
set_env_if_needed ethaddr "${ETH_MAC}"
set_env_if_needed wlandev "${WIFI_DEV}"
set_env_if_needed wlanssid "${WIFI_SSID}"
set_env_if_needed wlanpass "${WIFI_PASS}"

echo "=== [4/7] Installing GC5603 IQ calibration, descriptor, and Majestic config ==="
mkdir -p /etc/sensor /etc/sensors
# OpenIPC T41 uses /etc/sensor/gc5603-t41.bin + /etc/sensor/gc5603.yaml;
# also install /etc/sensors/gc5603_t41.bin for compatibility.
cp -f "${SD_DIR}/gc5603-t41.bin" /etc/sensor/gc5603-t41.bin
cp -f "${SD_DIR}/gc5603-t41.bin" /etc/sensors/gc5603_t41.bin
if [ -f "${SD_DIR}/gc5603.yaml" ]; then
    cp -f "${SD_DIR}/gc5603.yaml" /etc/sensor/gc5603.yaml
else
    cat <<'EOF' > /etc/sensor/gc5603.yaml
sensor:
  name: gc5603
  address: 0x31
  width: 2880
  height: 1620
  bus: i2c
EOF
fi
cp -f "${SD_DIR}/majestic.yaml" /etc/majestic.yaml

echo "=== [5/7] Installing out-of-tree kernel modules & WPA tools from MicroSD ==="
MODDEP="${MOD_BASE}/modules.dep"
ensure_moddep() {
    grep -qF "$1" "${MODDEP}" 2>/dev/null || echo "$1" >> "${MODDEP}"
}

if [ -f "${SD_DIR}/sensor_gc5603_t41.ko" ]; then
    mkdir -p "${MOD_BASE}/ingenic"
    cp -f "${SD_DIR}/sensor_gc5603_t41.ko" "${MOD_BASE}/ingenic/sensor_gc5603_t41.ko"
    ensure_moddep "ingenic/sensor_gc5603_t41.ko: ingenic/tx-isp-t41.ko"
    echo "Installed sensor_gc5603_t41.ko -> ${MOD_BASE}/ingenic/"
elif [ ! -f "${MOD_BASE}/ingenic/sensor_gc5603_t41.ko" ]; then
    echo "WARNING: sensor_gc5603_t41.ko not found in ${MOD_BASE}/ingenic/ or ${SD_DIR}/!"
    echo "         Build it with openipc_deploy/wifi_build/ and copy to ${SD_DIR}/."
fi

if [ -f "${SD_DIR}/8733bu.ko" ]; then
    mkdir -p "${MOD_BASE}/extra"
    cp -f "${SD_DIR}/8733bu.ko" "${MOD_BASE}/extra/8733bu.ko"
    ensure_moddep "extra/8733bu.ko: kernel/net/wireless/cfg80211.ko"
    echo "Installed 8733bu.ko -> ${MOD_BASE}/extra/"
elif [ ! -f "${MOD_BASE}/extra/8733bu.ko" ]; then
    echo "WARNING: 8733bu.ko not found in ${MOD_BASE}/extra/ or ${SD_DIR}/!"
    echo "         Build it with openipc_deploy/wifi_build/ and copy to ${SD_DIR}/."
fi

for bin in wpa_supplicant wpa_passphrase; do
    if [ -f "${SD_DIR}/${bin}" ]; then
        cp -f "${SD_DIR}/${bin}" "/usr/sbin/${bin}"
        chmod 755 "/usr/sbin/${bin}"
        echo "Installed ${bin} -> /usr/sbin/${bin}"
    fi
done

if command -v depmod >/dev/null 2>&1; then
    depmod -a
fi

echo "=== [6/7] Configuring Wi-Fi (wlan0: SSID=${WIFI_SSID}) ==="
umask 077
cat <<EOF > /etc/wlan.conf
ctrl_interface=/var/run/wpa_supplicant
update_config=1

network={
    ssid="${WIFI_SSID}"
    psk="${WIFI_PASS}"
    key_mgmt=WPA-PSK
    scan_ssid=1
}
EOF
umask 022
echo "${WIFI_DEV}" > /etc/wlandev

# Power on USB Wi-Fi dongle (GPIO 61 / PB29 active-low) and load 8733bu if available
if command -v gpio >/dev/null 2>&1; then
    gpio clear 61 || true
fi
if modprobe 8733bu 2>/dev/null; then
    echo "Loaded 8733bu.ko; waiting for wlan0..."
    i=0
    while [ ! -e /sys/class/net/wlan0 ] && [ "$i" -lt 10 ]; do
        sleep 1
        i=$((i + 1))
    done
    if [ -e /sys/class/net/wlan0 ] && command -v wpa_supplicant >/dev/null 2>&1; then
        ifup wlan0 || true
    else
        echo "NOTE: wlan0 or wpa_supplicant not ready yet; reboot after installing wpa_supplicant."
    fi
else
    echo "NOTE: 8733bu.ko not yet installed; eth0 remains active until 8733bu.ko is added."
fi

echo "=== [7/7] Reloading vendor modules, restarting Majestic, and verifying ==="
sync
if [ -x /usr/bin/load_ingenic ] && [ -f "${MOD_BASE}/ingenic/sensor_gc5603_t41.ko" ]; then
    /usr/bin/load_ingenic || echo "WARNING: load_ingenic returned non-zero; check dmesg."
fi

/etc/init.d/S95majestic restart
sleep 4

echo "--- Process check ---"
if pidof majestic >/dev/null 2>&1; then
    echo "OK: majestic is running (PID: $(pidof majestic))"
else
    echo "ERROR: majestic is NOT running! Inspecting logs:" >&2
    logread | tail -n 30 >&2 || true
    exit 1
fi

echo "--- Listening sockets (HTTP 80 / RTSP 554) ---"
netstat -lnpt 2>/dev/null | grep -E ':80 |:554 ' || ss -lnpt 2>/dev/null | grep -E ':80|:554' || true

echo "--- Network interfaces ---"
ip -brief addr show 2>/dev/null || ifconfig

echo "--- Recent Majestic logs ---"
logread | grep -i majestic | tail -n 15 || true

echo "=== Post-install complete! Reboot recommended to verify clean cold boot. ==="
