# Raspberry Pi cross-builds

From the repository root on Linux x86_64, install the [pinned compiler](toolchain.md) with `scripts/odin-bootstrap`. The linker script also uses Bash, GNU coreutils, curl, GNU ar, bsdtar (libarchive) and LLVM ld.lld. Use file and GNU readelf for inspection.

```sh
scripts/odin-arm64 odin/probe dist/probe-arm64
file dist/probe-arm64
readelf -l dist/probe-arm64 | grep interpreter
readelf -d dist/probe-arm64 | grep NEEDED
```

The first two arguments are an Odin package directory and an output file. The optional third argument is `arm64` (default) or `armhf`. For the default build, the script compiles a single position-independent object for Linux ARM64 Cortex-A53, then links a dynamic PIE executable. Expect AArch64 and the interpreter `/lib/ld-linux-aarch64.so.1`. Only referenced libraries appear in the dynamic section.

`arm64.lock` lists SHA-256 digests and archive paths from Debian Trixie's arm64 package index. Missing packages download from deb.debian.org into ignored `dist/arm64/`. The script verifies cached archives on every build, then extracts them into a temporary sysroot without executing package scripts. An offline build requires all ten cached files. If a mirror retires a package, recover the exact archive from a Debian snapshot or review and refresh the lock against a trusted Trixie index.

The 32-bit build targets the Cortex-A53 in the Zero 2 W using the ARM hard-float ABI and `/lib/ld-linux-armhf.so.3`. Its build packages are pinned in [armhf.lock](armhf.lock) and cached in `dist/armhf/`. The pinned Odin LLVM optimizer hits an alignment assertion on ARM32, so the build passes Odin's LLVM IR to Clang with `-O2`. Use an ARM-capable Clang on the development host (tested with Clang 23). No compiler is needed on the Pi. The original single-core Pi Zero uses a different CPU and is unsupported.

Run the example probe above on a 64-bit Raspberry Pi OS Trixie device with the matching runtime packages installed. The probe needs libsdl2-2.0-0, libgles2, libfreetype6, libharfbuzz0b, libcurl4t64, libsqlite3-0 and their dependencies. The sysroot is for linking only. ELF inspection cannot verify device graphics, input or runtime performance.

## Device check

Run the ARM64 executable from the Pi console with access to DRM and input devices.

```sh
SDL_VIDEODRIVER=kmsdrm ./probe-arm64 --interactive
```

The probe requires KMSDRM and a 1024×600 drawable. Touch the screen and check that the yellow square follows your finger. After the probe reads back the rendered marker and swaps the frame, lift your finger and tap within the top-right 10% of both axes to pass. Mouse input cannot complete the check. Closing the window or pressing a key aborts with a failing exit status.

On the development host, `make odin-smoke` exercises a synthetic touch and pixel readback at the same resolution. It provides no evidence of physical input or KMSDRM support.

## Offline checkout

`./rec-tablet-pi` selects the [32-bit executable](../pi/armhf/rec-tablet) for [Raspberry Pi OS Lite Trixie armhf](https://downloads.raspberrypi.com/raspios_lite_armhf/images/raspios_lite_armhf-2026-12-18/2026-12-18-raspios-trixie-armhf-lite.info) or the [64-bit executable](../pi/rec-tablet) for [Raspberry Pi OS Lite Trixie arm64](https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-12-18/2026-12-18-raspios-trixie-arm64-lite.info). The launcher uses fullscreen KMSDRM on the text console. Inside the desktop it selects Wayland when `WAYLAND_DISPLAY` is set, with X11 as a fallback when `DISPLAY` is also set. X11 alone uses the bundled EGL path by default. Explicit SDL video driver and X11 EGL settings take precedence. It verifies the compressed runtime before first use, unpacks to a private cache keyed by the archive digest, and reuses it across executable updates. Its library paths apply only to this process. App data lives separately from the disposable library cache.

On the development host, `make pi-bundle pi-bundle-armhf` refreshes both executables and runtimes after changes. This requires the cross-build tools above, GNU tar and xz. Commit the updated files in `pi/` together. The [arm64 runtime lock](pi-runtime.lock) and [armhf runtime lock](pi-runtime-armhf.lock) cover the libraries missing from the Lite image, including the Mesa GBM and VC4 drivers. Review the [source list](../pi/SOURCES.md) and package notices when updating dependencies. The launcher uses the system's glibc, DRM, udev, curl, CA certificates and SQLite. Custom minimal distributions and older releases may have a different library set.

Both builds were checked under QEMU with ARM libraries corresponding to the respective Lite manifests. Checks included loading GBM and VC4, enumerating SDL KMSDRM, rendering the login screen offscreen and converting a roster. Physical display, input and timing still require the [device trial](../docs/device-trial.md).
