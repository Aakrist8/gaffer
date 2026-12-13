-- Gaffer 0007 slice: run 0007a -> 0007b -> 0007c -> 0007d in order.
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

