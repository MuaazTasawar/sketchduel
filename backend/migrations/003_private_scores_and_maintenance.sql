-- 003_private_scores_and_maintenance.sql
-- Idempotent: safe to run more than once. Run it BEFORE deploying the API version that needs it
-- (the previous API version keeps working on this schema).
--
-- Fixes:
--   * Score leak: a submitted score used to be written to game_rooms while the match was still
--     running, where the opponent could read it (Realtime payloads and the REST API both expose
--     the row to its players). Scores now wait in a private table until the match is finished.
--   * Orphaned matches: a match nobody looked at again was never finished, so its result never
--     counted. maintain_rooms() finishes those and deletes rooms nobody ever joined.
--   * Deadlock: two matches between the same two players, finishing at the same moment, could
--     lock the two profiles in opposite order. They are now always locked in the same order.
--   * Account deletion: a player with finished games could not be deleted (foreign keys).
--   * Usernames are unique regardless of upper/lower case, also under concurrent sign-ups.

-- 1) Private scores ----------------------------------------------------------------------------
create table if not exists game_scores (
  game_id      uuid not null references game_rooms(id) on delete cascade,
  player_id    uuid not null references profiles(id)   on delete cascade,
  score        double precision not null check (score >= 0 and score <= 100),
  submitted_at timestamptz not null default now(),
  primary key (game_id, player_id)
);

-- RLS without any policy, and no privileges: nothing but the functions below can read this table.
-- It is deliberately NOT added to the supabase_realtime publication.
alter table game_scores enable row level security;
revoke all on game_scores from public, anon, authenticated;

-- Matches running while this migration is applied: move their scores out of sight.
insert into game_scores (game_id, player_id, score)
select id, player1_id, player1_score from game_rooms
 where status = 'active' and player1_score is not null and player1_id is not null
union all
select id, player2_id, player2_score from game_rooms
 where status = 'active' and player2_score is not null and player2_id is not null
on conflict do nothing;

update game_rooms
   set player1_score = null, player2_score = null
 where status = 'active' and (player1_score is not null or player2_score is not null);

-- 2) Players can delete their account: finished games stay, without the player's identity --------
alter table game_rooms drop constraint if exists game_rooms_player1_id_fkey;
alter table game_rooms add constraint game_rooms_player1_id_fkey
  foreign key (player1_id) references profiles(id) on delete set null;

alter table game_rooms drop constraint if exists game_rooms_player2_id_fkey;
alter table game_rooms add constraint game_rooms_player2_id_fkey
  foreign key (player2_id) references profiles(id) on delete set null;

alter table game_rooms drop constraint if exists game_rooms_winner_id_fkey;
alter table game_rooms add constraint game_rooms_winner_id_fkey
  foreign key (winner_id) references profiles(id) on delete set null;

create index if not exists game_rooms_winner_idx  on game_rooms (winner_id);
create index if not exists game_scores_player_idx on game_scores (player_id);

-- 3) "Bob" and "bob" are the same name ----------------------------------------------------------
do $$
begin
  create unique index if not exists profiles_username_lower_key on profiles (lower(username));
exception
  when unique_violation then
    raise warning 'profiles_username_lower_key was NOT created: some usernames differ only by case. '
                  'Rename one of each pair, then run this migration again.';
end $$;

-- 4) Game functions -----------------------------------------------------------------------------

-- Finish a room if both scores are in, or if the deadline passed (missing score counts as 0).
-- Safe to call repeatedly: it is a no-op unless the room is active and finishable.
create or replace function finalize_room(p_game_id uuid, p_limit_seconds integer default 65)
returns game_rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  r  game_rooms;
  s1 double precision;
  s2 double precision;
  w  uuid;
begin
  select * into r from game_rooms where id = p_game_id for update;
  if not found then
    raise exception 'room_not_found';
  end if;

  if r.status <> 'active' then
    return r;
  end if;

  select score into s1 from game_scores where game_id = r.id and player_id = r.player1_id;
  select score into s2 from game_scores where game_id = r.id and player_id = r.player2_id;

  if not (
       (s1 is not null and s2 is not null)
    or (r.started_at is not null and now() >= r.started_at + make_interval(secs => p_limit_seconds))
  ) then
    return r;
  end if;

  s1 := coalesce(s1, 0);
  s2 := coalesce(s2, 0);

  if s1 > s2 then
    w := r.player1_id;
  elsif s2 > s1 then
    w := r.player2_id;
  else
    w := null;  -- draw
  end if;

  update game_rooms
     set player1_score = s1,
         player2_score = s2,
         winner_id     = w,
         status        = 'finished',
         finished_at   = now()
   where id = r.id
  returning * into r;

  -- Always lock the two profiles in the same order, whoever is player 1. NO KEY, because the
  -- foreign keys above already hold key-share locks on them, which a plain FOR UPDATE would wait for.
  perform 1 from profiles where id in (r.player1_id, r.player2_id) order by id for no key update;

  update profiles
     set total_games = coalesce(total_games, 0) + 1,
         total_wins  = coalesce(total_wins, 0) + (case when w = id then 1 else 0 end),
         best_score  = greatest(coalesce(best_score, 0), case when id = r.player1_id then s1 else s2 end)
   where id in (r.player1_id, r.player2_id);

  delete from game_scores where game_id = r.id;  -- the scores are public now

  return r;
end;
$$;

-- The room as one of its players may see it. Finishes the match first if it is due. While the
-- match is running, the returned row contains the caller's own score and never the opponent's.
create or replace function get_room_for_player(
  p_game_id uuid,
  p_player_id uuid,
  p_limit_seconds integer default 65
)
returns game_rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  r   game_rooms;
  own double precision;
begin
  select * into r from game_rooms where id = p_game_id;
  if not found then
    raise exception 'room_not_found';
  end if;

  if r.player1_id is distinct from p_player_id and r.player2_id is distinct from p_player_id then
    raise exception 'not_a_player';
  end if;

  if r.status = 'active' then
    r := finalize_room(p_game_id, p_limit_seconds);
  end if;

  if r.status = 'active' then
    select score into own from game_scores where game_id = r.id and player_id = p_player_id;
    if r.player1_id = p_player_id then
      r.player1_score := own;
    else
      r.player2_score := own;
    end if;
  end if;

  return r;
end;
$$;

-- Record one player's score (first submission wins; resubmitting is ignored) and finish the
-- match if possible. Returns the room as the caller may see it.
create or replace function submit_score(
  p_game_id uuid,
  p_player_id uuid,
  p_score double precision,
  p_limit_seconds integer default 65
)
returns game_rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  r game_rooms;
begin
  select * into r from game_rooms where id = p_game_id for update;
  if not found then
    raise exception 'room_not_found';
  end if;

  if r.player1_id is distinct from p_player_id and r.player2_id is distinct from p_player_id then
    raise exception 'not_a_player';
  end if;

  if r.status = 'waiting' then
    raise exception 'room_not_active';
  end if;

  if r.status = 'active' then
    insert into game_scores (game_id, player_id, score)
    values (p_game_id, p_player_id, p_score)
    on conflict (game_id, player_id) do nothing;
  end if;

  return get_room_for_player(p_game_id, p_player_id, p_limit_seconds);
end;
$$;

-- Housekeeping, called periodically by the API. Several API instances may call it at once:
-- rows another call is working on are skipped.
create or replace function maintain_rooms(
  p_limit_seconds integer default 65,
  p_waiting_minutes integer default 120
)
returns table (finished_rooms integer, deleted_rooms integer)
language plpgsql
security definer
set search_path = public
as $$
declare
  room_id uuid;
begin
  finished_rooms := 0;
  for room_id in
    select id from game_rooms
     where status = 'active'
       and started_at < now() - make_interval(secs => p_limit_seconds)
     order by id
     limit 200
     for update skip locked
  loop
    perform finalize_room(room_id, p_limit_seconds);
    finished_rooms := finished_rooms + 1;
  end loop;

  delete from game_rooms
   where id in (
     select id from game_rooms
      where status = 'waiting'
        and created_at < now() - make_interval(mins => p_waiting_minutes)
      limit 1000
      for update skip locked
   );
  get diagnostics deleted_rooms = row_count;

  return next;
end;
$$;

-- 5) Only the backend (service_role) may call these ---------------------------------------------
revoke all on function finalize_room(uuid, integer)                        from public, anon, authenticated;
revoke all on function get_room_for_player(uuid, uuid, integer)            from public, anon, authenticated;
revoke all on function submit_score(uuid, uuid, double precision, integer) from public, anon, authenticated;
revoke all on function maintain_rooms(integer, integer)                    from public, anon, authenticated;

grant execute on function finalize_room(uuid, integer)                        to service_role;
grant execute on function get_room_for_player(uuid, uuid, integer)            to service_role;
grant execute on function submit_score(uuid, uuid, double precision, integer) to service_role;
grant execute on function maintain_rooms(integer, integer)                    to service_role;

-- Do not rely on a project's default privileges for the backend's own access.
grant select, insert, update, delete on profiles, game_rooms to service_role;

-- PostgREST (the Supabase REST API) caches the schema; tell it that functions were added.
notify pgrst, 'reload schema';
