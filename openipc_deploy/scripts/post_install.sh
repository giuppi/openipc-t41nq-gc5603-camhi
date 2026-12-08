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

echo "=== [2/7] Configuring /etc/fw_env.config for stock U-Boot (mtd0 @ 0x3c000) ==="
# CRITICAL: Stock U-Boot (preserved in mtd0) stores its 16 KiB env at 0x3c000.
# Match the exact eraseblock size reported by /proc/mtd before any fw_setenv!
MTD0_ERASE="$(awk '/^mtd0:/ {print "0x"$3}' /proc/mtd)"
MTD0_ERASE="${MTD0_ERASE:-0x10000}"
printf '/dev/mtd0 0x3c000 0x4000 %s\n' "${MTD0_ERASE}" > /etc/fw_env.config
echo "Wrote /etc/fw_env.config: $(cat /etc/fw_env.config)"

if ! fw_printenv >/tmp/fw_env_check.txt 2>&1 || grep -q "Bad CRC" /tmp/fw_env_check.txt; then
    echo "ERROR: fw_printenv CRC check failed! Aborting before fw_setenv to protect mtd0." >&2
    cat /tmp/fw_env_check.txt >&2
    exit 1
fi
echo "U-Boot environment CRC verified OK."

echo "=== [3/7] Setting U-Boot environment variables ==="
fw_setenv sensor gc5603
fw_setenv ethaddr "${ETH_MAC}"
fw_setenv wlandev "${WIFI_DEV}"
fw_setenv wlanssid "${WIFI_SSID}"
fw_setenv wlanpass "${WIFI_PASS}"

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

echo "=== [5/7] Installing optional out-of-tree kernel modules from MicroSD (if present) ==="
MODS_ADDED=0
if [ -f "${SD_DIR}/sensor_gc5603_t41.ko" ]; then
    mkdir -p "${MOD_BASE}/ingenic"
    cp -f "${SD_DIR}/sensor_gc5603_t41.ko" "${MOD_BASE}/ingenic/sensor_gc5603_t41.ko"
    echo "Installed sensor_gc5603_t41.ko -> ${MOD_BASE}/ingenic/"
    MODS_ADDED=1
elif [ ! -f "${MOD_BASE}/ingenic/sensor_gc5603_t41.ko" ]; then
    echo "WARNING: sensor_gc5603_t41.ko not found in ${MOD_BASE}/ingenic/ or ${SD_DIR}/!"
    echo "         Build it with openipc_deploy/wifi_build/ and copy to ${SD_DIR}/."
fi

if [ -f "${SD_DIR}/8733bu.ko" ]; then
    mkdir -p "${MOD_BASE}/extra"
    cp -f "${SD_DIR}/8733bu.ko" "${MOD_BASE}/extra/8733bu.ko"
    echo "Installed 8733bu.ko -> ${MOD_BASE}/extra/"
    MODS_ADDED=1
elif [ ! -f "${MOD_BASE}/extra/8733bu.ko" ]; then
    echo "WARNING: 8733bu.ko not found in ${MOD_BASE}/extra/ or ${SD_DIR}/!"
    echo "         Build it with openipc_deploy/wifi_build/ and copy to ${SD_DIR}/."
fi

if [ "${MODS_ADDED}" -eq 1 ]; then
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
    echo "Loaded 8733bu.ko; bringing up wlan0..."
    ifup wlan0 || true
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
