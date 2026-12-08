# Hardware Map — Ingenic T41NQ + GC5603 + RTL8731BU (CamHi / HX `C6F0SoZ0N0P0L2`)

Reverse-engineered entirely from the verified 16 MiB SPI NOR dump (`mtd0.bin`–`mtd4.bin`), MIPS32r2 LE kernel modules (`work/ipc_stock/modules/*.ko`), stock `ipc_server` binary, decompressed `vmlinux.bin` (`3.10.14__isvp_marmot_1.0__`), and JFFS2 `appfs` (`work/appfs_stock/*.ini`).

---

## 1. Platform & Dump Integrity

- **Board Identity (`config_devtype.ini`):** Product `C6F0SoZ0N0P0L2`, Vendor `HX`, Firmware `V30.1.22.16.3-20240508`
- **SoC:** Ingenic T41NQ (`XBurst2` dual-core MIPS32r2 LE, 128 MiB RAM)
- **SPI NOR Flash:** `FM25Q128A` / `FS25Q128F2TFI` — 16 MiB exact (`16,777,216` bytes / `0x01000000`)
- **UART Console:** `ttyS1`, `115200 8N1` (U-Boot `isvp_t41#` password: `HI2105CHIP`)
- **U-Boot Environment:** Located inside `mtd0` at offset **`0x3c000`**, size **`0x4000`** (16 KiB), CRC32 verified OK

| Partition | File | Offset | Size | Bytes | SHA-256 | Contents |
|---|---|---:|---:|---:|---|---|
| `mtd0` | `mtd0.bin` | `0x000000` | `0x040000` (256 KiB) | `262,144` | `F6F5F3B95197AACE1E522433BE9445BF1C6A410D5CC4377C755E687C2A52B27B` | U-Boot SPL + U-Boot 2013.07 + env @ `0x3c000` |
| `mtd1` | `mtd1.bin` | `0x040000` | `0x160000` (1408 KiB) | `1,441,792` | `0D9EC54EE58B6D69FA8E54523E00C60DD8760B272DB50E77F2DB749F45322F9A` | Legacy uImage LZMA (`Linux-3.10.14__isvp_marmot_1.0__`) |
| `mtd2` | `mtd2.bin` | `0x1a0000` | `0x3a0000` (3712 KiB) | `3,801,088` | `E5C8F0F80DAAA906D7265560BB78B427CB0F7FD94C99CC659053A8396E94E024` | SquashFS 4.0 XZ (`root`) |
| `mtd3` | `mtd3.bin` | `0x540000` | `0xa30000` (10432 KiB) | `10,682,368` | `D174EBAFE45935F6418ED76E8E79D9AB0F5A5AFE2D953B093F7F0A03E2F16595` | SquashFS 4.0 XZ (`ipc`, modules, `gc5603-t41.bin`) |
| `mtd4` | `mtd4.bin` | `0xf70000` | `0x090000` (576 KiB) | `589,824` | `5CE16A7AB2967BB7FF6A993AB1C64550AD8E082BD5DBCE2E3857E3730D8A4C9B` | JFFS2 LE (`appfs`, 73 files, `/mnt/mtd/ipc/conf`) |
| **Total** | | `0x000000` | `0x1000000` (16 MiB) | **`16,777,216`** | | Exact 16 MiB SPI NOR match |

---

## 2. Complete GPIO Map (`PA=0..31`, `PB=32..63`, `PC=64..95`, `PD=96..127`)

| GPIO | Bank Pin | Function / Peripheral | Dir / Mux | Init State | Active Polarity | Evidence / Verification Status |
|---:|---|---|---|---|---|---|
| **12** | `PA12` | `i2c0` (GC5603 sensor I2C) | Func 1 | Mux | Open-drain | **Confirmed** (`vmlinux.bin` `jz_gpio_func_def` `i2c0-pa` mask `0x00003000`) |
| **13** | `PA13` | `i2c0` (GC5603 sensor I2C) | Func 1 | Mux | Open-drain | **Confirmed** (`vmlinux.bin` `jz_gpio_func_def` `i2c0-pa` mask `0x00003000`) |
| **15** | `PA15` | Sensor `MCLK0` (`cgu_cim`, 27 MHz) | Func 1 | Mux | Clock | **Confirmed** (`sinfo.ko` `.data cim_gpio=15` + `sensor_gc5603_t41.ko` `jzgpio_set_func(0,1,0x8000)`) |
| **18** | `PA18` | Sensor `GC5603` Reset (`RSTN`) | Out | High | **Active-LOW** (1→0→1, 20 ms) | **Confirmed** (`sinfo.ko` `.data reset_gpio=18`) |
| **32–37** | `PB00–PB05` | MicroSD / `msc0` (4-bit SDIO) | Func 0 | Mux | SDIO | **Confirmed** (`vmlinux.bin` `msc0-pB` mask `0x0000003f`) |
| **38–43, 45–48** | `PB06–PB11, PB13–PB16` | Ethernet RMII (`gmac_pb`) | Func 0 | Mux | RMII | **Confirmed** (`vmlinux.bin` `gmac_pb` mask `0x0001efc0`) |
| **49** | `PB17` | IR-Cut coil 1 (**Day / Filter IN**) | Out | Low (`0`) | **Active-HIGH** (300 ms pulse) | **Confirmed** (`ircut.ko` `ioctl(0)` + `ipc_server` `HI_IRCut_Switch("color")`) |
| **50** | `PB18` | IR-Cut coil 2 (**Night / Filter OUT**) | Out | Low (`0`) | **Active-HIGH** (300 ms pulse) | **Confirmed** (`ircut.ko` `ioctl(1)` + `ipc_server` `HI_IRCut_Switch("blackwhite")`) |
| **57** | `PB25` | Alarm Relay output (`/dev/relay`) | Out | Low (`0`) | **Active-HIGH** (`1` = ON) | **Confirmed** (`relay.ko` `gpio_request(57)`, `val==1 -> HIGH`) |
| **59** | `PB27` | Factory Reset button (`/dev/reset`) | In | Input | Pushbutton (typically active-LOW) | **Confirmed pin/dir** (`reset.ko` `gpio_direction_input(59)`); polarity **deduced** (raw level returned via `ioctl(0)`) |
| **61** | `PB29` | USB Wi-Fi Power Enable (`/dev/wifien`) | Out | Low (`0`) | **Active-LOW** (`0` = ON, `1` = OFF) | **Confirmed** (`wifien.ko` `ioctl(0,1)->LOW`, `ioctl(0,0)->HIGH`; matches OpenIPC `rtl8733bu-t31-camhipro`) |
| **63** | `PB31` | Speaker Amplifier Enable (`PA_EN`) | Out | Low (`0`) | **Active-HIGH** (`1` = ON) | **Confirmed** (`audioout.ko` `gpio_request(63)` + `audio.ko` `.data spk_gpio=63, spk_level=1`) |
| **75** | `PC11` | PTZ Tilt Motor phase A | Out | Low (`0`) | Active-HIGH (stepper) | **Confirmed** (`motor.ko` `platform_motor_probe` `motor_gpio_addr_titl[0]=75`; *note 1*) |
| **76** | `PC12` | RS-485 DE/RE **or** PTZ Tilt phase B | Out | High (`1`) | `rs485.ko`: `ioctl(0)->1`, `ioctl(1)->0` | **Confirmed** (`rs485.ko` `gpio_request(76)` and `motor.ko` `titl[1]=76`; *note 1*) |
| **77** | `PC13` | PTZ Tilt Motor phase C | Out | Low (`0`) | Active-HIGH (stepper) | **Confirmed** (`motor.ko` `motor_gpio_addr_titl[2]=77`; *note 1*) |
| **78** | `PC14` | PTZ Tilt Motor phase D | Out | Low (`0`) | Active-HIGH (stepper) | **Confirmed** (`motor.ko` `motor_gpio_addr_titl[3]=78`; *note 1*) |
| **79** | `PC15` | PTZ Pan Motor phase A | Out | Low (`0`) | Active-HIGH (stepper) | **Confirmed** (`motor.ko` `motor_gpio_addr_pan[0]=79`; *note 1*) |
| **80** | `PC16` | PTZ Pan Motor phase B | Out | Low (`0`) | Active-HIGH (stepper) | **Confirmed** (`motor.ko` `motor_gpio_addr_pan[1]=80`; *note 1*) |
| **81** | `PC17` | 850 nm IR LED (`/dev/rled`) | Out | High (`1`) | **Active-LOW** (`adctype=0`) / Active-HIGH (`adctype=1`) | **Confirmed** (`rled.ko` init `1` + `load_drv` + `config_factory.ini adctype=0` + `ipc_server` `HI_Infra_IOCtl`) |
| **82** | `PC18` | White Floodlight LED (`/dev/wled`) | Out | Low (`0`) | **Active-HIGH** (`1` = ON) | **Confirmed** (`wled.ko` init `0`, `val==1 -> HIGH` + `ipc_server` `HI_Infra_WLedIOCtl`) |
| **83** | `PC19` | PTZ Pan Motor phase C | Out | Low (`0`) | Active-HIGH (stepper) | **Confirmed** (`motor.ko` `motor_gpio_addr_pan[2]=83`; *note 1*) |
| **84** | `PC20` | PTZ Pan Motor phase D | Out | Low (`0`) | Active-HIGH (stepper) | **Confirmed** (`motor.ko` `motor_gpio_addr_pan[3]=84`; *note 1*) |
| — | — | External Alarm Input (`/dev/extalarm`) | None | — | Dummy stub | **Confirmed** (`extalarm.ko` has zero `gpio_*` imports and always returns `0`) |

> **Note 1 (`motor.ko` vs `rs485.ko`):** Stock `load_drv` loads `rs485.ko` (which claims `PC12` / GPIO 76) and does **not** load `motor.ko`, because CamHi boards with external PTZ/MCU control use RS-485 (`ttyS0` @ 9600 8N1 per `config_com485.ini`), while direct-stepper variants load `motor.ko` (`PC11–PC16, PC19–PC20` + `tcu_chn0`).
>
> **Note 2 (IR LED `PC17` polarity):** In `rled.ko`, GPIO 81 initializes to `1` (HIGH). In `load_drv`, only boards with `adctype=1` immediately run `rledctrl 0` to turn the IR LED off; this camera's `config_factory.ini` sets `adctype="0"`, and `ipc_server` `HI_Infra_IOCtl` (`0x004da8e4`) drives GPIO 81 LOW (`0`) when activating night illumination under `adctype=0`. Therefore `majestic.yaml` sets `backlightPin: 81` and `backlightInvert: true`. If your LED board behaves inversely, toggle `backlightInvert: false`.

---

## 3. Optical Sensor (`GC5603`), ISP & Day/Night Sensing

- **Sensor Model:** GalaxyCore **GC5603** (Chip ID registers `0x03f0=0x56`, `0x03f1=0x03`, driver version `H20230720a`)
- **I2C Bus & Address:** `i2c0` (`PA12` / `PA13`), 7-bit address **`0x31`**
- **Master Clock:** `MCLK0` on **`PA15`** (GPIO 15), `cgu_cim` parent `vpll`, frequency **27 MHz** (`27,000,000` Hz)
- **Reset / Powerdown:** `reset_gpio = 18` (`PA18`, active-low pulse); `pwdn_gpio = -1` (not connected)
- **Supported Sensor Modes (`sensor_gc5603_t41.ko`):**
  - Linear 25 fps: `2880x1620` (default) and `2960x1666`
  - WDR/DOL 15 fps: `2880x1620`
- **Stock ISP Parameters (`load_drv`):** `tx-isp-t41.ko clk_name='mpll' isp_clk=300000000 direct_mode=1 ivdc_mem_line=405`
- **Stock IQ Calibration File:** `gc5603-t41.bin` (`254,032` bytes, SHA-256 `4A0F449761633A93...`) — non-Zeratul ISVP tuning
- **Ambient Light / Day-Night Switching:**
  - **Hardware ADC:** Ingenic SARADC **Channel 0 (`AUX0`)** via `/dev/jz_adc_aux_0` (`config_sysinfo.ini`: `saradcb2cswitchvalue=30`, `saradcc2bswitchvalue=70`)
  - **Software ISP IR (`config_softir.ini`):** Enabled by default (`default=1`, `normaltoiriso=40000`, `irtonormaliso=8000`, `irtonormalthres=230`); mapped in Majestic via `nightMode.lightMonitor: true` + `adcChannel: 0`.

---

## 4. Audio Subsystem

- **Codec:** Ingenic T41 **internal audio codec** (`audio.ko` `.data`: `internal_codec=1`, `aic_enable=1`)
- **Microphone:** Analog mono input on **Left channel** (`mic_mono_channel=1`, stock `involume=65`, `denoise=1`, `aec=0`)
- **Speaker Amplifier:** External PA enabled by **GPIO 63 (`PB31`)**, **Active-HIGH** (`audio.ko`: `spk_gpio=63, spk_level=1`; `audioout.ko`: `gpio_request(63)`, init `0`, active `1`).

---

## 5. Networking (Ethernet & USB Wi-Fi)

### Wired Ethernet (`eth0`)
- **MAC/PHY:** Ingenic T41 integrated GMAC (`Jz4775-9161`) + external 100 Mbps RMII PHY on `gmac_pb` (`PB06–PB11`, `PB13–PB16`)
- **Hardware MAC Address:** Vendor OUI `00:C8:7D:XX:XX:XX` (note: stock U-Boot env at `0x3c000` held factory placeholder `00:11:22:56:96:69`, while the stock firmware sets the device's unique `eth0` MAC at runtime)

### Internal USB Wi-Fi (`usb 1-1` / `wlan0`)
- **Chipset:** Realtek **RTL8731BU** (RTL8733B family, 2.4 GHz / 5 GHz USB Wi-Fi)
- **Exact USB VID:PID Table** (extracted from `rtw_usb_id_tbl` at `.data+0xe60` in `work/ipc_stock/modules/8733bu.ko`, `match_flags=0x0383`):
  - **`0bda:b733`** — Realtek RTL8733BU (USB multi-function)
  - **`0bda:f72b`** — Realtek RTL8731BU / RTL8733BU (USB single-function, Wi-Fi only)
- **Power Enable GPIO:** **GPIO 61 (`PB29`)**, **Active-LOW** (`0` = ON). OpenIPC's built-in `/etc/wireless/usb` profile `rtl8733bu-t31-camhipro` drives GPIO 61 LOW and runs `modprobe 8733bu`.
- **Kernel Module Status:** Official OpenIPC T41 (`4.4.94`) does **not** bundle `8733bu.ko`; build it cleanly using `openipc_deploy/wifi_build/` against `OpenIPC/realtek-wlan` (`rtl8733bu` branch).

---

## 6. SPI NOR Flash Layout Comparison (16 MiB `FM25Q128A`)

> **CRITICAL:** `mtd0` (`0x000000`–`0x040000`, 256 KiB) is **preserved untouched** across both layouts. U-Boot env remains at `0x3c000` (`0x4000` bytes).

| Region | Stock Layout (`sfc0_nor`) | OpenIPC Layout (`sfc0_nor`) |
|---|---|---|
| `0x000000`–`0x040000` (256 KiB) | `mtd0`: `boot` (U-Boot + env @ `0x3c000`) | **`mtd0`: `boot` (PRESERVED UNTOUCHED)** |
| `0x040000`–`0x1a0000` (1408 KiB) | `mtd1`: `kernel` (Linux 3.10.14) | `mtd1`: `kernel` (`0x040000`–`0x340000`, 3072 KiB; `uImage.t41n` = 1,917,569 B) |
| `0x1a0000`–`0x540000` (3712 KiB) | `mtd2`: `root` (SquashFS) | ↑ *(inside `kernel` + `rootfs`)* |
| `0x540000`–`0xf70000` (10432 KiB) | `mtd3`: `ipc` (SquashFS) | `mtd2`: `rootfs` (`0x340000`–`0xD40000`, 10240 KiB; `rootfs.squashfs.t41n` = 5,894,144 B) |
| `0xf70000`–`0x1000000` (576 KiB) | `mtd4`: `appfs` (JFFS2) | `mtd3`: `rootfs_data` (`0xD40000`–`0x1000000`, 2816 KiB, JFFS2 overlay) |

- **Stock `bootargs`:** `console=ttyS1,115200n8 mem=90M@0x0 rmem=29M@0x5A00000 nmem=9M@0x7700000 init=/linuxrc rootfstype=squashfs root=/dev/mtdblock2 rw mtdparts=sfc0_nor:256k(boot),1408k(kernel),3712k(root),10432k(ipc),-(appfs) lpj=11968512`
- **OpenIPC `bootargs`:** `console=ttyS1,115200n8 panic=20 root=/dev/mtdblock2 rootfstype=squashfs init=/init mtdparts=sfc0_nor:256k(boot),3072k(kernel),10240k(rootfs),-(rootfs_data) mem=64M@0x0 rmem=64M@0x4000000`
