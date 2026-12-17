import json
import secrets
import sqlite3
from hashlib import sha256


class WebAccess:
    def __init__(self, path, guests):
        self.db = sqlite3.connect(path, check_same_thread=False)
        with self.db:
            self.db.execute(
                "CREATE TABLE IF NOT EXISTS invites (token TEXT PRIMARY KEY, author INTEGER NOT NULL)"
            )
            self.db.execute(
                "CREATE TABLE IF NOT EXISTS sessions "
                "(digest TEXT PRIMARY KEY, storage_id TEXT NOT NULL, author INTEGER NOT NULL)"
            )
            self.db.execute(
                "CREATE TABLE IF NOT EXISTS guest_traits (storage_id TEXT PRIMARY KEY, traits TEXT NOT NULL)"
            )
            if not self.db.execute("SELECT EXISTS(SELECT 1 FROM invites UNION ALL SELECT 1 FROM sessions)").fetchone()[0]:
                self.db.executemany(
                    "INSERT INTO invites VALUES (?, ?)",
                    [(secrets.token_urlsafe(24), index == 0) for index in range(guests + 1)],
                )

    def close(self):
        self.db.close()

    def invites(self, author=False):
        return [row[0] for row in self.db.execute(
            "SELECT token FROM invites WHERE author = ? ORDER BY token", (author,)
        )]

    def can_enter(self, token):
        return self.db.execute("SELECT 1 FROM invites WHERE token = ?", (token,)).fetchone() is not None

    def enter(self, invite):
        with self.db:
            result = self.db.execute(
                "DELETE FROM invites WHERE token = ? RETURNING author", (invite,)
            ).fetchone()
            if result is None:
                return None
            token = secrets.token_urlsafe(24)
            self.db.execute(
                "INSERT INTO sessions VALUES (?, ?, ?)",
                (self.digest(token), secrets.token_urlsafe(16), result[0]),
            )
        return token

    def session(self, token):
        return self.db.execute(
            "SELECT storage_id, author FROM sessions WHERE digest = ?", (self.digest(token),)
        ).fetchone()

    def traits(self, storage_id):
        row = self.db.execute(
            "SELECT traits FROM guest_traits WHERE storage_id = ?", (storage_id,)
        ).fetchone()
        return json.loads(row[0]) if row else []

    def save_traits(self, storage_id, traits):
        with self.db:
            self.db.execute(
                "INSERT INTO guest_traits VALUES (?, ?) ON CONFLICT(storage_id) DO UPDATE SET traits = excluded.traits",
                (storage_id, json.dumps(traits, ensure_ascii=False)),
            )

    @staticmethod
    def digest(token):
        return sha256(token.encode("utf-8")).hexdigest()
