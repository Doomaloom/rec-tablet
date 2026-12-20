# Odin rewrite ledger

Use Python 3.9+ with SQLite. From the repository root run the following.

```sh
scripts/rewrite-tracker init
scripts/rewrite-tracker list
scripts/rewrite-tracker export > dist/rewrite/status.md
python3 rewrite/test_tracker.py
```

The ignored database at `dist/rewrite/tracker.sqlite3` is shared by agents in this checkout. Pass `--db PATH` before the command for another location. Resume with `list` and regenerate the Markdown report to inspect review history and pending findings. Back up the database before cleaning dist. Markdown is a snapshot. Use SQLite's backup command for a live backup.

[components.tsv](components.tsv) lists source responsibilities, exclusive target paths and space-separated prerequisites in dependency order. A dash means none. Child directories belong to their own rows. Only the large layout of next is in scope. The legacy UI, compact layout, display switching and saved-profile picker are excluded. Append new rows and rerun init to seed additions. Init updates dependencies only for planned items and preserves event history. Other changes require an explicit migration.

## Recording work

Every event requires agent, model, reasoning level, revision and a note. Set the four environment variables below to actual values or use matching flags such as `--agent`. Refresh them on every handoff or revision change. Use a unique snapshot identifier for uncommitted changes. Keep student data, credentials and raw logs out of the ledger.

```sh
export REWRITE_AGENT="$agent" REWRITE_MODEL="$model" REWRITE_REASONING="$effort"
export REWRITE_REVISION="$(git rev-parse HEAD)"
scripts/rewrite-tracker move tracker ready --note 'Scope agreed'
scripts/rewrite-tracker move tracker implementing --note 'Claimed tracker and tests'
scripts/rewrite-tracker note tracker --note 'Next step is testing dependencies'
```

Move through planned → ready → implementing → reviewing → adjudicating → fixing → verifying → integrated → complete. The implementing agent owns the path. Ready requires prerequisites in reviewing or later. Integration requires completed dependencies. Writes serialize in SQLite. A conflicting claim fails.

A reviewer distinct from the owner signs off by moving the component to adjudicating, even with zero findings. Only non-owners can submit findings. An adjudicator distinct from the owner and all reviewers decides findings and moves the component out of adjudicating. These checks rely on consistent self-reported agent IDs.

During reviewing, record each finding and keep the printed event number. During adjudicating, decide each finding with a rationale. Reject false positives. Resolve accepted findings during fixing. The following examples assume the finding number is 12.

```sh
scripts/rewrite-tracker finding tracker 'Duplicate claim' --severity high --evidence 'claim test' --note 'Two owners observed'
scripts/rewrite-tracker decide tracker 12 accept --note 'Reproduced with concurrent claims'
scripts/rewrite-tracker resolve tracker 12 --note 'Serialized the transition'
scripts/rewrite-tracker check tracker test pass --note 'python3 rewrite/test_tracker.py'
```

Skip fixing when no accepted findings remain. From fixing, return to reviewing for another pass or proceed to verifying. From verifying or integrated, return to fixing on failure. Rerun checks after entering verifying. Integration and completion require a passing test and no latest failed check on the recorded revision. Record the aggregate suite outcome for each kind, test or benchmark, with pass or fail and a command, measurements and evidence path in the note. Independent audit owners should record benchmark results and hardware details. Completion is terminal.

## Reading the completed rewrite

[status.md](status.md) records the work and decisions made in the original checkout. Initializing an empty database starts a new plan. It does not restore the snapshot. The source column refers to the Go tree at `a202064`. Paths in the manifest describe the original division of work. The assessment components now share a single package, with one file per component under `odin/features/assessment/`. The capture script retired with Go. See [reference.md](reference.md) for the retained fixtures. The six audit rows refer to areas of investigation. Their evidence is in the [performance notes](performance.md), integration runner and repository tests. Completion of the device review covers build and deployment readiness. Physical device validation remains pending.
