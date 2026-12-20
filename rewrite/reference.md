# Desktop reference

The [reference images](reference/) capture the 1024 × 600 large layout of the Go application at `a202064`. They use synthetic data. The 15 lesson frames came from two matching runs on the Fyne software test canvas. The login image was captured separately. The old application remains available in Git.

Run `make compare` with ImageMagick 7 and a working offscreen Mesa backend. This runs the production login smoke test and the Odin workflow replay, then prints the mean absolute error for each image. The number in parentheses is normalized to the channel range. Use it to locate changes for inspection. A nonzero difference is expected across renderers, particularly on text and icons. The target reports differences without imposing a pixel threshold.

The [sequence](../odin/tests/integration/sequence.json) gives the expected route, title, row count and reference PNG hash at each step. The first frame starts at My Classes on 2026-09-04 after importing [classes.json](../examples/classes.json) into a temporary database and marking the first roster absent. Each subsequent tap uses pixel coordinates on the preceding screen, from the top left.

The replay covers the calendar, lesson menu, attendance, three toggles on one swimmer, skills, a class assessment, a criterion mark, cancellation and feedback. It checks persisted attendance, the draft and its removal on cancellation, and repeats the flow across three independent sessions. It bypasses network login. Run it without image comparison using `make odin-integration`.

[attendance.txt](reference/attendance.txt) records the earlier Go memory-backed benchmark for twelve swimmers. See the [performance notes](performance.md) for measurement boundaries.
