# syntax=docker/dockerfile:1
# Reproducible out-of-tree kernel module builder for OpenIPC Ingenic T41 (Linux 4.4.94)
# Builds:
#   - 8733bu.ko             (Realtek RTL8731BU / RTL8733BU USB Wi-Fi, 0bda:f72b & 0bda:b733)
#   - sensor_gc5603_t41.ko  (GalaxyCore GC5603 ISP sensor driver, omitted from stock T41 release)
#
# Target vermagic: "4.4.94 SMP preempt mod_unload MIPS32_R2 32BIT "

FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        bc \
        bison \
        build-essential \
        ca-certificates \
        cpio \
        curl \
        flex \
        git \
        kmod \
        libelf-dev \
        libncurses5-dev \
        libssl-dev \
        lzma \
        python3 \
        u-boot-tools \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*

RUN useradd -m -u 1000 builder \
    && mkdir -p /work /out \
    && chown -R builder:builder /work /out

WORKDIR /work
COPY --chown=builder:builder build_modules.sh /work/build_modules.sh
RUN chmod +x /work/build_modules.sh

USER builder

VOLUME ["/out"]
ENTRYPOINT ["/work/build_modules.sh"]
