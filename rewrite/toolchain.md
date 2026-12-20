# Odin compiler for Raspberry Pi Zero 2 W

Run `scripts/odin-bootstrap` from the repository root on Linux x86_64 with Bash, curl, GNU coreutils, tar and gzip. The script verifies the SHA-256 of the [official dev-2026-12 archive](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12) before extraction and checks that `dist/odin-sdk/odin version` reports `dev-2026-12-nightly:709b1cf`. The compiler and cached archive stay in ignored `dist/`. Move a damaged archive or stale SDK aside and rerun the script to replace it.

See the [Pi build guide](arm64.md) for both 32-bit and 64-bit releases. To compile a single ARM64 object without a linker or target libraries, run the following with an Odin package directory in place of `path/to/package`.

```sh
dist/odin-sdk/odin build path/to/package -target:linux_arm64 -microarch:cortex-a53 \
    -build-mode:obj -use-single-module -out:dist/pi.o
file dist/pi.o
```

Expect an ELF64 AArch64 relocatable object. Linking an executable also requires a compatible ARM64 linker, sysroot and target libraries.
