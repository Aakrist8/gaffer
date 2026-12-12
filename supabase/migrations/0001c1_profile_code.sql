-- Gaffer 0001c slice: run c1 -> c2 -> c3 -> c4, then seed.sql
-- Run in order: 0001a -> 0001b -> 0001c -> seed.sql
-- ---------------------------------------------------------------------
-- RPC helpers
-- ---------------------------------------------------------------------
create or replace function public.ensure_profile(p_display_name text)
returns public.profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_profile public.profiles;
begin
  if v_user is null then
    raise exception 'not_signed_in';
  end if;

  insert into public.profiles (id, display_name)
  values (v_user, nullif(trim(p_display_name), ''))
  on conflict (id) do update
    set display_name = coalesce(nullif(trim(p_display_name), ''), profiles.display_name)
  returning * into v_profile;

  return v_profile;
end;
$$;

create or replace function public._new_room_code()
returns text
language plpgsql
volatile
as $$
declare
  v_chars constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_code text;
  v_ok boolean;
  v_i int;
begin
  loop
    v_code := '';
    for v_i in 1..6 loop
      v_code := v_code || substr(v_chars, 1 + floor(random() * length(v_chars))::int, 1);
    end loop;
    select not exists (select 1 from public.rooms where code = v_code) into v_ok;
    exit when v_ok;
  end loop;
  return v_code;
end;
$$;

-- ---------------------------------------------------------------------
-- RPCs: rooms lifecycle
-- ---------------------------------------------------------------------
