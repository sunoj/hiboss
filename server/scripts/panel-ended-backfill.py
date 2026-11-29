"""Replay the ended-panel migration against target and non-target boss preferences.
Check persisted JSON, CAS versions and the number of rows SQLite writes."""
import json
import sqlite3
from pathlib import Path

db = sqlite3.connect(":memory:")
db.executescript("""
CREATE TABLE panels (panel_id TEXT PRIMARY KEY, target_boss_id TEXT, metadata_version INTEGER,
                     lifecycle_json TEXT);
CREATE TABLE panel_preferences (panel_id TEXT, boss_id TEXT, preference_version INTEGER,
                                value_json TEXT, PRIMARY KEY (panel_id, boss_id));
""")
for state, metadata in (("completed", 9), ("failed", 8), ("cancelled", 7), ("running", 6)):
    db.execute("INSERT INTO panels VALUES (?, 'target', ?, ?)",
               (state, metadata, json.dumps({"taskState": state})))

pinned = dict(preferenceVersion=4, placement="pinned", seenTerminalVersion=8, extra={"order": 2})
current = dict(preferenceVersion=3, placement="automatic",
               seenTerminalVersion=7, acknowledgedTerminalVersion=7)
seeds = [("failed", "target", pinned), ("cancelled", "target", current), ("completed", "other", pinned)]
for panel, boss, pref in seeds:
    db.execute("INSERT INTO panel_preferences VALUES (?, ?, ?, ?)",
               (panel, boss, pref["preferenceVersion"], json.dumps(pref)))


def rows() -> list[tuple[str, str, int, str]]:
    return db.execute("SELECT * FROM panel_preferences ORDER BY panel_id, boss_id").fetchall()


migration = (Path(__file__).resolve().parents[1] / "migrations/0074_panel_ended_backfill.sql").read_text()
before = db.total_changes
db.executescript(migration)
assert db.total_changes - before == 2
first = rows()
assert [(p, b, v, json.loads(j)) for p, b, v, j in first] == [
    ("cancelled", "target", 3, current),
    ("completed", "other", 4, pinned),
    ("completed", "target", 1, dict(preferenceVersion=1, placement="automatic",
                                    seenTerminalVersion=9, acknowledgedTerminalVersion=9)),
    ("failed", "target", 5, dict(pinned, preferenceVersion=5, acknowledgedTerminalVersion=8)),
]
before = db.total_changes
db.executescript(migration)
assert db.total_changes == before
assert rows() == first
