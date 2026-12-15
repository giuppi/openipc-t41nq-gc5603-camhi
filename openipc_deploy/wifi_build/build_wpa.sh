#!/usr/bin/env bash
# ==============================================================================
# Cross-compile minimal wpa_supplicant (nl80211 + wext, internal crypto,
# static libnl-tiny) + wpa_passphrase for OpenIPC Ingenic T41 (mipsel musl).
# Outputs stripped binaries to /out:
#   - wpa_supplicant
#   - wpa_passphrase
# ==============================================================================
set -euo pipefail

WORK="${WORK:-/work/wpa_build}"
OUT="${OUT:-/out}"
NPROC="$(nproc)"

TOOLCHAIN_URL="https://github.com/openipc/firmware/releases/download/toolchain/toolchain.ingenic-t41.tgz"
LIBNL_TINY_REPO="https://github.com/openwrt/libnl-tiny.git"
WPA_URL="https://w1.fi/releases/wpa_supplicant-2.10.tar.gz"

mkdir -p "${WORK}" "${OUT}"
cd "${WORK}"

echo "=== [1/4] Downloading OpenIPC T41 MIPS32 musl toolchain ==="
if [ ! -d "${WORK}/toolchain" ]; then
    mkdir -p "${WORK}/toolchain"
    curl -fSL "${TOOLCHAIN_URL}" | tar -xz -C "${WORK}/toolchain" --strip-components=1
fi
export PATH="${WORK}/toolchain/bin:${PATH}"
export CC=mipsel-openipc-linux-musl-gcc
export AR=mipsel-openipc-linux-musl-ar
export STRIP=mipsel-openipc-linux-musl-strip
"${CC}" --version | head -n 1

echo "=== [2/4] Building static libnl-tiny.a ==="
if [ ! -d "${WORK}/libnl-tiny" ]; then
    git clone --depth 1 "${LIBNL_TINY_REPO}" "${WORK}/libnl-tiny"
fi
cd "${WORK}/libnl-tiny"
"${CC}" -Os -Wall -Iinclude -D_GNU_SOURCE -c nl.c handlers.c msg.c attr.c cache.c cache_mngt.c object.c socket.c error.c genl.c genl_family.c genl_ctrl.c genl_mngt.c unl.c
"${AR}" rcs libnl-tiny.a nl.o handlers.o msg.o attr.o cache.o cache_mngt.o object.o socket.o error.o genl.o genl_family.o genl_ctrl.o genl_mngt.o unl.o

echo "=== [3/4] Downloading & building wpa_supplicant + wpa_passphrase ==="
cd "${WORK}"
if [ ! -d "${WORK}/wpa_supplicant-2.10" ]; then
    curl -fSL "${WPA_URL}" | tar -xz -C "${WORK}"
fi
cd "${WORK}/wpa_supplicant-2.10/wpa_supplicant"

cat <<EOF > .config
CONFIG_DRIVER_NL80211=y
CONFIG_DRIVER_WEXT=y
CONFIG_LIBNL20=y
CONFIG_LIBNL_TINY=y
CONFIG_TLS=internal
CONFIG_INTERNAL_LIBTOMMATH=y
CONFIG_INTERNAL_LIBTOMMATH_FAST=y
CONFIG_CTRL_IFACE=y
CONFIG_BACKEND=file
CONFIG_NO_STDOUT_DEBUG=y
CONFIG_NO_WPA_MSG=y
CONFIG_NO_CONFIG_WRITE=y
CONFIG_NO_ROAMING=y
CONFIG_IEEE80211N=y
CONFIG_IEEE80211AC=y
CFLAGS += -Os -D_GNU_SOURCE -ffunction-sections -fdata-sections -I${WORK}/libnl-tiny/include -DCONFIG_LIBNL20
LDFLAGS += -L${WORK}/libnl-tiny -Wl,--gc-sections
EOF

make -j"${NPROC}" \
    CC="${CC}" \
    BINDIR=/usr/sbin \
    wpa_supplicant wpa_passphrase

echo "=== [4/4] Stripping & exporting binaries to ${OUT} ==="
for bin in wpa_supplicant wpa_passphrase; do
    "${STRIP}" --strip-all "${bin}" -o "${OUT}/${bin}"
    chmod 755 "${OUT}/${bin}"
    echo "Exported ${OUT}/${bin} ($(wc -c < "${OUT}/${bin}") bytes)"
done
