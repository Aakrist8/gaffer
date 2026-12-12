-- Gaffer · patch 0005c — fix bench slot position pattern
-- Run once in the SQL editor. BENCH slots are 'BENCH1-ST' (digit before
-- the dash), so the LIKE pattern must be 'BENCH%-%'.

create or replace function public._formation_position(p_formation text, p_slot text)
returns text
language sql
immutable
as $$
  select case
    when p_slot like 'BENCH%-%' then split_part(p_slot, '-', 2)
    else case p_formation
      when '433' then case p_slot
        when 'GK' then 'GK' when 'LB' then 'LB' when 'LCB' then 'CB'
        when 'RCB' then 'CB' when 'RB' then 'RB' when 'DM' then 'CDM'
        when 'LCM' then 'CM' when 'RCM' then 'CM' when 'LW' then 'LW'
        when 'ST' then 'ST' when 'RW' then 'RW' end
      when '442' then case p_slot
        when 'GK' then 'GK' when 'LB' then 'LB' when 'LCB' then 'CB'
        when 'RCB' then 'CB' when 'RB' then 'RB' when 'LM' then 'LW'
        when 'LCM' then 'CM' when 'RCM' then 'CM' when 'RM' then 'RW'
        when 'LST' then 'ST' when 'RST' then 'ST' end
      when '352' then case p_slot
        when 'GK' then 'GK' when 'LCB' then 'CB' when 'CCB' then 'CB'
        when 'RCB' then 'CB' when 'LWB' then 'LB' when 'DM' then 'CDM'
        when 'LCM' then 'CM' when 'RCM' then 'CM' when 'RWB' then 'RB'
        when 'LST' then 'ST' when 'RST' then 'ST' end
    end
  end;
$$;
