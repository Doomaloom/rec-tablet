# Rec Tablet

Rec Tablet is an offline lesson companion for swim instructors. Its native Odin application uses a single 1024 × 600 landscape layout for the 10.1-inch touchscreen. The deployment target is a Raspberry Pi Zero 2 W running Raspberry Pi OS Lite with SDL2 KMSDRM and OpenGL ES 2.

## Run on Raspberry Pi OS

From the repository root in a Pi desktop terminal or on the local text console, run

```sh
./rec-tablet-pi
```

On the Raspberry Pi OS Trixie desktop the app opens fullscreen using Wayland or X11. On a text console without a desktop it uses KMSDRM directly. If a previous launch command set a video driver in your shell, run `unset SDL_VIDEODRIVER` to restore automatic selection.

The launcher selects the 32-bit (armhf) or 64-bit (arm64) build from the installed OS, including 32-bit systems with a 64-bit kernel. Both builds target the Cortex-A53 in the Pi Zero 2 W. Keep the `pi/` directory beside the launcher. The first run verifies and unpacks the bundled libraries into the user cache. Allow about 200 MiB of free space. Subsequent launches reuse the cache. Launch requires no package installation, build tools, administrator privileges or internet access. Instructor login still requires the sharing server.

## Build and run on desktop

### macOS

Install the Apple Command Line Tools with `xcode-select --install`. Once installation finishes, set up [Homebrew](https://brew.sh/) and run this once in a native terminal.

```sh
brew install sdl2-compat freetype harfbuzz
```

The build uses `odin` from your PATH when available. On Apple silicon without Odin, the first build downloads and verifies the pinned compiler under `dist/`. Automatic installation requires macOS 26 or later. On macOS versions before 26 or on Intel Macs, install a compatible [Odin](https://odin-lang.org/docs/install/) compiler first (try `brew install odin`) and check that `odin version` works. The app uses macOS OpenGL, SQLite and libcurl.

From the repository root, launch the app with `make run`. To pass launch options, use `ARGS`, for example `make run ARGS="--database dist/trial.sqlite3 --fullscreen"`.

### Linux

On an x86-64 Linux development machine, install Make, Bash, curl, GNU coreutils, tar, gzip, a C compiler and linker, and development libraries for SDL2, GLESv2, FreeType, HarfBuzz, SQLite and libcurl. Headless tests use Mesa software rendering and local HTTP test servers. The review tracker uses Python 3.9+ with SQLite. The app needs no Python runtime.

```sh
make build
./dist/native/rec-tablet --fullscreen
```

The first build downloads and verifies the [pinned compiler](rewrite/toolchain.md) under `dist/`. To use an isolated test database, run `make run ARGS="--database $PWD/dist/trial.sqlite3"`. Otherwise data lives under `$XDG_DATA_HOME/rec-tablet` or `~/.local/share/rec-tablet`. Keep existing session directories and profile files alongside their databases. Back up the entire data directory with the app closed before a device upgrade.

| Command | Result |
| --- | --- |
| `make test` | Odin unit tests, offscreen workflow replay and review tracker tests |
| `make vet` | Odin and shell checks |
| `make smoke` | Isolated login and PNG capture under `dist/native/smoke/` |
| `make compare` | Replay and compare the 15 lesson frames and login with the [reference captures](rewrite/reference.md) using ImageMagick |
| `make bench` | Optimized attendance and rendering measurements |
| `make package` | Linux x86-64 archive under `dist/native/` |
| `make package-arm64` | Pi archive at `dist/native/rec-tablet-linux-arm64.tar.gz` |
| `make pi-bundle` | Refresh the checked-in 64-bit Pi executable and offline runtime |
| `make pi-bundle-armhf` | Refresh the 32-bit Pi executable and offline runtime using Clang |
| `make odin-pi-probe` | Direct display and touch probe at `dist/odin/probe-arm64` |

`make test` runs the timed heat regression without writing screenshots. To save eight PPM images of setup, swimmer selection, ready, running and paused heats, on-time and late finishes, and pagination under `dist/replay/timed/`, run `make odin-integration` followed by `SDL_VIDEODRIVER=offscreen dist/odin/integration --timed-capture`.

The [Pi build guide](rewrite/arm64.md) lists cross-linker and sysroot requirements. Follow the [device trial](docs/device-trial.md) to test the physical display, touch controller and local database. [Remote QA](docs/iphone-qa.md) runs the desktop app on an isolated X server.

## Instructor workflow

1. Start sharing in Device Exports and enter the six-digit instructor code, including any leading zeroes. Login requires a connection. Restart and logout require a fresh code. Saved profiles and drafts remain on the tablet.
2. Choose a date and class on My Classes. Tap Attendance to mark present swimmers. The app marks unchecked active swimmers absent when opening past lessons. Use Lesson Plan to review downloaded activities and open their marking screens.
3. In Skills, tap a regular skill to assess the class. Hold it for two seconds to choose Single, Multi (when available) or Class. Use the green check to save or the red X to discard. Untouched or incomplete attempts do not earn a success. Three successful attempts complete a skill. Timed heats record laps against a shared clock.
4. In Feedback, switch between in-progress and completed skills, inspect earlier attempts and submit corrections. Hold a completed swimmer control for two seconds to undo the latest success. Holding a class card for five seconds opens a separate confirmation that deletes class assessment progress while keeping attendance.
5. Confirm Log out on My Classes. Pending saves finish before the session closes. Bound results upload at shift boundaries, with queued work retained for retry. Drafts stay local. The app does not synchronize during lessons.

Hold Clear on the keypad or the My Classes title for three seconds to open Device Setup. Ctrl+Shift+M also opens setup. On OS Lite, use a keyboard to type the server URL or supply it at launch. Configure Share Server accepts HTTPS, or HTTP on loopback for development. The initial server can be set with `--share-server` or `REC_TABLET_SHARE_SERVER`. Signed-in setup also offers Export Data. F11 toggles fullscreen. Escape or Alt+Left goes back.

## Curriculum and conversion

The [report-card catalog](src/workflows/swimming/curriculum/catalog.json), historical catalog, migration rules, planned skills and short titles are embedded at build time. Their source files and the Rubik fonts remain at their original asset paths. Rebuild after changing them. The HTML extractor produces the historical template format. Review differences before updating curriculum data.

```sh
./dist/native/rec-tablet adapt-rosters --dataset-id demo-autumn-2026 --instructor "Alex Instructor" examples/sister-roster.json dist/classes-adapted.json
./dist/native/rec-tablet extract-curriculum --output dist/curriculum.json ../COB-Aquatics-SPA/frontend/src/workflows/swimming/print/attendance/templates
```

## Development

Start with [navigation and screen lifetimes](odin/navigation/README.md). The SDL host owns the event loop, the workflow registers features, and the repository handles SQLite transactions and result synchronization. The [performance notes](rewrite/performance.md) describe the measured interaction path. The [component ledger](rewrite/README.md) documents agent handoffs. The [review snapshot](rewrite/status.md) preserves decisions and test evidence across checkouts. Earlier implementations are available in Git at `a202064`.
