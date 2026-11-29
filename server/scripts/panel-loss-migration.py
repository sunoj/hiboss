"""Exercise additive loss history with both legacy and settled panel data.
Runs the production migration twice against SQLite."""
import json
import sqlite3
from pathlib import Path

db = sqlite3.connect(":memory:")
db.execute("""CREATE TABLE panels (lifecycle_json TEXT, final_snapshot_json TEXT, created_at TEXT,
           agent_id TEXT, session_id TEXT)""")
db.execute("CREATE TABLE panel_operations (receipt_json TEXT)")
legacy = dict(taskState="running", expiresAt="deadline", ttlSeconds=3600, dismissAt=None, dismissalPolicy="manual")
lost = dict(legacy, taskState="lost", lostAt="yesterday", lostReason="session_ended")
for row in (legacy, lost):
    db.execute("INSERT INTO panels VALUES (?, ?, '', 'agent', 'session')", (json.dumps(row), '{"expiresAt":"deadline"}'))
receipt = '{"lifecycle":{"ttlSeconds":3600}}'
db.execute("INSERT INTO panel_operations VALUES (?)", (receipt,))
migration = (Path(__file__).resolve().parents[1] / "migrations/0074_panel_lost.sql").read_text()
db.executescript(migration)
rows = db.execute("SELECT * FROM panels ORDER BY rowid").fetchall()
assert [json.loads(row[0]) for row in rows] == [dict(legacy, lostAt=None, lostReason=None), lost]
assert all(row[1] == '{"expiresAt":"deadline"}' for row in rows)
db.executescript(migration)
assert db.execute("SELECT * FROM panels ORDER BY rowid").fetchall() == rows
assert db.execute("SELECT receipt_json FROM panel_operations").fetchone() == (receipt,)
index = db.execute("PRAGMA index_info(idx_panels_agent_session)").fetchall()
assert [column[2] for column in index] == ["agent_id", "session_id"]
