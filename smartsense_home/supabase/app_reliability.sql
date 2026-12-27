-- App reliability fixes for an existing My Home project.
-- Safe to run on the live database. Does not drop home data.

drop policy if exists door_log_select on public.door_log;
create policy door_log_select on public.door_log for select to authenticated
  using (public.is_active_member(home_id));

grant select on public.door_log to authenticated;
alter table public.door_log replica identity full;

do $$
begin
  alter publication supabase_realtime add table public.door_log;
exception when duplicate_object then null;
end;
$$;
