-- Gaffer · migration 0007 — live matches (Session 5b)
-- Run after 0006. The live tick engine runs entirely in Postgres:
--   start_live_match(match)     -> pending -> live, snapshots strengths
--   advance_live_minute(match)  -> one game-minute per call (server-gated
--                                  to real time: 1 minute per second)
-- Outcomes are deterministic per (match, minute) via md5-seeded rolls.
-- Clients only render match_events; they cannot influence outcomes.

alter table public.matches drop constraint if exists matches_status_check;
alter table public.matches add constraint matches_status_check
  check (status in ('pending', 'live', 'played', 'bye'));

alter table public.matches
  add column if not exists started_at timestamptz,
  add column if not exists clock_minute int not null default 0,
  add column if not exists live_strengths jsonb;

create table if not exists public.match_events (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  room_id uuid not null references public.rooms (id) on delete cascade,
  minute int not null,
  type text not null check (type in ('goal', 'save', 'miss', 'yellow_card', 'red_card', 'pen_scored', 'pen_missed')),
  team_user_id uuid,
  player_id text,
  assist_id text,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists match_events_match_idx
  on public.match_events (match_id, minute);

alter table public.match_events enable row level security;

drop policy if exists match_events_select_own_room on public.match_events;
create policy match_events_select_own_room on public.match_events
  for select to authenticated
  using (public.is_room_member(room_id));

do $$
begin
  alter publication supabase_realtime add table public.match_events;
exception when duplicate_object then null;
end $$;

-- Deterministic roll in [0,1) for (match, minute, stream).
create or replace function public._rng01(p_match uuid, p_minute int, p_stream text)
returns double precision
language sql
immutable
as $$
  select ((hashtext(md5(p_match::text || ':' || p_minute || ':' || p_stream)) & 2147483647)::double precision
          / 2147483647.0);
$$;

create or replace function public._formation_links(p_formation text)
returns table(a text, b text)
language plpgsql
immutable
as $$
begin
  if p_formation = '442' then
    return query values
      ('GK','LCB'),('GK','RCB'),('LB','LCB'),('LCB','RCB'),('RCB','RB'),
      ('LB','LM'),('LCB','LCM'),('RCB','RCM'),('RB','RM'),
      ('LM','LCM'),('LCM','RCM'),('RCM','RM'),('LM','LST'),('LCM','LST'),
      ('RCM','RST'),('RM','RST'),('LST','RST');
  elsif p_formation = '352' then
    return query values
      ('GK','LCB'),('GK','CCB'),('GK','RCB'),('LCB','CCB'),('CCB','RCB'),
      ('LCB','LWB'),('LCB','LCM'),('CCB','DM'),('RCB','RWB'),('RCB','RCM'),
      ('LWB','LCM'),('DM','LCM'),('DM','RCM'),('LCM','RCM'),('RCM','RWB'),
      ('LCM','LST'),('RCM','RST'),('LST','RST');
  else
    return query values
      ('GK','LCB'),('GK','RCB'),('LB','LCB'),('LCB','RCB'),('RCB','RB'),
      ('LB','LCM'),('LCB','DM'),('RCB','DM'),('RB','RCM'),
      ('DM','LCM'),('DM','RCM'),('LCM','LW'),('LW','ST'),('ST','RW'),
      ('RCM','RW');
  end if;
end;
$$;

create or replace function public._match_xi(p_room_id uuid, p_user_id uuid)
returns table(slot_id text, player_id text)
language plpgsql
stable
as $$
declare
  v_xi jsonb;
  v_formation text;
begin
  select formation_id into v_formation from public.rooms where id = p_room_id;
  select xi_selection into v_xi
  from public.room_members
  where room_id = p_room_id and user_id = p_user_id;

  if v_xi is not null and jsonb_typeof(v_xi) = 'object' then
    return query select key, value from jsonb_each_text(v_xi);
  else
    return query
      select p.slot_id, p.player_id
      from public.picks p
      where p.room_id = p_room_id and p.user_id = p_user_id
        and p.slot_id = any(public._formation_slots(v_formation));
  end if;
end;
$$;

create or replace function public._manager_bonus_for(p_room_id uuid, p_user_id uuid)
returns int
language plpgsql
stable
as $$
declare
  v_manager_id text;
  v_nation text;
  v_main text;
  v_former text[];
  v_leagues text[];
  v_main_pool int := 0;
  v_mid_pool int := 0;
  v_nat_pool int := 0;
  r record;
  v_league text;
  v_club_id text;
  v_p_nation text;
begin
  select manager_id into v_manager_id
  from public.room_members
  where room_id = p_room_id and user_id = p_user_id;
  if v_manager_id is null then return 0; end if;

  case v_manager_id
    when 'pep' then v_nation := 'Spain'; v_main := 'mci'; v_former := array['bar','bay']; v_leagues := array['Premier League','La Liga','Bundesliga'];
    when 'ancelotti' then v_nation := 'Italy'; v_main := 'rma'; v_former := array['mil']; v_leagues := array['La Liga','Serie A'];
    when 'ferguson' then v_nation := 'Scotland'; v_main := 'mun'; v_former := array[]::text[]; v_leagues := array['Premier League'];
    when 'paisley' then v_nation := 'England'; v_main := 'liv'; v_former := array[]::text[]; v_leagues := array['Premier League'];
    when 'cruyff' then v_nation := 'Netherlands'; v_main := 'bar'; v_former := array[]::text[]; v_leagues := array['La Liga'];
    when 'mourinho' then v_nation := 'Portugal'; v_main := 'int'; v_former := array['rma','mun']; v_leagues := array['Serie A','La Liga','Premier League'];
    when 'hitzfeld' then v_nation := 'Germany'; v_main := 'bay'; v_former := array[]::text[]; v_leagues := array['Bundesliga'];
    when 'capello' then v_nation := 'Italy'; v_main := 'mil'; v_former := array['rma']; v_leagues := array['Serie A','La Liga'];
    when 'sacchi' then v_nation := 'Italy'; v_main := 'mil'; v_former := array[]::text[]; v_leagues := array['Serie A'];
    when 'delbosque' then v_nation := 'Spain'; v_main := 'rma'; v_former := array[]::text[]; v_leagues := array['La Liga'];
    else return 0;
  end case;

  for r in select * from public._match_xi(p_room_id, p_user_id) loop
    select coalesce(nullif(c.league, ''), case p.club_id
      when 'bar' then 'La Liga' when 'rma' then 'La Liga'
      when 'mun' then 'Premier League' when 'mci' then 'Premier League'
      when 'liv' then 'Premier League' when 'int' then 'Serie A'
      when 'mil' then 'Serie A' when 'bay' then 'Bundesliga' else '' end),
      p.club_id, p.nation
    into v_league, v_club_id, v_p_nation
    from public.players p
    left join public.clubs c on c.id = p.club_id
    where p.id = r.player_id;

    if v_club_id = v_main then
      v_main_pool := v_main_pool + 2;
    elsif v_club_id = any(v_former) or v_league = any(v_leagues) then
      v_mid_pool := v_mid_pool + 1;
    elsif v_p_nation = v_nation then
      v_nat_pool := v_nat_pool + 1;
    end if;
  end loop;

  return least(v_main_pool, 8) + least(v_mid_pool, 4) + least(v_nat_pool, 3);
end;
$$;

create or replace function public._team_strength(p_room_id uuid, p_user_id uuid)
returns jsonb
language plpgsql
stable
as $$
declare
  v_formation text;
  v_row record;
  v_slot_ids text[] := array[]::text[];
  v_player_ids text[] := array[]::text[];
  v_i int;
  v_j int;
  v_position_score double precision;
  v_link_total double precision;
  v_chem_sum double precision := 0;
  v_chem_base int;
  v_bonus int;
  v_factor double precision;
  v_def_gk double precision := 50;
  v_def_sum double precision := 0;
  v_def_n int := 0;
  v_mid_sum double precision := 0;
  v_mid_n int := 0;
  v_atk_sum double precision := 0;
  v_atk_n int := 0;
  v_pos text;
  v_neigh text;
  v_neigh_player text;
  v_nb record;
  v_score double precision;
  v_same_league boolean;
  v_league_a text;
  v_league_b text;
begin
  select formation_id into v_formation from public.rooms where id = p_room_id;

  for v_row in select * from public._match_xi(p_room_id, p_user_id) loop
    v_slot_ids := v_slot_ids || v_row.slot_id;
    v_player_ids := v_player_ids || v_row.player_id;
  end loop;

  for v_i in 1..coalesce(array_length(v_slot_ids, 1), 0) loop
    select * into v_row from public.players where id = v_player_ids[v_i];
    v_pos := public._formation_position(v_formation, v_slot_ids[v_i]);

    v_position_score := case
      when v_row.pos = v_pos then 1.0
      when v_pos = any(v_row.alt_pos) then 0.5
      else 0.0 end;

    v_link_total := 0;
    for v_neigh in
      select a from public._formation_links(v_formation) where b = v_slot_ids[v_i]
      union all
      select b from public._formation_links(v_formation) where a = v_slot_ids[v_i]
    loop
      v_j := array_position(v_slot_ids, v_neigh);
      if v_j is null then continue; end if;
      v_neigh_player := v_player_ids[v_j];
      select * into v_nb from public.players where id = v_neigh_player;

      if v_nb.club_id = v_row.club_id then
        v_score := 1.0;
      else
        select coalesce(nullif(c.league, ''), case v_row.club_id
          when 'bar' then 'La Liga' when 'rma' then 'La Liga'
          when 'mun' then 'Premier League' when 'mci' then 'Premier League'
          when 'liv' then 'Premier League' when 'int' then 'Serie A'
          when 'mil' then 'Serie A' when 'bay' then 'Bundesliga' else '' end)
        into v_league_a
        from public.clubs c where c.id = v_row.club_id;
        select coalesce(nullif(c.league, ''), case v_nb.club_id
          when 'bar' then 'La Liga' when 'rma' then 'La Liga'
          when 'mun' then 'Premier League' when 'mci' then 'Premier League'
          when 'liv' then 'Premier League' when 'int' then 'Serie A'
          when 'mil' then 'Serie A' when 'bay' then 'Bundesliga' else '' end)
        into v_league_b
        from public.clubs c where c.id = v_nb.club_id;
        v_same_league := v_league_a <> '' and v_league_a = v_league_b;
        v_score := case
          when v_same_league and v_row.nation = v_nb.nation then 0.75
          when v_same_league or v_row.nation = v_nb.nation then 0.5
          else 0.0 end;
      end if;
      v_link_total := v_link_total + v_score;
    end loop;

    v_chem_sum := v_chem_sum + least(3.0,
      v_position_score + (v_link_total / greatest(1,
        (select count(*) from public._formation_links(v_formation)
         where a = v_slot_ids[v_i] or b = v_slot_ids[v_i])) * 2));

    if v_pos = 'GK' then
      v_def_gk := v_row.defending * 0.6 + v_row.physical * 0.25 + v_row.pace * 0.15;
    elsif v_pos in ('LB', 'CB', 'RB') then
      v_def_sum := v_def_sum + v_row.defending * 0.6 + v_row.physical * 0.25 + v_row.pace * 0.15;
      v_def_n := v_def_n + 1;
    elsif v_pos in ('CDM', 'CM') then
      v_mid_sum := v_mid_sum + v_row.passing * 0.4 + v_row.dribbling * 0.25
        + ((v_row.defending + v_row.physical) / 2.0) * 0.35;
      v_mid_n := v_mid_n + 1;
    elsif v_pos in ('LW', 'RW', 'ST') then
      v_atk_sum := v_atk_sum + v_row.shooting * 0.45 + v_row.dribbling * 0.25
        + v_row.pace * 0.15 + v_row.passing * 0.15;
      v_atk_n := v_atk_n + 1;
    end if;
  end loop;

  v_chem_base := case when coalesce(array_length(v_slot_ids, 1), 0) = 0 then 0
    else round((v_chem_sum / (array_length(v_slot_ids, 1) * 3.0)) * 100)::int end;
  v_bonus := public._manager_bonus_for(p_room_id, p_user_id);
  v_factor := 0.95 + 0.10 * (least(v_chem_base + v_bonus, 115)::double precision / 100.0);

  return jsonb_build_object(
    'atk', round(((case when v_atk_n = 0 then 50 else v_atk_sum / v_atk_n end) * v_factor)::numeric, 2),
    'mid', round(((case when v_mid_n = 0 then 50 else v_mid_sum / v_mid_n end) * v_factor)::numeric, 2),
    'def', round(((0.2 * v_def_gk + 0.8 * (case when v_def_n = 0 then 50 else v_def_sum / v_def_n end)) * v_factor)::numeric, 2),
    'chemTotal', v_chem_base + v_bonus,
    'chemBase', v_chem_base,
    'managerBonus', v_bonus
  );
end;
$$;

create or replace function public._pick_weighted(
  p_match uuid, p_minute int, p_stream text,
  p_room_id uuid, p_user_id uuid, p_mode text, p_exclude text default null
)
returns text
language plpgsql
stable
as $$
declare
  v_xi record;
  v_p record;
  v_total double precision := 0;
  v_target double precision;
  v_acc double precision := 0;
  v_w double precision;
  v_last text := null;
begin
  for v_xi in
    select * from public._match_xi(p_room_id, p_user_id)
  loop
    select * into v_p from public.players where id = v_xi.player_id;
    if v_p.id = p_exclude then continue; end if;
    v_w := case p_mode
      when 'assist' then greatest(1.0, v_p.passing * 0.6 + v_p.dribbling * 0.4)
      when 'card' then greatest(1.0, v_p.physical::double precision)
      else greatest(1.0, v_p.shooting * 0.5 + v_p.dribbling * 0.3 + v_p.pace * 0.2)
    end;
    v_total := v_total + v_w;
    v_last := v_p.id;
  end loop;
  if v_last is null then return null; end if;

  v_target := public._rng01(p_match, p_minute, p_stream) * v_total;
  for v_xi in
    select * from public._match_xi(p_room_id, p_user_id)
  loop
    select * into v_p from public.players where id = v_xi.player_id;
    if v_p.id = p_exclude then continue; end if;
    v_w := case p_mode
      when 'assist' then greatest(1.0, v_p.passing * 0.6 + v_p.dribbling * 0.4)
      when 'card' then greatest(1.0, v_p.physical::double precision)
      else greatest(1.0, v_p.shooting * 0.5 + v_p.dribbling * 0.3 + v_p.pace * 0.2)
    end;
    v_acc := v_acc + v_w;
    if v_acc >= v_target then return v_p.id; end if;
  end loop;
  return v_last;
end;
$$;

create or replace function public._finish_live_match(p_match_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_match public.matches;
  v_events jsonb;
  v_pens jsonb;
  v_ratings jsonb := '{}'::jsonb;
  v_team record;
  v_player record;
  v_goals int;
  v_assists int;
  v_rating double precision;
  v_motm text := null;
  v_best double precision := -1;
  v_result jsonb;
  v_inputs jsonb;
  v_winner uuid;
begin
  select * into v_match from public.matches where id = p_match_id;
  v_winner := v_match.winner_id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'minute', minute, 'type', type, 'teamUserId', team_user_id,
      'playerId', player_id, 'assistId', assist_id
    ) order by minute, created_at
  ), '[]'::jsonb)
  into v_events
  from public.match_events
  where match_id = p_match_id and type in ('goal', 'save', 'miss', 'yellow_card', 'red_card');

  if exists (select 1 from public.match_events where match_id = p_match_id and type in ('pen_scored', 'pen_missed')) then
    select jsonb_build_object(
      'team1', (select count(*) from public.match_events where match_id = p_match_id and type = 'pen_scored' and team_user_id = v_match.team1_user_id),
      'team2', (select count(*) from public.match_events where match_id = p_match_id and type = 'pen_scored' and team_user_id = v_match.team2_user_id),
      'kicks', coalesce(jsonb_agg(
        jsonb_build_object('teamUserId', team_user_id, 'playerId', player_id, 'scored', type = 'pen_scored')
        order by minute
      ), '[]'::jsonb)
    ) into v_pens
    from public.match_events
    where match_id = p_match_id and type in ('pen_scored', 'pen_missed');
  end if;

  for v_team in
    select v_match.team1_user_id as user_id, v_match.score1 as gf, v_match.score2 as ga
    union all
    select v_match.team2_user_id, v_match.score2, v_match.score1
  loop
    for v_player in
      select mx.slot_id, mx.player_id from public._match_xi(v_match.room_id, v_team.user_id) mx
    loop
      select count(*)::int into v_goals
      from public.match_events
      where match_id = p_match_id and type = 'goal' and player_id = v_player.player_id;
      select count(*)::int into v_assists
      from public.match_events
      where match_id = p_match_id and type = 'goal' and assist_id = v_player.player_id;

      v_rating := 6.0 + least(2.4, v_goals * 1.2) + v_assists * 0.7;
      if v_team.user_id = v_winner then v_rating := v_rating + 0.4;
      elsif v_pens is not null then v_rating := v_rating + 0.1; end if;
      if v_team.ga = 0 and public._formation_position(
          (select formation_id from public.rooms where id = v_match.room_id), v_player.slot_id)
          in ('GK', 'LB', 'CB', 'RB') then
        v_rating := v_rating + 0.8;
      end if;
      if public._formation_position(
          (select formation_id from public.rooms where id = v_match.room_id), v_player.slot_id)
          in ('GK', 'LB', 'CB', 'RB') then
        v_rating := v_rating - 0.3 * v_team.ga;
      end if;
      v_rating := least(10.0, greatest(2.0, v_rating));

      v_ratings := v_ratings || jsonb_build_object(v_player.player_id, round(v_rating::numeric, 1));
      if v_team.user_id = v_winner and v_rating > v_best then
        v_best := v_rating;
        v_motm := v_player.player_id;
      end if;
    end loop;
  end loop;

  select jsonb_build_object(
    'team1', jsonb_build_object('xi', coalesce((
      select jsonb_agg(jsonb_build_object('slotId', slot_id, 'player', jsonb_build_object('id', player_id)))
      from public._match_xi(v_match.room_id, v_match.team1_user_id)
    ), '[]'::jsonb)),
    'team2', jsonb_build_object('xi', coalesce((
      select jsonb_agg(jsonb_build_object('slotId', slot_id, 'player', jsonb_build_object('id', player_id)))
      from public._match_xi(v_match.room_id, v_match.team2_user_id)
    ), '[]'::jsonb))
  ) into v_inputs;

  v_result := jsonb_build_object(
    'engineVersion', 'sql-live-1',
    'team1', jsonb_build_object(
      'userId', v_match.team1_user_id, 'goals', v_match.score1,
      'xg', coalesce((v_match.live_strengths->'team1'->>'lambda')::double precision, 0)
    ),
    'team2', jsonb_build_object(
      'userId', v_match.team2_user_id, 'goals', v_match.score2,
      'xg', coalesce((v_match.live_strengths->'team2'->>'lambda')::double precision, 0)
    ),
    'winnerId', v_winner,
    'wentExtraTime', v_match.clock_minute > 90,
    'pens', v_pens,
    'events', v_events,
    'ratings', v_ratings,
    'motm', v_motm,
    'inputs', v_inputs
  );

  update public.matches
  set status = 'played',
      result_json = v_result,
      result_hash = encode(sha256(convert_to(v_result::text, 'UTF8')), 'hex'),
      engine_version = 'sql-live-1',
      played_at = now()
  where id = p_match_id;

  perform public.advance_tournament(v_match.room_id);
end;
$$;

create or replace function public.start_live_match(p_match_id uuid)
returns public.matches
language plpgsql
security definer
set search_path = public
as $$
declare
  v_match public.matches;
  v_s1 jsonb;
  v_s2 jsonb;
  v_lambda1 double precision;
  v_lambda2 double precision;
begin
  select * into v_match from public.matches where id = p_match_id for update;
  if not found then raise exception 'match_not_found'; end if;
  if v_match.status = 'live' then return v_match; end if;
  if v_match.status <> 'pending' then raise exception 'match_not_pending'; end if;
  if v_match.team1_user_id is null or v_match.team2_user_id is null then
    raise exception 'teams_not_decided';
  end if;
  if not public.is_room_member(v_match.room_id) then
    raise exception 'not_a_member';
  end if;

  v_s1 := public._team_strength(v_match.room_id, v_match.team1_user_id);
  v_s2 := public._team_strength(v_match.room_id, v_match.team2_user_id);
  v_lambda1 := least(4.2, greatest(0.15,
    1.35 * exp(0.045 * ((v_s1->>'atk')::double precision - (v_s2->>'def')::double precision)
             + 0.03 * ((v_s1->>'mid')::double precision - (v_s2->>'mid')::double precision))));
  v_lambda2 := least(4.2, greatest(0.15,
    1.35 * exp(0.045 * ((v_s2->>'atk')::double precision - (v_s1->>'def')::double precision)
             + 0.03 * ((v_s2->>'mid')::double precision - (v_s1->>'mid')::double precision))));

  update public.matches
  set status = 'live',
      started_at = now(),
      clock_minute = 0,
      score1 = 0,
      score2 = 0,
      live_strengths = jsonb_build_object(
        'team1', v_s1 || jsonb_build_object('lambda', round(v_lambda1::numeric, 4)),
        'team2', v_s2 || jsonb_build_object('lambda', round(v_lambda2::numeric, 4))
      )
  where id = p_match_id
  returning * into v_match;

  return v_match;
end;
$$;

create or replace function public.advance_live_minute(p_match_id uuid)
returns public.matches
language plpgsql
security definer
set search_path = public
as $$
declare
  v_match public.matches;
  v_next int;
  v_lambda1 double precision;
  v_lambda2 double precision;
  v_goal1 boolean := false;
  v_goal2 boolean := false;
  v_scorer1 text;
  v_scorer2 text;
  v_assist1 text;
  v_assist2 text;
  v_chain1 text[];
  v_chain2 text[];
  v_p_goal1 double precision;
  v_p_goal2 double precision;
  v_u double precision;
  -- pens
  v_kick_no int;
  v_pen_team uuid;
  v_taker text;
  v_scored boolean;
  v_p1 int;
  v_p2 int;
  v_t1c int;
  v_t2c int;
  v_conv double precision;
  v_shooting int;
begin
  select * into v_match from public.matches where id = p_match_id for update;
  if not found then raise exception 'match_not_found'; end if;
  if v_match.status <> 'live' then return v_match; end if;
  if not public.is_room_member(v_match.room_id) then
    raise exception 'not_a_member';
  end if;

  v_next := v_match.clock_minute + 1;

  -- Server-gated pace: 1 game-minute per real second since kickoff.
  if now() < v_match.started_at + (v_next * interval '1 second') - interval '250 milliseconds' then
    raise exception 'too_early';
  end if;

  v_lambda1 := (v_match.live_strengths->'team1'->>'lambda')::double precision;
  v_lambda2 := (v_match.live_strengths->'team2'->>'lambda')::double precision;

  if v_next <= 120 then
    ------------------------------------------------------------------
    -- Regulation (1..90) or extra time (91..120, golden goal)
    ------------------------------------------------------------------
    v_p_goal1 := 1 - exp(-v_lambda1 / 90.0);
    v_p_goal2 := 1 - exp(-v_lambda2 / 90.0);

    v_goal1 := public._rng01(p_match_id, v_next, 'goal1') < v_p_goal1;
    if v_next > 90 and v_goal1 then
      v_goal2 := false; -- golden goal: first scorer wins the minute
    else
      v_goal2 := public._rng01(p_match_id, v_next, 'goal2') < v_p_goal2;
    end if;

    if v_goal1 then
      v_scorer1 := public._pick_weighted(p_match_id, v_next, 'scorer1', v_match.room_id, v_match.team1_user_id, 'scorer');
      if public._rng01(p_match_id, v_next, 'assist1') < 0.7 then
        v_assist1 := public._pick_weighted(p_match_id, v_next, 'assist1w', v_match.room_id, v_match.team1_user_id, 'assist', v_scorer1);
      end if;
      select array_agg(player_id order by md5(player_id || v_next || 'chain')) into v_chain1
      from public._match_xi(v_match.room_id, v_match.team1_user_id) x
      where x.player_id <> v_scorer1 and coalesce(x.player_id, '') <> coalesce(v_assist1, '')
        and x.slot_id <> 'GK';
      insert into public.match_events (match_id, room_id, minute, type, team_user_id, player_id, assist_id, payload)
      values (p_match_id, v_match.room_id, v_next, 'goal', v_match.team1_user_id, v_scorer1, v_assist1,
              jsonb_build_object('chain', coalesce(to_jsonb(v_chain1), '[]'::jsonb)));
      v_match.score1 := v_match.score1 + 1;
    elsif public._rng01(p_match_id, v_next, 'shot1') < 1 - exp(-(v_lambda1 * 3.0) / 90.0) then
      v_scorer1 := public._pick_weighted(p_match_id, v_next, 'scorer1', v_match.room_id, v_match.team1_user_id, 'scorer');
      select array_agg(player_id order by md5(player_id || v_next || 'chain')) into v_chain1
      from public._match_xi(v_match.room_id, v_match.team1_user_id) x
      where x.player_id <> v_scorer1 and x.slot_id <> 'GK';
      insert into public.match_events (match_id, room_id, minute, type, team_user_id, player_id, payload)
      values (p_match_id, v_match.room_id, v_next,
              case when public._rng01(p_match_id, v_next, 'save1') < 0.62 then 'save' else 'miss' end,
              v_match.team1_user_id, v_scorer1,
              jsonb_build_object('chain', coalesce(to_jsonb(v_chain1), '[]'::jsonb)));
    end if;

    if v_goal2 then
      v_scorer2 := public._pick_weighted(p_match_id, v_next, 'scorer2', v_match.room_id, v_match.team2_user_id, 'scorer');
      if public._rng01(p_match_id, v_next, 'assist2') < 0.7 then
        v_assist2 := public._pick_weighted(p_match_id, v_next, 'assist2w', v_match.room_id, v_match.team2_user_id, 'assist', v_scorer2);
      end if;
      select array_agg(player_id order by md5(player_id || v_next || 'chain')) into v_chain2
      from public._match_xi(v_match.room_id, v_match.team2_user_id) x
      where x.player_id <> v_scorer2 and coalesce(x.player_id, '') <> coalesce(v_assist2, '')
        and x.slot_id <> 'GK';
      insert into public.match_events (match_id, room_id, minute, type, team_user_id, player_id, assist_id, payload)
      values (p_match_id, v_match.room_id, v_next, 'goal', v_match.team2_user_id, v_scorer2, v_assist2,
              jsonb_build_object('chain', coalesce(to_jsonb(v_chain2), '[]'::jsonb)));
      v_match.score2 := v_match.score2 + 1;
    elsif not (v_next > 90 and v_goal1)
      and public._rng01(p_match_id, v_next, 'shot2') < 1 - exp(-(v_lambda2 * 3.0) / 90.0) then
      v_scorer2 := public._pick_weighted(p_match_id, v_next, 'scorer2', v_match.room_id, v_match.team2_user_id, 'scorer');
      select array_agg(player_id order by md5(player_id || v_next || 'chain')) into v_chain2
      from public._match_xi(v_match.room_id, v_match.team2_user_id) x
      where x.player_id <> v_scorer2 and x.slot_id <> 'GK';
      insert into public.match_events (match_id, room_id, minute, type, team_user_id, player_id, payload)
      values (p_match_id, v_match.room_id, v_next,
              case when public._rng01(p_match_id, v_next, 'save2') < 0.62 then 'save' else 'miss' end,
              v_match.team2_user_id, v_scorer2,
              jsonb_build_object('chain', coalesce(to_jsonb(v_chain2), '[]'::jsonb)));
    end if;

    -- Cards.
    if public._rng01(p_match_id, v_next, 'card1') < 0.012 then
      insert into public.match_events (match_id, room_id, minute, type, team_user_id, player_id, payload)
      values (p_match_id, v_match.room_id, v_next,
        case when public._rng01(p_match_id, v_next, 'red1') < 0.06 then 'red_card' else 'yellow_card' end,
        v_match.team1_user_id,
        public._pick_weighted(p_match_id, v_next, 'card1w', v_match.room_id, v_match.team1_user_id, 'card'),
        '{}'::jsonb);
    end if;
    if public._rng01(p_match_id, v_next, 'card2') < 0.012 then
      insert into public.match_events (match_id, room_id, minute, type, team_user_id, player_id, payload)
      values (p_match_id, v_match.room_id, v_next,
        case when public._rng01(p_match_id, v_next, 'red2') < 0.06 then 'red_card' else 'yellow_card' end,
        v_match.team2_user_id,
        public._pick_weighted(p_match_id, v_next, 'card2w', v_match.room_id, v_match.team2_user_id, 'card'),
        '{}'::jsonb);
    end if;

    update public.matches
    set clock_minute = v_next, score1 = v_match.score1, score2 = v_match.score2
    where id = p_match_id;

    -- Finish conditions.
    if v_next = 90 and v_match.score1 <> v_match.score2 then
      update public.matches set winner_id = case when v_match.score1 > v_match.score2
        then v_match.team1_user_id else v_match.team2_user_id end where id = p_match_id;
      perform public._finish_live_match(p_match_id);
    elsif v_next > 90 and (v_goal1 or v_goal2) then
      update public.matches set winner_id = case when v_goal1
        then v_match.team1_user_id else v_match.team2_user_id end where id = p_match_id;
      perform public._finish_live_match(p_match_id);
    end if;

  else
    ------------------------------------------------------------------
    -- Penalties: clock 121.. = kick sequence
    ------------------------------------------------------------------
    v_kick_no := v_next - 120;
    v_pen_team := case when (v_kick_no % 2) = 1 then v_match.team1_user_id else v_match.team2_user_id end;

    select count(*)::int into v_t1c from public.match_events
      where match_id = p_match_id and type in ('pen_scored', 'pen_missed') and team_user_id = v_match.team1_user_id;
    select count(*)::int into v_t2c from public.match_events
      where match_id = p_match_id and type in ('pen_scored', 'pen_missed') and team_user_id = v_match.team2_user_id;

    select player_id into v_taker
    from public._match_xi(v_match.room_id, v_pen_team) x
    join public.players p on p.id = x.player_id
    order by p.shooting desc
    offset (case when v_pen_team = v_match.team1_user_id then v_t1c else v_t2c end) % 11
    limit 1;
    select shooting into v_shooting from public.players where id = v_taker;

    v_conv := least(0.9, greatest(0.55, 0.72 + (v_shooting - 75) * 0.002));
    v_scored := public._rng01(p_match_id, v_next, 'pen') < v_conv;

    insert into public.match_events (match_id, room_id, minute, type, team_user_id, player_id, payload)
    values (p_match_id, v_match.room_id, v_next,
            case when v_scored then 'pen_scored' else 'pen_missed' end,
            v_pen_team, v_taker, '{}'::jsonb);

    select count(*)::int into v_p1 from public.match_events
      where match_id = p_match_id and type = 'pen_scored' and team_user_id = v_match.team1_user_id;
    select count(*)::int into v_p2 from public.match_events
      where match_id = p_match_id and type = 'pen_scored' and team_user_id = v_match.team2_user_id;
    if v_pen_team = v_match.team1_user_id then v_t1c := v_t1c + 1; else v_t2c := v_t2c + 1; end if;

    update public.matches set clock_minute = v_next where id = p_match_id;

    if (v_t1c <= 5 and v_t2c <= 5 and (v_p1 > v_p2 + (5 - v_t2c) or v_p2 > v_p1 + (5 - v_t1c)))
       or (v_t1c = v_t2c and v_p1 <> v_p2) then
      update public.matches set winner_id = case when v_p1 > v_p2
        then v_match.team1_user_id else v_match.team2_user_id end where id = p_match_id;
      perform public._finish_live_match(p_match_id);
    end if;
  end if;

  select * into v_match from public.matches where id = p_match_id;
  return v_match;
end;
$$;

grant execute on function public.start_live_match(uuid) to authenticated;
grant execute on function public.advance_live_minute(uuid) to authenticated;
