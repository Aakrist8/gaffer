-- Gaffer · migration 0008 — live pace: 2 seconds per game-minute
-- Run after 0007d. Wraps advance_live_minute with a slower server gate
-- so every viewer stays in sync at the relaxed broadcast pace.
-- (advance_live_minute itself keeps its 1s gate; 2s satisfies it.)

create or replace function public.advance_live_minute_slow(p_match_id uuid)
returns public.matches
language plpgsql
security definer
set search_path = public
as $$
declare
  v_match public.matches;
begin
  select * into v_match from public.matches where id = p_match_id for update;
  if not found then raise exception 'match_not_found'; end if;
  if v_match.status <> 'live' then return v_match; end if;

  if now() < v_match.started_at + (v_match.clock_minute * interval '2 seconds')
     + interval '1 second' - interval '250 milliseconds' then
    raise exception 'too_early';
  end if;

  return public.advance_live_minute(p_match_id);
end;
$$;

grant execute on function public.advance_live_minute_slow(uuid) to authenticated;
