-- Gaffer 0007 slice: run 0007a -> 0007b -> 0007c -> 0007d in order.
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
