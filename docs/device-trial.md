# Rec Tablet device acceptance trial

## Raspberry Pi Zero 2 W

Use Raspberry Pi OS Trixie **32-bit or 64-bit** (Desktop or Lite) and a landscape 1024 × 600
touchscreen. Configure the panel and its touch controller according to the
panel vendor's instructions. Enable full VC4 KMS and check that the connected
display advertises 1024 × 600 as its preferred mode. The app uses SDL2
KMSDRM, EGL and OpenGL ES 2 directly from the local console.

From the repository root in a desktop terminal or on the local text console,
run `./rec-tablet-pi`. A terminal inside the desktop uses Wayland or X11.
For direct KMSDRM testing, use a local console with no compositor running.
If you see “kmsdrm not available” on the desktop, check that you have the
latest launcher and run `unset SDL_VIDEODRIVER` before retrying.
The launcher chooses the build that matches `dpkg --print-architecture` (armhf or arm64). To isolate test data,
use `./rec-tablet-pi --database "$PWD/trial.sqlite3"`. Allow 200 MiB of free
space for the first launch. The launcher unpacks the graphics runtime under
`$XDG_CACHE_HOME/rec-tablet` or `~/.cache/rec-tablet`.

### Alternative for the 64-bit thin release archive

Only use these installation steps if deploying the separate
`rec-tablet-linux-arm64.tar.gz` archive without the bundled runtime.
From the directory containing the archive, run the following as the local console user.

```sh
dpkg --print-architecture   # expect arm64
sudo apt update
sudo apt install libsdl2-2.0-0 libgles2 libegl-mesa0 libgl1-mesa-dri libgbm1 \
    libfreetype6 libharfbuzz0b libcurl4t64 libsqlite3-0 ca-certificates
mkdir -p "$HOME/rec-tablet-trial"
tar -xzf rec-tablet-linux-arm64.tar.gz -C "$HOME/rec-tablet-trial"
cd "$HOME/rec-tablet-trial"
ldd usr/bin/rec-tablet
usr/bin/rec-tablet --help
```

Resolve any missing libraries before launch. Use an active local VT with
access to the DRM card, render node and touchscreen input device. Check
`id`, `ls -l /dev/dri /dev/input` and `cat /sys/class/drm/card*-*/modes`
if startup or input fails. Ensure no compositor owns the display. If SDL
reports that KMSDRM is unavailable, check the SDL2 build and VC4 driver.
Run the app as the console user with a dedicated trial database.

```sh
SDL_VIDEODRIVER=kmsdrm ./usr/bin/rec-tablet --fullscreen --database "$PWD/trial.sqlite3"
```

For a desktop trial, extract the matching amd64 archive on a compatible
Linux host with the same runtime libraries and launch without the
`SDL_VIDEODRIVER` override. The desktop entry expects `rec-tablet` on PATH
and its icon installed in the hicolor theme. The archive includes the Rubik
font license in `usr/share/doc/rec-tablet/OFL.txt`.

## Acceptance checks

Use synthetic records throughout. A desktop smoke test cannot establish
KMSDRM, physical input or battery performance.

1. Verify startup shows the login keypad and readable text. Tap near all four corners and the center. Check orientation, mapping, drag tracking and single activation per touch. Verify the control sizes at the panel's actual DPI.
2. Verify the two-column class grid, scheduled-date calendar, three-option lesson menu, and two-column attendance pages on the 1024 × 600 screen. Check class changes across pages, month navigation, selected-date highlighting, a partial last attendance page, and the long swimmer name. The large profile has twelve attendance cards per page and touch targets of at least 48 logical pixels in the software layout. The private-class workflow remains on its current design; a separate private-class layout is deferred.
3. Start SPA Device Exports sharing with synthetic class data, then log in using the instructor’s six-digit code. Test leading zeroes, an invalid code, ended sharing, and a disconnected server. Confirm failures stay on login and can be retried. After a successful login, disable networking. Open each class, toggle swimmers present or absent in Attendance, and confirm an older lesson marks unchecked active swimmers absent when it opens. Tap a normal skill to assess the class. Hold a normal skill for two seconds to open Single, Multi (when available) and Class. Check group setup, then choose an individual swimmer and tap the completed subskills. Confirm the checklist stays open after the last subskill; save with the green checkmark rail button. Repeat until three saved successful attempts complete a skill; verify feedback at 0/3, 1/3, 2/3, and completion. Also open each timed benchmark, select multiple swimmers, enter laps, start and reset the heat timer, count laps by tapping swimmer names, and verify save records completed and incomplete times in Feedback.
4. Leave a subskill checklist unfinished, save it with the green checkmark, and verify the attempt appears in Feedback without increasing successful progress. Start another attempt and discard it with the red X. Hold a checked skill for two seconds and confirm its newest successful check and observation are removed. Review an older attempt through Feedback and confirm corrections still change earned progress only after submission.
5. On My Classes, test Cancel and Escape before confirming Log out. Confirm the keypad returns, and a different instructor cannot see the first instructor’s work. Re-login as the first instructor and check attendance, saved assessments, and drafts. On a disposable test image, interrupt device power after a completed save and verify the keypad appears after boot; re-login with sharing active to verify database integrity and saved work. Record any storage errors after reboot.
6. Publish a reordered roster with stable IDs, then log out and log in with its new share code and confirm that all results still belong to the correct swimmer. Export and inspect the snapshot on a separate computer.
7. Try the actual enclosure and input device with wet hands and representative water exposure. Check accidental touches, button activation, paging, visibility, and recovery from a mistaken mark. Software cannot establish waterproofing or reliable submerged touch response.
8. Run for a full representative teaching shift on battery. Check startup time, heat, readability in pool lighting, touch latency, and endurance. Record the exact hardware, OS, screen resolution/DPI, SDL2 and Mesa versions, enclosure, and results before considering the wearable trial passed.

Actual hardware selection, waterproofing, wet-touch reliability, battery endurance, and automatic data transfer remain outside the completed software checks.
