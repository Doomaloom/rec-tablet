# Native POC architecture and transfer contract
> Historical reference for the Go implementation at `a202064`. See the [current Odin guide](../README.md) for builds and deployment.

## Boundaries

`src/workflows/swimming` owns swimming features, typed domain models, curriculum, transfer contracts, and SQLite schema. Each feature keeps its model/interface, controller, view, and tests together. Its repository applies domain rules within transactions. `src/shell` hosts feature content and common navigation controls; `src/shared/ui` supplies touch primitives. `src/platform` owns database connection policy, atomic file writes, and process locks. `src/app` assembles the desktop; `cmd/rec-tablet` handles CLI arguments and transfer tools. The shell and platform do not import swimming. See [the developer guide](code-guide.html) for the feature map and extension recipe. No HTTP service or browser renderer is started.

The Go implementation opens existing Python POC databases directly, using the same default path and schema version 1. Tests restore a Python-created SQL fixture and verify that roster and attendance data survive the intentional curriculum marking reset. Import/export formats and source IDs remain unchanged; the bundled catalog now includes app-specific split skill IDs and a new version. Close the previous app before opening its database; the Go process lock also respects a live legacy Qt lock.

The schema starts at version 1, migrated transactionally via `PRAGMA user_version`. SQLite uses foreign keys, WAL, FULL synchronous writes, and a busy timeout. Committed results and persistent draft edits are separate; replacing a result and adding its revision happen in one transaction. UI failures remain in controller state for quiet handling. A brief input guard prevents a tap carrying across a screen transition.

Progress belongs to an enrollment + skill + curriculum version, so students in different classes never share progress accidentally. When the bundled curriculum version changes, existing courses are moved to the new version and assessment rows are cleared; roster and attendance data remain. Attendance and observations also reference a dated lesson. Feedback orders observations by lesson date, then creation time; correcting an older observation does not make it today's observation.

Program identity (`aquatics`) and curriculum definitions live in data, not UI conditionals. Other program areas can supply a curriculum later. Accounts, configurable completion thresholds, and general-purpose plugin machinery are deferred. Bound device packages support result synchronization at login and logout.

## Import package v1

```json
{
  "schemaVersion": 1,
  "kind": "rec-tablet-classes",
  "datasetId": "durable-device-course-dataset",
  "instructor": "Alex Instructor",
  "courses": [{
    "sourceId": "course-12345-fall-2026",
    "name": "Splash 1",
    "level": "Splash1",
    "startTime": "16:00",
    "location": "Training Pool",
    "lessonDates": ["2026-09-04", "2026-09-11"],
    "swimmers": [{
      "sourceId": "durable-registration-person-id",
      "name": "Harrold",
      "level": "Splash1"
    }]
  }]
}
```

`sourceId` is required on every course and swimmer. Course IDs identify a specific course offering, not a recurring course name or reused course code. Swimmer IDs must remain stable within the dataset. Device UUIDs are assigned on first import, and the source references are retained. This POC does not infer IDs from a name, row index, or the sister app's generated roster IDs.

File imports use the active database and require the same `datasetId`; another dataset is rejected there. Temporary sister-app code imports automatically use a separate saved profile for each `datasetId` and instructor, so switching sessions does not mix or replace their work. Changing a name behind an existing swimmer source ID is rejected for manual resolution, including intentional spelling corrections; name-edit reconciliation is deferred. Different swimmers may have identical names if their durable source IDs differ.

Each listed course is a roster snapshot. Missing swimmers become inactive; their historical data remains. Reintroducing the same swimmer ID reactivates the same enrollment. Courses and dates omitted from a package remain on the device. Re-importing updates course display metadata and current enrollment levels; it never overwrites attempts or attendance. Use a new course ID for a new enrollment period.

Names and IDs are bounded nonempty strings. Times use `HH:MM`; dates use `YYYY-MM-DD`. Class files are limited to 10 MB in the UI, 1–1000 courses, up to 500 swimmers per course, and 1–366 dates per course. Whole-package validation precedes an atomic transaction. Empty rosters are valid. Swimmer level defaults to course level, except private swimmers may remain unassigned when no individual level is provided. Unassigned private swimmers remain in rosters and attendance but are excluded from skill assessment until a later import supplies a level. Unknown levels import for attendance but show Missing curriculum for assessment.

No phone numbers, email addresses, or authentication credentials are needed in the device package. Local roster identity and dates are authoritative for the POC; there is no concurrent server reconciliation.

## Temporary sister-app adapter

Device Exports can host instructor-specific snapshots for Rec Tablet. The backend keeps each package in memory while the host page sends heartbeats. A six digit code retrieves only its instructor package; the tablet imports it into that instructor's saved profile and activates it. Codes expire after 60 seconds without a heartbeat. Hosts can end a share at any time; updates require starting a new share.

DeckSupervisor's `ClassRoster` supplies `serviceName`, `location`, and `students` with names, levels, and waitlist flags. Its shape lacks durable swimmer IDs and exact dated lesson occurrences. Annotate a roster export with course/swimmer `sourceId`, course `level`, `startTime24`, and explicit `lessonDates`, as shown in `examples/sister-roster.json`. Preserve those assigned IDs in future exports.

```bash
./dist/native/rec-tablet adapt-rosters --dataset-id demo-autumn-2026 --instructor "Alex Instructor" examples/sister-roster.json /tmp/classes-adapted.json
```

The adapter excludes waitlisted swimmers and contact fields. It does not parse ambiguous display schedule strings or automatically make IDs. Its output passes through the same import validation as any hand-authored package. No modifications to DeckSupervisor are required for this temporary path.

The sister app now provides **Device Exports** (`/device-exports`). Select and load a session, choose an instructor, review their class dates and swimmer levels, then download a package for this importer. It uses the existing loaded data and saved assignment/level APIs; no new export endpoint is needed. The standalone adapter remains available for annotated raw rosters.

The export page persists UUIDs in a browser registry and provides an ID backup/restore flow. Save that backup and restore it before exporting from another browser. Each session has one dataset ID shared by its instructor packages. A different session currently needs a separate device database. Swimmer IDs are retained per source course using an exact source signature, not the sister app's generated UI row IDs. Source identity changes require review; the registry is a POC substitute for upstream registration IDs. Reviewed lesson dates are retained in the backup. Bound packages use canonical identities and separate upload/read capabilities for result synchronization.

## Export snapshot v1

Exports have `kind: "rec-tablet-results"`, `schemaVersion: 1`, `databaseVersion: 1`, `exportedAt`, and a `tables` object containing:

- Device metadata and all versioned curriculum bodies.
- Courses, swimmers, enrollments (including inactive ones), and dated lessons.
- Attendance, attempts, submitted subskill results, persistent drafts, prior submitted revisions, and timed heat lap/time results when timed benchmarks have been recorded.

Rows retain device and source IDs. Curriculum `body` and draft/revision `answers` columns are JSON strings, matching their SQLite representation. Submitted attempts have a non-null `submitted_at`; an attempt counts toward successful progress only when every subskill is successful. Incomplete attempts saved from the checklist are retained with `success = 0` so Feedback can use them later. Draft edits coexist with the previous submitted result until saved. Revision rows capture the prior result before each correction.

The database snapshot is read in one transaction, serialized to a temporary file, flushed, and atomically renamed. A failed export cannot replace a previous export with partial content. Export never deletes data. Results snapshots are not accepted by the class importer; snapshot restore is not implemented. Bound results synchronize separately through the durable outbox.

## Curriculum extraction review

Always use front-page marking columns for skill names and printed numbers, then the back page for subskills. See the [attendance template skill audit](skill-audit.md) for all 353 skills, their back-page requirements, compact titles, and source discrepancies.

The extractor selects the matching stroke, position, entry, or Water Smart group and retains shared requirements on relevant columns. Each skill stores its back-page source ID, heading, and lines. A back-page requirement without a corresponding front-page column is preserved in `unmappedSubskills` and identified in the audit, rather than silently assigned to another skill.

Printed letter suffixes are retained. Splash9 repeats number 9 on its three stroke columns, which remain separate skills with stable internal IDs. TeenAdult3's eggbeater/scissor OR skill remains one front-page skill. SplashPrivate is a level reference, not an independent curriculum. SkillMarking.html is a dynamic sheet with no curriculum.

The bundled catalog is generated directly by `extract-curriculum`; no manual splitting step is needed. Tests compare the complete generated catalog against the current shared template directory, verify component filtering and preservation of source requirements, and measure all compact labels against the existing header width. These local templates are the authority for this audit; the audit does not certify them against newer external curriculum standards.
