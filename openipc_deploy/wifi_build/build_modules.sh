#!/usr/bin/env bash
# ==============================================================================
# Build out-of-tree kernel modules for OpenIPC Ingenic T41 (Linux 4.4.94)
# Outputs to /out:
#   - 8733bu.ko             (Realtek RTL8731BU / RTL8733BU Wi-Fi)
#   - sensor_gc5603_t41.ko  (GalaxyCore GC5603 sensor driver)
# ==============================================================================
set -euo pipefail

WORK="${WORK:-/work/build}"
OUT="${OUT:-/out}"
NPROC="$(nproc)"

EXPECTED_VERMAGIC="4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT"

TOOLCHAIN_URL="https://github.com/openipc/firmware/releases/download/toolchain/toolchain.ingenic-t41.tgz"
KERNEL_URL="https://github.com/openipc/linux/archive/refs/heads/ingenic-t41.tar.gz"
KCONFIG_URL="https://raw.githubusercontent.com/OpenIPC/firmware/master/br-ext-chip-ingenic/board/t41/t41.generic.config"
RTL8733BU_REPO="https://github.com/OpenIPC/realtek-wlan.git"
OPENINGENIC_REPO="https://github.com/OpenIPC/openingenic.git"

mkdir -p "${WORK}" "${OUT}"
cd "${WORK}"

echo "=== [1/5] Downloading OpenIPC T41 MIPS32 musl toolchain ==="
if [ ! -d "${WORK}/toolchain" ]; then
    mkdir -p "${WORK}/toolchain"
    curl -fSL "${TOOLCHAIN_URL}" | tar -xz -C "${WORK}/toolchain" --strip-components=1
fi
export PATH="${WORK}/toolchain/bin:${PATH}"
export ARCH=mips
export CROSS_COMPILE=mipsel-openipc-linux-musl-

"${CROSS_COMPILE}gcc" --version | head -n 1

echo "=== [2/5] Preparing OpenIPC T41 Linux 4.4.94 kernel tree ==="
if [ ! -d "${WORK}/linux" ]; then
    mkdir -p "${WORK}/linux"
    curl -fSL "${KERNEL_URL}" | tar -xz -C "${WORK}/linux" --strip-components=1
fi
KDIR="${WORK}/linux"
curl -fSL "${KCONFIG_URL}" -o "${KDIR}/.config"

# Ensure no dirty '+' or git suffix alters vermagic (must match exactly "4.4.94")
export LOCALVERSION=""
touch "${KDIR}/.scmversion"

# Linux 4.4 + GCC 13.3 triggers -Werror=attribute-alias on MIPS SYSCALL_DEFINE*
sed -i 's/-Werror//g' "${KDIR}/arch/mips/Makefile"
export KCFLAGS="-Wno-error=attribute-alias -Wno-attribute-alias -Wno-error"

make -C "${KDIR}" olddefconfig
# Prepare kernel build system & Module.symvers for out-of-tree modules
make -C "${KDIR}" -j"${NPROC}" modules_prepare
make -C "${KDIR}" -j"${NPROC}" vmlinux modules

echo "=== [3/5] Building 8733bu.ko (RTL8731BU / RTL8733BU: 0bda:f72b, 0bda:b733) ==="
if [ ! -d "${WORK}/realtek-wlan" ]; then
    git clone --depth 1 --branch rtl8733bu "${RTL8733BU_REPO}" "${WORK}/realtek-wlan"
fi
make -C "${KDIR}" M="${WORK}/realtek-wlan" \
    CONFIG_RTL8733BU=m \
    KVER=4.4.94 \
    KSRC="${KDIR}" \
    -j"${NPROC}" modules

echo "=== [4/5] Building sensor_gc5603_t41.ko (GC5603 on T41) ==="
if [ ! -d "${WORK}/openingenic" ]; then
    git clone --depth 1 "${OPENINGENIC_REPO}" "${WORK}/openingenic"
fi
make -C "${KDIR}" M="${WORK}/openingenic/kernel" \
    SOC=t41 \
    SNS=gc5603 \
    -j"${NPROC}" modules

echo "=== [5/5] Verifying vermagic and exporting artifacts to ${OUT} ==="
verify_and_copy() {
    local src="$1"
    local dst="${OUT}/$(basename "${src}")"
    if [ ! -f "${src}" ]; then
        echo "ERROR: expected module not built: ${src}" >&2
        exit 1
    fi
    local vm
    vm="$(modinfo -F vermagic "${src}" | sed 's/[[:space:]]*$//')"
    echo "Built $(basename "${src}"): vermagic='${vm}'"
    if [ "${vm}" != "${EXPECTED_VERMAGIC}" ]; then
        echo "ERROR: vermagic mismatch! Expected '${EXPECTED_VERMAGIC}', got '${vm}'" >&2
        exit 1
    fi
    "${CROSS_COMPILE}strip" --strip-debug "${src}" -o "${dst}"
    echo "Exported stripped module -> ${dst} ($(wc -c < "${dst}") bytes)"
}

verify_and_copy "${WORK}/realtek-wlan/8733bu.ko"
verify_and_copy "${WORK}/openingenic/kernel/sensor_gc5603_t41.ko"

echo "=== Build complete! Copy /out/*.ko to openipc_deploy/sd_card/ before running post_install.sh ==="
