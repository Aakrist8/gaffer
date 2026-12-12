-- Gaffer · patch 0002c — fix _slot_priority column alias
-- Run once in the SQL editor. Replaces only this function.

create or replace function public._slot_priority(p_formation text)
returns text[]
language sql
immutable
as $$
  select array(
    select t.s from unnest(array[
      'GK','LCB','CCB','RCB','LB','RB','LWB','RWB','DM','LCM','RCM','LM','RM','LW','RW','ST','LST','RST'
    ]) as t(s)
    where t.s = any(public._formation_slots(p_formation))
  );
$$;
