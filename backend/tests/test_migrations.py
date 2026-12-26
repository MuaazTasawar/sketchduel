"""The SQL functions and access rules, tested on a real Postgres.

Skipped unless TEST_DATABASE_URL points at a THROWAWAY database server, for example:

    docker run -d --name sketchduel-test-db -e POSTGRES_PASSWORD=test -p 55432:5432 postgres:17-alpine
    set TEST_DATABASE_URL=postgresql://postgres:test@localhost:55432/postgres

Every run creates its own database and drops it again.
"""
import os
import threading
import uuid

import psycopg
import pytest
from psycopg.conninfo import make_conninfo
from psycopg.rows import dict_row

from scripts.migrate import migrate, migration_files

ADMIN_URL = os.environ.get("TEST_DATABASE_URL")
pytestmark = pytest.mark.skipif(not ADMIN_URL, reason="TEST_DATABASE_URL is not set")

LIMIT = 65

# The parts of a Supabase project the migrations rely on. The default privileges are Supabase's
# permissive ones on purpose: the migrations have to lock things down by themselves.
SUPABASE_STUB = """
do $$ begin create role anon nologin;           exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin;  exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $$;
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables    to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
create schema auth;
grant usage on schema auth to anon, authenticated, service_role;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.role() returns text language sql stable as $$ select current_user::text $$;
create publication supabase_realtime;
"""


@pytest.fixture(scope="module")
def database_url():
    name = f"sketchduel_test_{uuid.uuid4().hex[:8]}"
    with psycopg.connect(ADMIN_URL, autocommit=True) as admin:
        admin.execute(f"create database {name}")
    url = make_conninfo(ADMIN_URL, dbname=name)
    try:
        with psycopg.connect(url, autocommit=True) as connection:
            connection.execute(SUPABASE_STUB)
        assert migrate(url) == [path.name for path in migration_files()]
        yield url
    finally:
        with psycopg.connect(ADMIN_URL, autocommit=True) as admin:
            admin.execute(f"drop database {name} with (force)")


@pytest.fixture
def sql(database_url):
    with psycopg.connect(database_url, autocommit=True, row_factory=dict_row) as connection:
        yield connection
        connection.execute("reset role")
        connection.execute("truncate auth.users cascade")


def add_player(sql, name):
    player = uuid.uuid4()
    sql.execute("insert into auth.users values (%s)", (player,))
    sql.execute(
        "insert into profiles (id, username, email) values (%s, %s, %s)", (player, name, f"{name}@example.com")
    )
    return player


def add_room(sql, creator, code=None):
    return sql.execute(
        "insert into game_rooms (room_code, prompt, player1_id) values (%s, 'cat', %s) returning *",
        (code or uuid.uuid4().hex[:6].upper(), creator),
    ).fetchone()


def one(sql, query, *params):
    return sql.execute(query, params).fetchone()


def submit(sql, game, player, score):
    return one(sql, "select * from submit_score(%s, %s, %s, %s)", game, player, score, LIMIT)


def look(sql, game, player):
    return one(sql, "select * from get_room_for_player(%s, %s, %s)", game, player, LIMIT)


def profile(sql, player):
    return one(sql, "select * from profiles where id = %s", player)


@pytest.fixture
def match(sql):
    """alice vs bob, just started -> (game id, alice, bob)"""
    alice, bob = add_player(sql, "alice"), add_player(sql, "bob")
    room = add_room(sql, alice)
    joined = one(sql, "select * from join_room(%s, %s)", room["room_code"], bob)
    assert joined["status"] == "active" and joined["started_at"] is not None
    return room["id"], alice, bob


def expire(sql, game, seconds=120):
    sql.execute("update game_rooms set started_at = now() - make_interval(secs => %s) where id = %s", (seconds, game))


class TestRunner:
    def test_running_again_does_nothing(self, database_url):
        assert migrate(database_url) == []

    def test_every_file_is_idempotent(self, database_url):
        """The README tells people they may paste the files into the SQL editor again."""
        with psycopg.connect(database_url, autocommit=True) as connection:
            for _ in range(2):
                # 001 is the baseline; re-running it re-creates open policies that 002 removes again.
                for path in migration_files():
                    connection.execute(path.read_text(encoding="utf-8"))


class TestJoin:
    def test_only_one_player_can_win_the_race(self, sql, database_url):
        alice = add_player(sql, "alice")
        rivals = [add_player(sql, f"rival{i}") for i in range(8)]
        room = add_room(sql, alice)
        winners, barrier = [], threading.Barrier(len(rivals))

        def join(player):
            with psycopg.connect(database_url, autocommit=True) as connection:
                barrier.wait()
                if connection.execute("select * from join_room(%s, %s)", (room["room_code"], player)).fetchall():
                    winners.append(player)

        threads = [threading.Thread(target=join, args=(player,)) for player in rivals]
        [t.start() for t in threads]
        [t.join() for t in threads]
        assert len(winners) == 1
        assert one(sql, "select player2_id from game_rooms")["player2_id"] == winners[0]

    def test_creator_cannot_join_the_own_room(self, sql):
        alice = add_player(sql, "alice")
        room = add_room(sql, alice)
        assert one(sql, "select * from join_room(%s, %s)", room["room_code"], alice) is None


class TestScoring:
    def test_a_score_is_private_until_the_match_is_finished(self, sql, match):
        game, alice, bob = match
        assert submit(sql, game, alice, 80.0)["player1_score"] == 80.0  # alice sees her own
        assert look(sql, game, bob)["player1_score"] is None  # bob does not
        # The raw row is what Realtime and the REST API would show to bob.
        raw = one(sql, "select * from game_rooms where id = %s", game)
        assert raw["player1_score"] is None and raw["player2_score"] is None

        done = submit(sql, game, bob, 40.0)
        assert done["status"] == "finished" and done["winner_id"] == alice
        assert (done["player1_score"], done["player2_score"]) == (80.0, 40.0)
        assert one(sql, "select count(*) as n from game_scores")["n"] == 0

    def test_stats_are_counted_exactly_once(self, sql, match):
        game, alice, bob = match
        submit(sql, game, alice, 80.0)
        submit(sql, game, bob, 40.0)
        submit(sql, game, bob, 100.0)  # too late: the match is over
        look(sql, game, alice)
        a, b = profile(sql, alice), profile(sql, bob)
        assert (a["total_games"], a["total_wins"], a["best_score"]) == (1, 1, 80.0)
        assert (b["total_games"], b["total_wins"], b["best_score"]) == (1, 0, 40.0)

    def test_the_first_submission_wins(self, sql, match):
        game, alice, _ = match
        submit(sql, game, alice, 30.0)
        assert submit(sql, game, alice, 99.0)["player1_score"] == 30.0

    def test_equal_scores_are_a_draw(self, sql, match):
        game, alice, bob = match
        submit(sql, game, alice, 50.0)
        done = submit(sql, game, bob, 50.0)
        assert done["status"] == "finished" and done["winner_id"] is None
        assert profile(sql, alice)["total_wins"] == 0 and profile(sql, bob)["total_wins"] == 0

    def test_a_missing_score_counts_as_zero_after_the_deadline(self, sql, match):
        game, alice, bob = match
        submit(sql, game, bob, 10.0)
        expire(sql, game)
        done = look(sql, game, alice)
        assert done["status"] == "finished" and done["winner_id"] == bob and done["player1_score"] == 0

    def test_errors(self, sql, match):
        game, alice, _ = match
        carol = add_player(sql, "carol")
        with pytest.raises(psycopg.errors.RaiseException, match="not_a_player"):
            submit(sql, game, carol, 10.0)
        with pytest.raises(psycopg.errors.RaiseException, match="not_a_player"):
            look(sql, game, carol)
        with pytest.raises(psycopg.errors.RaiseException, match="room_not_found"):
            submit(sql, uuid.uuid4(), alice, 10.0)
        with pytest.raises(psycopg.errors.RaiseException, match="room_not_active"):
            submit(sql, add_room(sql, alice)["id"], alice, 10.0)
        with pytest.raises(psycopg.errors.CheckViolation):
            submit(sql, game, alice, 1000.0)

    def test_rematches_finishing_together_do_not_deadlock(self, sql, database_url):
        """Same two players, seats swapped in every other room, all finishing at once."""
        alice, bob = add_player(sql, "alice"), add_player(sql, "bob")
        games = []
        for i in range(12):
            first, second = (alice, bob) if i % 2 else (bob, alice)
            room = add_room(sql, first)
            one(sql, "select * from join_room(%s, %s)", room["room_code"], second)
            submit(sql, room["id"], first, 60.0)
            games.append((room["id"], second))
        errors, barrier = [], threading.Barrier(len(games))

        def finish(game, player):
            with psycopg.connect(database_url, autocommit=True) as connection:
                barrier.wait()
                try:
                    connection.execute("select submit_score(%s, %s, 20, 65)", (game, player))
                except psycopg.Error as error:
                    errors.append(error)

        threads = [threading.Thread(target=finish, args=g) for g in games]
        [t.start() for t in threads]
        [t.join() for t in threads]
        assert errors == []
        assert profile(sql, alice)["total_games"] == 12 and profile(sql, alice)["total_wins"] == 6


class TestMaintenance:
    def test_finishes_orphaned_matches_and_deletes_abandoned_rooms(self, sql, match):
        game, alice, bob = match
        submit(sql, game, alice, 25.0)
        expire(sql, game)
        old, fresh = add_room(sql, alice), add_room(sql, bob)
        sql.execute("update game_rooms set created_at = now() - interval '3 hours' where id = %s", (old["id"],))

        assert one(sql, "select * from maintain_rooms(65, 120)") == {"finished_rooms": 1, "deleted_rooms": 1}
        assert one(sql, "select status from game_rooms where id = %s", game)["status"] == "finished"
        assert profile(sql, alice)["total_wins"] == 1
        assert one(sql, "select id from game_rooms where status = 'waiting'")["id"] == fresh["id"]
        assert one(sql, "select * from maintain_rooms(65, 120)") == {"finished_rooms": 0, "deleted_rooms": 0}


class TestAccounts:
    def test_deleting_a_player_keeps_the_opponents_history(self, sql, match):
        game, alice, bob = match
        submit(sql, game, alice, 70.0)
        submit(sql, game, bob, 20.0)
        sql.execute("delete from auth.users where id = %s", (alice,))
        room = one(sql, "select * from game_rooms where id = %s", game)
        assert room["player1_id"] is None and room["winner_id"] is None and room["player2_id"] == bob
        assert (room["player1_score"], room["player2_score"]) == (70.0, 20.0)

    def test_usernames_are_unique_ignoring_case(self, sql):
        add_player(sql, "alice")
        with pytest.raises(psycopg.errors.UniqueViolation):
            add_player(sql, "ALICE")


class TestAccess:
    """What someone holding the public anon key, or a logged-in player, can do directly."""

    def become(self, sql, role, user=None):
        sql.execute("select set_config('request.jwt.claim.sub', %s, false)", (str(user or ""),))
        sql.execute(f"set role {role}")

    @pytest.mark.parametrize("role", ["anon", "authenticated"])
    @pytest.mark.parametrize(
        "statement",
        [
            "select * from game_scores",
            "select email from profiles",
            "update profiles set total_wins = 99",
            "update game_rooms set status = 'finished'",
            "insert into game_rooms (room_code, prompt) values ('AAAAAA', 'cat')",
            "delete from game_rooms",
            "select join_room('AAAAAA', gen_random_uuid())",
            "select finalize_room(gen_random_uuid(), 0)",
            "select submit_score(gen_random_uuid(), gen_random_uuid(), 100, 65)",
            "select get_room_for_player(gen_random_uuid(), gen_random_uuid(), 65)",
            "select maintain_rooms(0, 0)",
            "select * from sketchduel_migrations.applied",
        ],
    )
    def test_is_refused(self, sql, role, statement):
        self.become(sql, role)
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            sql.execute(statement)

    def test_players_see_only_their_own_rooms(self, sql, match):
        game, alice, _ = match
        carol = add_player(sql, "carol")
        self.become(sql, "authenticated", alice)
        assert [r["id"] for r in sql.execute("select id from game_rooms").fetchall()] == [game]
        sql.execute("reset role")
        self.become(sql, "authenticated", carol)
        assert sql.execute("select id from game_rooms").fetchall() == []

    def test_the_private_table_is_not_published_to_realtime(self, sql):
        rows = sql.execute("select tablename from pg_publication_tables where pubname = 'supabase_realtime'")
        assert [r["tablename"] for r in rows.fetchall()] == ["game_rooms"]
