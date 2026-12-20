# Bundled libraries

The arm64 and armhf executables are built from this repository. Both embed Rubik, distributed under the [SIL Open Font License](../src/shared/components/design/fonts/OFL.txt).

The runtime contains unmodified shared libraries from Debian Trixie. The [arm64 lock](../rewrite/pi-runtime.lock) and [armhf lock](../rewrite/pi-runtime-armhf.lock) record the original package paths relative to https://deb.debian.org/debian/ and their SHA-256 digests. The archive includes individual copyright and license notices under `licenses/<package>/copyright`. Debian common license texts referenced there are in `/usr/share/common-licenses/` on Raspberry Pi OS.

The following links point to corresponding Debian source packages with upstream source, packaging patches and build instructions. To replace a library, unpack the runtime into a private directory, replace the shared object there, and use that directory in the launcher's library and driver paths.

- [freetype 2.13.3+dfsg-1+deb13u2](https://snapshot.debian.org/package/freetype/2.13.3+dfsg-1+deb13u2/) supplies libfreetype6.
- [graphite2 1.3.14-2+deb13u1](https://snapshot.debian.org/package/graphite2/1.3.14-2+deb13u1/) supplies libgraphite2-3.
- [harfbuzz 10.2.0-1+deb13u1](https://snapshot.debian.org/package/harfbuzz/10.2.0-1+deb13u1/) supplies libharfbuzz0b.
- [lame 3.100-6](https://snapshot.debian.org/package/lame/3.100-6/) supplies libmp3lame0.
- [libasyncns 0.8-6](https://snapshot.debian.org/package/libasyncns/0.8-6/) supplies libasyncns0.
- [libdecor-0 0.2.2-2](https://snapshot.debian.org/package/libdecor-0/0.2.2-2/) supplies libdecor-0-0.
- [libdrm 2.4.124-2](https://snapshot.debian.org/package/libdrm/2.4.124-2/) supplies libdrm-amdgpu1.
- [libglvnd 1.7.0-1](https://snapshot.debian.org/package/libglvnd/1.7.0-1/) supplies libegl1, libgles2, libglvnd0.
- [libsdl2 2.32.4+dfsg-1](https://snapshot.debian.org/package/libsdl2/2.32.4+dfsg-1/) supplies libsdl2-2.0-0.
- [libsndfile 1.2.2-2+deb13u1](https://snapshot.debian.org/package/libsndfile/1.2.2-2+deb13u1/) supplies libsndfile1.
- [libvorbis 1.3.7-3](https://snapshot.debian.org/package/libvorbis/1.3.7-3/) supplies libvorbisenc2.
- [libx11 2:1.8.12-1](https://snapshot.debian.org/package/libx11/2%3A1.8.12-1/) supplies libx11-xcb1.
- [libxcb 1.17.0-2](https://snapshot.debian.org/package/libxcb/1.17.0-2/) supplies libxcb-dri3-0, libxcb-present0, libxcb-randr0, libxcb-shm0, libxcb-sync1, libxcb-xfixes0.
- [libxcursor 1:1.2.3-1](https://snapshot.debian.org/package/libxcursor/1%3A1.2.3-1/) supplies libxcursor1.
- [libxfixes 1:6.0.0-2](https://snapshot.debian.org/package/libxfixes/1%3A6.0.0-2/) supplies libxfixes3.
- [libxi 2:1.8.2-1](https://snapshot.debian.org/package/libxi/2%3A1.8.2-1/) supplies libxi6.
- [libxkbcommon 1.7.0-2](https://snapshot.debian.org/package/libxkbcommon/1.7.0-2/) supplies libxkbcommon0.
- [libxrandr 2:1.5.4-1](https://snapshot.debian.org/package/libxrandr/2%3A1.5.4-1/) supplies libxrandr2.
- [libxrender 1:0.9.12-1](https://snapshot.debian.org/package/libxrender/1%3A0.9.12-1/) supplies libxrender1.
- [libxshmfence 1.3.3-1](https://snapshot.debian.org/package/libxshmfence/1.3.3-1/) supplies libxshmfence1.
- [libxss 1:1.2.3-1](https://snapshot.debian.org/package/libxss/1%3A1.2.3-1/) supplies libxss1.
- [llvm-toolchain-19 1:19.1.7-3](https://snapshot.debian.org/package/llvm-toolchain-19/1%3A19.1.7-3/) supplies libllvm19.
- [lm-sensors 1:3.6.2-2](https://snapshot.debian.org/package/lm-sensors/1%3A3.6.2-2/) supplies libsensors5.
- [mesa 25.0.7-2+deb13u1](https://snapshot.debian.org/package/mesa/25.0.7-2+deb13u1/) supplies libegl-mesa0, libgbm1, libgl1-mesa-dri, mesa-libgallium.
- [mpg123 1.32.10-1+deb13u1](https://snapshot.debian.org/package/mpg123/1.32.10-1+deb13u1/) supplies libmpg123-0t64.
- [opus 1.5.2-2](https://snapshot.debian.org/package/opus/1.5.2-2/) supplies libopus0.
- [pulseaudio 17.0+dfsg1-2](https://snapshot.debian.org/package/pulseaudio/17.0+dfsg1-2/) supplies libpulse0.
- [wayland 1.23.1-3](https://snapshot.debian.org/package/wayland/1.23.1-3/) supplies libwayland-client0, libwayland-cursor0, libwayland-egl1, libwayland-server0.
- [z3 4.13.3-1](https://snapshot.debian.org/package/z3/4.13.3-1/) supplies libz3-4.
