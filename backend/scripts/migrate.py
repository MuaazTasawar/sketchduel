"""Apply the SQL files in backend/migrations to a Postgres database, in order, each exactly once.

    cd backend
    python scripts/migrate.py --status      # what has been applied?
    python scripts/migrate.py               # apply whatever is missing

The connection string comes from the DATABASE_URL environment variable. On Supabase, use the
"Session pooler" or "Direct connection" string from the dashboard's Connect dialog.

Every file runs in its own transaction and is recorded in the private table
sketchduel_migrations.applied. The files are idempotent, so running this on a project that was
set up by pasting them into the SQL editor is safe.
"""
import argparse
import hashlib
import os
import sys
from pathlib import Path

import psycopg

MIGRATIONS_DIR = Path(__file__).resolve().parents[1] / "migrations"
LOCK_ID = 7_265_501  # any constant: stops two deploys from migrating at the same time


def checksum(path: Path) -> str:
    # Line endings differ between a Windows checkout and a Linux container; ignore them.
    return hashlib.sha256(path.read_bytes().replace(b"\r\n", b"\n")).hexdigest()


def migration_files(directory: Path = MIGRATIONS_DIR) -> list[Path]:
    return sorted(directory.glob("[0-9][0-9][0-9]_*.sql"))


def applied_migrations(connection: psycopg.Connection) -> dict[str, str]:
    connection.execute("create schema if not exists sketchduel_migrations")
    connection.execute(
        "create table if not exists sketchduel_migrations.applied ("
        " name text primary key, checksum text not null, applied_at timestamptz not null default now())"
    )
    rows = connection.execute("select name, checksum from sketchduel_migrations.applied").fetchall()
    return dict(rows)


def migrate(url: str, directory: Path = MIGRATIONS_DIR) -> list[str]:
    """Apply the missing migrations and return their names."""
    done = []
    with psycopg.connect(url, autocommit=True) as connection:
        connection.add_notice_handler(
            lambda notice: print(f"      {notice.severity}: {notice.message_primary}")
            if notice.severity == "WARNING"
            else None
        )
        connection.execute("select pg_advisory_lock(%s)", (LOCK_ID,))
        applied = applied_migrations(connection)
        for path in migration_files(directory):
            if path.name in applied:
                if applied[path.name] != checksum(path):
                    print(f"WARNING {path.name} changed after it was applied; add a new file instead")
                continue
            with connection.transaction():
                connection.execute(path.read_text(encoding="utf-8"))
                connection.execute(
                    "insert into sketchduel_migrations.applied (name, checksum) values (%s, %s)",
                    (path.name, checksum(path)),
                )
            done.append(path.name)
            print(f"applied {path.name}")
    return done


def print_status(url: str) -> None:
    with psycopg.connect(url, autocommit=True) as connection:
        applied = applied_migrations(connection)
    for path in migration_files():
        print(f"{'applied' if path.name in applied else 'PENDING'}  {path.name}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Apply the SketchDuel database migrations.")
    parser.add_argument("--status", action="store_true", help="only list the migrations")
    args = parser.parse_args()

    url = os.environ.get("DATABASE_URL")
    if not url:
        print("Set DATABASE_URL to the Postgres connection string first.", file=sys.stderr)
        return 2
    try:
        if args.status:
            print_status(url)
        elif not migrate(url):
            print("Database is up to date.")
    except psycopg.Error as error:
        print(f"Migration failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
