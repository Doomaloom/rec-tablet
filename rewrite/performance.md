# Performance and verification

## What changed

The UI thread applies edits immediately and sends owned payloads to a bounded, ordered SQLite worker. Navigation drains pending edits. A failed write restores the persisted state. WAL and FULL synchronous commits stay enabled. Linked attendance changes update the affected outbox record, preserving frozen operations and server revisions. Bulk changes still use full reconciliation.

The renderer batches textured quads, caches shaped text and glyphs, and reuses frame and screen storage. The event loop wakes on input or a deadline. Timed heats use SDL contact timestamps so a waiting database operation cannot inflate a swimmer’s time. Oversized rosters and skill lists paginate.

## Reproduce on a development host

Run these commands from the repository root. The speed build uses the pinned compiler. The attendance repository test alternates the targeted and full reconciliation paths on the same database.

```sh
make test
make compare
make bench
dist/odin-sdk/odin test odin/repository/attendance -o:speed -out:dist/odin/attendance-test
```

The following results came from an x86-64 Ryzen 5 3600 desktop with an offscreen Mesa renderer. They describe a synthetic tap in the mounted app, starting at input dispatch. GPU completion, a physical touch controller and display scanout are outside this measurement.

| Twelve-swimmer attendance, 32 warm-up taps and 200 measured taps | p50 | p95 | p99 |
| --- | ---: | ---: | ---: |
| Dispatch through the local edit | 0.002 ms | 0.205 ms | 0.518 ms |
| Dispatch through GLES submission | 0.148 ms | 0.897 ms | 0.954 ms |
| UI thread CPU through submission | 0.149 ms | 0.262 ms | 0.311 ms |
| Remaining wait for SQLite after submission | 0.683 ms | 2.193 ms | 3.511 ms |

The [benchmark](../odin/tests/integration/benchmark.odin) drains the queue before each swap to isolate storage wait. In a separate burst it left 127 edits pending, unmounted the view and verified the last mark in SQLite. Warm attendance frames used a single draw batch, zero additional glyph uploads or text shaping calls, and zero screen arena growth. The UI thread used panic allocators during measurement. This check excludes allocations inside drivers, system libraries and the worker.

The isolated memory-backed selection path took a median 153 ns per operation across three runs. The archived [Go benchmark](reference/attendance.txt) recorded 5,908 ns and 64 allocations per incremental operation. The two harnesses use different UI implementations and omit disk and display time.

With 1,024 linked records and 20 samples per path, the [storage comparison](../odin/repository/attendance/capture_test.odin) recorded a median of 1.113 ms for a targeted attendance commit and 9.218 ms for full reconciliation. The p95 values were 1.222 ms and 10.455 ms.

The [desktop replay](reference.md) matched all 15 expected routes, titles and row counts across three lifecycles. Login and lesson screenshots had normalized mean absolute error from 0.00109 to 0.01434 against the Go captures, with text and icon rendering differences.

## Remaining device work

The ARM64 build targets Cortex-A53. The [device trial](../docs/device-trial.md) still needs a Pi Zero 2 W with the actual 1024 × 600 panel, KMSDRM and storage. Record input-to-visible latency with a high-speed camera, including taps during pending writes. Check lost taps, sustained heat timings, long-session memory, power, and cold startup. Repeat with a large linked roster and a full export.

Peak RSS for the desktop integration process including Mesa was 162,616 KiB, above the 64 MiB target. Measure the actual Pi process before treating the memory target as met. Streaming exports remain deferred until the peak for a large real-world export has been measured. No Pi latency or memory figure is inferred from the desktop run.
