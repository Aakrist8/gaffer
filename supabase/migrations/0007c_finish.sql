-- Gaffer 0007 slice: run 0007a -> 0007b -> 0007c -> 0007d in order.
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

