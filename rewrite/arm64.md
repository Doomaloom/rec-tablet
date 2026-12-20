# ARM64 cross-build

From the repository root on Linux x86_64, install the [pinned compiler](toolchain.md) with `scripts/odin-bootstrap`. The linker script also uses Bash, GNU coreutils, curl, GNU ar, bsdtar (libarchive) and LLVM ld.lld. Use file and GNU readelf for inspection.

```sh
scripts/odin-arm64 odin/probe dist/probe-arm64
file dist/probe-arm64
readelf -l dist/probe-arm64 | grep interpreter
readelf -d dist/probe-arm64 | grep NEEDED
```

The two arguments are an Odin package directory and an output file. The script compiles a single position-independent object for Linux ARM64 Cortex-A53, then links a dynamic PIE executable. Expect AArch64 and the interpreter `/lib/ld-linux-aarch64.so.1`. Only referenced libraries appear in the dynamic section.

`arm64.lock` lists SHA-256 digests and archive paths from Debian Trixie's arm64 package index. Missing packages download from deb.debian.org into ignored `dist/arm64/`. The script verifies cached archives on every build, then extracts them into a temporary sysroot without executing package scripts. An offline build requires all ten cached files. If a mirror retires a package, recover the exact archive from a Debian snapshot or review and refresh the lock against a trusted Trixie index.

Run on a 64-bit Raspberry Pi OS Trixie device with the matching runtime packages installed. The probe needs libsdl2-2.0-0, libgles2, libfreetype6, libharfbuzz0b, libcurl4t64, libsqlite3-0 and their dependencies. The sysroot is for linking only. ELF inspection cannot verify device graphics, input or runtime performance.

## Device check

Run the ARM64 executable from the Pi console with access to DRM and input devices.

```sh
SDL_VIDEODRIVER=kmsdrm ./probe-arm64 --interactive
```

The probe requires KMSDRM and a 1024×600 drawable. Touch the screen and check that the yellow square follows your finger. After the probe reads back the rendered marker and swaps the frame, lift your finger and tap within the top-right 10% of both axes to pass. Mouse input cannot complete the check. Closing the window or pressing a key aborts with a failing exit status.

On the development host, `make odin-smoke` exercises a synthetic touch and pixel readback at the same resolution. It provides no evidence of physical input or KMSDRM support.

## Offline checkout

`./rec-tablet-pi` starts the checked-in [ARM64 executable](../pi/rec-tablet) on a stock [Raspberry Pi OS Lite Trixie arm64 image](https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-12-18/2026-12-18-raspios-trixie-arm64-lite.info). The launcher defaults to fullscreen KMSDRM and honors an explicit SDL video driver. It verifies the compressed runtime before first use, unpacks to a private cache keyed by the archive digest, and reuses it across executable updates. Its library paths apply only to this process. App data lives separately from the disposable library cache.

On the development host, `make pi-bundle` refreshes the executable and runtime after changes. It requires the cross-build tools above, GNU tar and xz. Commit the updated files in `pi/` together. The [runtime lock](pi-runtime.lock) covers the libraries missing from the Lite image, including the Mesa GBM and VC4 drivers. Review the [source list](../pi/SOURCES.md) and package notices when updating dependencies. The launcher uses the system's glibc, DRM, udev, curl, CA certificates and SQLite. Custom minimal distributions and older releases may have a different library set.

The initial build was checked with QEMU Cortex-A53 against ARM64 libraries corresponding to the Lite manifest. Checks included loading GBM and VC4, enumerating SDL KMSDRM, rendering the login screen offscreen and converting a roster. Physical display, input and timing still require the [device trial](../docs/device-trial.md).
