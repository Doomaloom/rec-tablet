import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import unittest


class TrackerTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.db = Path(folder.name) / "test.sqlite3"
        self.cli("init")

    def cli(self, *args, error=None, agent=None):
        if agent is None:
            agent = {"finding": "reviewer", "decide": "judge"}.get(args[0], "test")
        script = Path(__file__).resolve().parents[1] / "scripts/rewrite-tracker"
        result = subprocess.run(
            [script, "--db", self.db, *args], capture_output=True, text=True,
            env=dict(os.environ, REWRITE_AGENT=agent, REWRITE_MODEL="local",
                     REWRITE_REASONING="default", REWRITE_REVISION="abc"))
        if error:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)
        else:
            self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def move(self, key, *states, error=None, agent=None):
        for state in states:
            default = "reviewer" if state == "adjudicating" else "judge" if state in ("fixing", "verifying") else "test"
            self.cli("move", key, state, "--note", "transition", error=error, agent=agent or default)

    def test_independence(self):
        self.move("tracker", "ready", "implementing", "reviewing")
        self.move("tracker", "adjudicating", agent="test", error="independent reviewer")
        finding = ("finding", "tracker", "issue", "--severity", "low", "--evidence", "test", "--note", "review")
        self.cli(*finding, agent="test", error="independent reviewer")
        fid = self.cli(*finding, agent="second reviewer")
        self.move("tracker", "adjudicating")
        for actor in ("test", "reviewer", "second reviewer"):
            self.cli("decide", "tracker", fid, "reject", "--note", "invalid",
                     agent=actor, error="independent adjudicator")
            for state in ("fixing", "verifying"):
                self.move("tracker", state, agent=actor, error="independent adjudicator")

    def test_zero_findings(self):
        self.move("tracker", "ready", "implementing", "reviewing", "adjudicating")
        self.move("tracker", "verifying", agent="reviewer", error="independent adjudicator")
        self.move("tracker", "verifying")

    def test_seed_migration(self):
        self.cli("note", "login", "--note", "retained")
        query = "SELECT deps FROM component WHERE id='login'"
        with sqlite3.connect(self.db) as db:
            seeded = db.execute(query).fetchone()[0]
            self.assertNotEqual(seeded, "navigation")
            db.execute("UPDATE component SET deps='navigation' WHERE id='login'")
        self.cli("init")
        with sqlite3.connect(self.db) as db:
            self.assertEqual(db.execute(query).fetchone()[0], seeded)
        self.assertIn("retained", self.cli("export"))
        self.move("tracker", "ready")
        with sqlite3.connect(self.db) as db:
            db.execute("UPDATE component SET deps='reference' WHERE id='tracker'")
        self.cli("init", error="migrate existing ledger")

    def test_review(self):
        key = "tracker"
        self.move(key, "ready", "implementing", "reviewing")
        fid = self.cli("finding", key, "issue", "--severity", "high",
                       "--evidence", "line 2", "--note", "review")
        self.move(key, "adjudicating")
        self.move(key, "verifying", error="decide finding")
        self.cli("decide", key, fid, "accept", "--note", "reproduced")
        self.move(key, "fixing")
        self.move(key, "verifying", error="resolve finding")
        self.cli("resolve", key, fid, "--note", "patched")
        self.move(key, "verifying")
        self.cli("check", key, "test", "pass", "--revision", "old", "--note", "stale")
        self.move(key, "integrated", error="passing tests")
        self.cli("check", key, "test", "pass", "--note", "suite")
        self.cli("check", key, "benchmark", "pass", "--note", "4 ms")
        self.move(key, "integrated", "complete")
        self.cli("init")
        report = self.cli("export")
        for text in ("patched", "reproduced", "4 ms", "tracker | complete | test"):
            self.assertIn(text, report)

    def test_dependencies(self):
        self.move("probe", "ready", error="waiting for toolchain")
        self.move("toolchain", "ready", "implementing", "reviewing")
        self.move("probe", "ready", "implementing", "reviewing", "adjudicating", "verifying")
        self.cli("check", "probe", "test", "pass", "--note", "suite")
        self.move("probe", "integrated", error="waiting for toolchain")


if __name__ == "__main__":
    unittest.main()
