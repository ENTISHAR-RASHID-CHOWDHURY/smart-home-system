-- My Home: permission-hardened copy for a fresh Supabase project.
begin;

-- My Home backend for Supabase.
-- Run this once in the Supabase SQL editor.
-- Then turn off "Confirm email" under Authentication > Providers > Email
-- if this project should sign in immediately after registration.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text not null default '',
  display_name text not null default 'User',
  notification_prefs jsonb not null default '{"gasAlerts":true,"motionAlerts":false,"offlineAlerts":true,"automationAlerts":false}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.homes (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  info text not null default '',
  owner_id uuid not null references auth.users (id),
  device_id text,
  created_at timestamptz not null default now()
);

create table if not exists public.home_members (
  home_id uuid not null references public.homes (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  email text not null default '',
  display_name text not null default 'User',
  role text not null,
  status text not null,
  joined_at timestamptz not null default now(),
  can_control boolean not null default false,
  can_open_door boolean not null default false,
  access_until timestamptz,
  primary key (home_id, user_id)
);

create table if not exists public.devices (
  home_id uuid not null references public.homes (id) on delete cascade,
  device_id text not null,
  name text not null default 'Raspberry Pi Pico W',
  sync_url text,
  firmware text,
  wifi jsonb,
  last_seen timestamptz,
  last_reading_at timestamptz,
  last_gas_alert boolean not null default false,
  last_motion boolean not null default false,
  primary key (home_id, device_id)
);

create table if not exists public.device_secrets (
  home_id uuid not null,
  device_id text not null,
  key_hash text not null,
  created_at timestamptz not null default now(),
  primary key (home_id, device_id),
  foreign key (home_id, device_id) references public.devices (home_id, device_id) on delete cascade
);

create table if not exists public.device_state (
  home_id uuid not null,
  device_id text not null,
  received_at timestamptz not null default now(),
  payload jsonb not null,
  primary key (home_id, device_id),
  foreign key (home_id, device_id) references public.devices (home_id, device_id) on delete cascade
);

create table if not exists public.commands (
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes (id) on delete cascade,
  type text not null,
  payload jsonb not null,
  status text not null default 'pending',
  detail text,
  requested_by uuid not null references auth.users (id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);

create table if not exists public.automation_configs (
  home_id uuid primary key references public.homes (id) on delete cascade,
  version integer not null default 1,
  mode text not null default 'manual',
  temperature jsonb not null,
  light jsonb not null,
  motion jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid
);

create table if not exists public.readings (
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes (id) on delete cascade,
  device_id text not null,
  received_at timestamptz not null default now(),
  payload jsonb not null
);

create table if not exists public.rollups (
  home_id uuid not null references public.homes (id) on delete cascade,
  hour_id text not null,
  start_at timestamptz not null,
  data jsonb not null default '{}'::jsonb,
  primary key (home_id, hour_id)
);

create table if not exists public.door_access (
  home_id uuid primary key references public.homes (id) on delete cascade,
  pin_hash text not null,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  updated_by uuid
);

create table if not exists public.invitations (
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes (id) on delete cascade,
  token_hash text not null unique,
  role text not null,
  status text not null default 'pending',
  created_by uuid not null references auth.users (id),
  created_by_name text not null default 'Owner',
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  accepted_by uuid,
  can_control boolean not null default false,
  can_open_door boolean not null default false,
  access_until timestamptz
);

create table if not exists public.door_log (
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes (id) on delete cascade,
  device_id text not null,
  action text not null,
  source text not null,
  actor_id uuid,
  actor_name text,
  command_id uuid,
  created_at timestamptz not null default now()
);

create index if not exists commands_home_status_created on public.commands (home_id, status, created_at);
create index if not exists readings_home_received on public.readings (home_id, received_at);
create index if not exists rollups_home_start on public.rollups (home_id, start_at);
create index if not exists invitations_home_created on public.invitations (home_id, created_at desc);
create index if not exists home_members_user on public.home_members (user_id, status);

alter table public.profiles enable row level security;
alter table public.homes enable row level security;
alter table public.home_members enable row level security;
alter table public.devices enable row level security;
alter table public.device_secrets enable row level security;
alter table public.device_state enable row level security;
alter table public.commands enable row level security;
alter table public.automation_configs enable row level security;
alter table public.readings enable row level security;
alter table public.rollups enable row level security;
alter table public.invitations enable row level security;
alter table public.door_access enable row level security;
alter table public.door_log enable row level security;

create or replace function public.is_active_member(p_home uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.home_members
    where home_id = p_home
      and user_id = auth.uid()
      and status = 'active'
      and (access_until is null or access_until > now())
  );
$$;

create or replace function public.member_role(p_home uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role from public.home_members
  where home_id = p_home
    and user_id = auth.uid()
    and status = 'active'
    and (access_until is null or access_until > now());
$$;

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated using (id = auth.uid());
drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists homes_select on public.homes;
create policy homes_select on public.homes for select to authenticated using (public.is_active_member(id));

drop policy if exists members_select on public.home_members;
create policy members_select on public.home_members for select to authenticated
  using (user_id = auth.uid() or public.member_role(home_id) in ('owner', 'admin'));

drop policy if exists devices_select on public.devices;
create policy devices_select on public.devices for select to authenticated using (public.is_active_member(home_id));

drop policy if exists state_select on public.device_state;
create policy state_select on public.device_state for select to authenticated using (public.is_active_member(home_id));

drop policy if exists commands_select on public.commands;
create policy commands_select on public.commands for select to authenticated using (public.is_active_member(home_id));

drop policy if exists automation_select on public.automation_configs;
create policy automation_select on public.automation_configs for select to authenticated using (public.is_active_member(home_id));

drop policy if exists readings_select on public.readings;
create policy readings_select on public.readings for select to authenticated using (public.is_active_member(home_id));

drop policy if exists rollups_select on public.rollups;
create policy rollups_select on public.rollups for select to authenticated using (public.is_active_member(home_id));

drop policy if exists invitations_select on public.invitations;
create policy invitations_select on public.invitations for select to authenticated
  using (public.member_role(home_id) in ('owner', 'admin'));

drop policy if exists door_log_select on public.door_log;
create policy door_log_select on public.door_log for select to authenticated
  using (public.is_active_member(home_id));

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  chosen text;
begin
  chosen := nullif(trim(coalesce(new.raw_user_meta_data ->> 'display_name', '')), '');
  if chosen is null then
    chosen := split_part(coalesce(new.email, 'user'), '@', 1);
  end if;
  if length(chosen) < 2 then
    chosen := 'User';
  end if;
  insert into public.profiles (id, email, display_name)
  values (new.id, coalesce(new.email, ''), left(chosen, 79))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

create or replace function public.sha256_hex(value text)
returns text
language sql
immutable
set search_path = public, extensions
as $$
  select encode(digest(value, 'sha256'), 'hex');
$$;

create or replace function public.random_token(bytes integer)
returns text
language sql
volatile
set search_path = public, extensions
as $$
  select rtrim(translate(encode(gen_random_bytes(bytes), 'base64'), '+/', '-_'), '=');
$$;

create or replace function public.default_automation()
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'temperature', jsonb_build_object('enabled', true, 'onAboveC', 28, 'offBelowC', 26, 'minSwitchSeconds', 30, 'minSpeed', 40, 'maxSpeed', 100, 'speedSpanC', 4),
    'light', jsonb_build_object('enabled', true, 'targetLux', 50, 'minBrightness', 0, 'maxBrightness', 80),
    'motion', jsonb_build_object('enabled', true, 'onBrightness', 70, 'inactivitySeconds', 60)
  );
$$;

create or replace function public.require_number(value jsonb, minv double precision, maxv double precision, message text)
returns double precision
language plpgsql
immutable
as $$
declare
  number double precision;
begin
  if value is null or jsonb_typeof(value) <> 'number' then
    raise exception '%', message;
  end if;
  number := (value #>> '{}')::double precision;
  if number < minv or number > maxv then
    raise exception '%', message;
  end if;
  return number;
end;
$$;

create or replace function public.require_integer(value jsonb, minv integer, maxv integer, message text)
returns integer
language plpgsql
immutable
as $$
declare
  number double precision;
begin
  number := public.require_number(value, minv, maxv, message);
  if number <> trunc(number) then
    raise exception '%', message;
  end if;
  return number::integer;
end;
$$;

create or replace function public.json_number(src jsonb, key text, minv double precision, maxv double precision)
returns double precision
language plpgsql
immutable
as $$
declare
  number double precision;
begin
  if src is null or jsonb_typeof(src -> key) <> 'number' then
    return null;
  end if;
  number := (src ->> key)::double precision;
  if number < minv or number > maxv then
    return null;
  end if;
  return number;
end;
$$;

create or replace function public.clean_status(value text)
returns text
language sql
immutable
as $$
  select case
    when value in ('online', 'offline', 'error', 'not_installed', 'uncalibrated', 'unknown') then value
    else 'unknown'
  end;
$$;

create or replace function public.sanitize_temp(src jsonb)
returns jsonb
language plpgsql
immutable
as $$
declare
  status text := public.clean_status(src ->> 'status');
  temperature double precision := public.json_number(src, 'temperature', -55, 125);
  raw_adc double precision := public.json_number(src, 'raw_adc', 0, 65535);
begin
  if status = 'online' and temperature is null then
    status := 'error';
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'temperature', case when status = 'online' then temperature else null end,
    'unit', 'C',
    'status', status,
    'raw_adc', case when raw_adc is null then null else round(raw_adc)::integer end
  ));
end;
$$;

create or replace function public.sanitize_climate(src jsonb, require_both boolean, temp_min double precision)
returns jsonb
language plpgsql
immutable
as $$
declare
  status text := public.clean_status(src ->> 'status');
  temperature double precision := public.json_number(src, 'temperature', temp_min, 125);
  humidity double precision := public.json_number(src, 'humidity', 0, 100);
begin
  if status = 'online' and ((require_both and (temperature is null or humidity is null)) or (not require_both and humidity is null)) then
    status := 'error';
  end if;
  return jsonb_build_object(
    'temperature', case when status = 'online' then temperature else null end,
    'humidity', case when status = 'online' then humidity else null end,
    'unit_temperature', 'C',
    'unit_humidity', '%',
    'status', status
  );
end;
$$;

create or replace function public.sanitize_light(src jsonb)
returns jsonb
language plpgsql
immutable
as $$
declare
  status text := public.clean_status(src ->> 'status');
  illuminance double precision := public.json_number(src, 'illuminance', 0, 1000000);
  raw_adc double precision := public.json_number(src, 'raw_adc', 0, 65535);
begin
  if status = 'online' and illuminance is null then
    status := 'error';
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'illuminance', case when status = 'online' then illuminance else null end,
    'unit', 'lux',
    'status', status,
    'raw_adc', case when raw_adc is null then null else round(raw_adc)::integer end
  ));
end;
$$;

create or replace function public.sanitize_fusion(src jsonb, unit text, minv double precision, maxv double precision)
returns jsonb
language plpgsql
immutable
as $$
begin
  return jsonb_build_object(
    'arithmetic_mean', public.json_number(src, 'arithmetic_mean', minv, maxv),
    'weighted_mean', public.json_number(src, 'weighted_mean', minv, maxv),
    'fused', public.json_number(src, 'fused', minv, maxv),
    'unit', unit,
    'weights', coalesce(src -> 'weights', '{}'::jsonb),
    'inputs_used', coalesce(src -> 'inputs_used', '[]'::jsonb)
  );
end;
$$;

create or replace function public.sanitize_level(src jsonb, level_key text)
returns jsonb
language plpgsql
immutable
as $$
declare
  state text := case when src ->> 'state' in ('on', 'off') then src ->> 'state' else null end;
  level double precision := public.json_number(src, level_key, 0, 100);
begin
  return jsonb_build_object(
    'state', state,
    level_key, case when level is null then null else round(level)::integer end
  );
end;
$$;

create or replace function public.sanitize_rule(src jsonb)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'enabled', case when jsonb_typeof(src -> 'enabled') = 'boolean' then src -> 'enabled' else null end,
    'active', case when jsonb_typeof(src -> 'active') = 'boolean' then src -> 'active' else null end,
    'status', case when src ->> 'status' in ('disabled', 'sensor_unavailable', 'holding', 'running') then src ->> 'status' else 'unknown' end
  );
$$;

create or replace function public.sanitize_telemetry(body jsonb)
returns jsonb
language plpgsql
immutable
as $$
declare
  sensors jsonb := coalesce(body -> 'sensors', '{}'::jsonb);
  fusion jsonb := coalesce(body -> 'fusion', '{}'::jsonb);
  appliances jsonb := coalesce(body -> 'appliances', '{}'::jsonb);
  automation jsonb := coalesce(body -> 'automation', '{}'::jsonb);
  wifi jsonb := coalesce(body -> 'wifi', '{}'::jsonb);
  rules jsonb := coalesce(automation -> 'rules', '{}'::jsonb);
  pir_status text := public.clean_status(sensors -> 'pir' ->> 'status');
  pir_motion boolean := case when jsonb_typeof(sensors -> 'pir' -> 'motion') = 'boolean' then (sensors -> 'pir' ->> 'motion')::boolean else null end;
  mq jsonb := coalesce(sensors -> 'mq2', '{}'::jsonb);
  mq_status text := public.clean_status(mq ->> 'status');
  mq_raw double precision := public.json_number(mq, 'raw_adc', 0, 65535);
  mq_ppm double precision := public.json_number(mq, 'concentration_ppm', 0, 100000);
  mq_alert boolean := case when jsonb_typeof(mq -> 'alert') = 'boolean' then (mq ->> 'alert')::boolean else null end;
  rssi double precision := public.json_number(wifi, 'rssi', -120, 0);
begin
  if pir_status = 'online' and pir_motion is null then
    pir_status := 'error';
  end if;
  if mq_status = 'online' and mq_raw is null and mq_ppm is null and mq_alert is null then
    mq_status := 'error';
  end if;
  return jsonb_build_object(
    'deviceTimestamp', case when jsonb_typeof(body -> 'timestamp') = 'string' then left(body ->> 'timestamp', 40) else null end,
    'firmware', nullif(left(trim(coalesce(body ->> 'firmware', '')), 40), ''),
    'wifi', jsonb_build_object(
      'connected', case when jsonb_typeof(wifi -> 'connected') = 'boolean' then wifi -> 'connected' else null end,
      'rssi', case when rssi is null then null else round(rssi)::integer end
    ),
    'sensors', jsonb_build_object(
      'ds18b20', public.sanitize_temp(sensors -> 'ds18b20'),
      'tmp36', public.sanitize_temp(coalesce(sensors -> 'tmp36', sensors -> 'lm35')),
      'dht11', public.sanitize_climate(sensors -> 'dht11', true, -55),
      'bh1750', public.sanitize_light(sensors -> 'bh1750'),
      'ldr', public.sanitize_light(sensors -> 'ldr'),
      'sht40', public.sanitize_climate(coalesce(sensors -> 'sht40', sensors -> 'sht31'), false, -40),
      'pir', jsonb_build_object('motion', case when pir_status = 'online' then pir_motion else null end, 'status', pir_status),
      'mq2', jsonb_build_object(
        'raw_adc', case when mq_status = 'online' and mq_raw is not null then round(mq_raw)::integer else null end,
        'concentration_ppm', case when mq_status = 'online' then mq_ppm else null end,
        'alert', case when mq_status = 'online' then mq_alert else null end,
        'status', mq_status
      )
    ),
    'fusion', jsonb_build_object(
      'temperature', public.sanitize_fusion(fusion -> 'temperature', 'C', -55, 125),
      'light', public.sanitize_fusion(fusion -> 'light', 'lux', 0, 1000000),
      'humidity', public.sanitize_fusion(fusion -> 'humidity', '%', 0, 100)
    ),
    'appliances', jsonb_build_object(
      'fan', public.sanitize_level(appliances -> 'fan', 'speed'),
      'led', public.sanitize_level(appliances -> 'led', 'brightness'),
      'buzzer', jsonb_build_object(
        'state', case when appliances -> 'buzzer' ->> 'state' in ('on', 'off') then appliances -> 'buzzer' ->> 'state' else null end
      )
    ),
    'automation', jsonb_build_object(
      'mode', case when automation ->> 'mode' in ('automatic', 'manual') then automation ->> 'mode' else null end,
      'config_version', case when jsonb_typeof(automation -> 'config_version') = 'number' then (automation ->> 'config_version')::integer else null end,
      'rules', jsonb_build_object(
        'temperature', public.sanitize_rule(rules -> 'temperature'),
        'light', public.sanitize_rule(rules -> 'light'),
        'motion', public.sanitize_rule(rules -> 'motion')
      )
    ),
    'door', jsonb_build_object(
      'keypad', case when body -> 'door' ->> 'keypad' in ('online', 'not_installed', 'error', 'unknown') then body -> 'door' ->> 'keypad' else 'unknown' end,
      'lock', case when body -> 'door' ->> 'lock' in ('locked', 'unlocked') then body -> 'door' ->> 'lock' else null end,
      'pin_set', case when jsonb_typeof(body -> 'door' -> 'pin_set') = 'boolean' then body -> 'door' -> 'pin_set' else null end,
      'pin_version', case when jsonb_typeof(body -> 'door' -> 'pin_version') = 'number' then (body -> 'door' ->> 'pin_version')::integer else null end,
      'last_result', case when body -> 'door' ->> 'last_result' in ('granted', 'denied', 'locked_out', 'idle') then body -> 'door' ->> 'last_result' else null end,
      'servo', case when body -> 'door' ->> 'servo' in ('open', 'closed') then body -> 'door' ->> 'servo' else null end,
      'opened_by', case when body -> 'door' ->> 'opened_by' in ('app', 'button', 'gas', 'keypad') then body -> 'door' ->> 'opened_by' else null end
    )
  );
end;
$$;

create or replace function public.expire_pending_commands(p_home uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.commands
  set status = 'failed',
      detail = 'The controller did not acknowledge the command before it expired.',
      resolved_at = now()
  where home_id = p_home
    and status = 'pending'
    and (
      (type in ('door_open', 'door_close') and created_at < now() - interval '10 seconds')
      or (type not in ('door_open', 'door_close') and created_at < now() - interval '90 seconds')
    );
$$;

create or replace function public.add_rollup(p_home uuid, p_hour text, p_start timestamptz, field text, value double precision)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if value is null then
    return;
  end if;
  insert into public.rollups (home_id, hour_id, start_at, data)
  values (
    p_home,
    p_hour,
    p_start,
    jsonb_build_object(field || 'Sum', value, field || 'Count', 1, 'samples', 0)
  )
  on conflict (home_id, hour_id) do update
  set data = public.rollups.data
    || jsonb_build_object(
      field || 'Sum', coalesce((public.rollups.data ->> (field || 'Sum'))::double precision, 0) + value,
      field || 'Count', coalesce((public.rollups.data ->> (field || 'Count'))::integer, 0) + 1
    );
end;
$$;

create or replace function public.write_history(p_home uuid, p_device text, telemetry jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  last_at timestamptz;
  hour_start timestamptz := date_trunc('hour', now());
  v_hour_id text := to_char(hour_start at time zone 'utc', 'YYYYMMDDHH24');
  sensors jsonb := telemetry -> 'sensors';
  fusion jsonb := telemetry -> 'fusion';
  appliances jsonb := telemetry -> 'appliances';
begin
  select last_reading_at into last_at from public.devices where home_id = p_home and device_id = p_device;
  if last_at is not null and last_at > now() - interval '1 minute' then
    return;
  end if;

  insert into public.readings (home_id, device_id, received_at, payload)
  values (p_home, p_device, now(), telemetry || jsonb_build_object('deviceId', p_device, 'receivedAt', now()));

  insert into public.rollups (home_id, hour_id, start_at, data)
  values (p_home, v_hour_id, hour_start, jsonb_build_object('samples', 1, 'start', hour_start))
  on conflict (home_id, hour_id) do update
  set data = public.rollups.data || jsonb_build_object(
    'samples', coalesce((public.rollups.data ->> 'samples')::integer, 0) + 1,
    'start', hour_start
  );

  perform public.add_rollup(p_home, v_hour_id, hour_start, 'tempFused', (fusion -> 'temperature' ->> 'fused')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'tempMean', (fusion -> 'temperature' ->> 'arithmetic_mean')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'tempWeighted', (fusion -> 'temperature' ->> 'weighted_mean')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'ds18b20', (sensors -> 'ds18b20' ->> 'temperature')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'tmp36', (sensors -> 'tmp36' ->> 'temperature')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'dhtTemp', (sensors -> 'dht11' ->> 'temperature')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'dhtHum', (sensors -> 'dht11' ->> 'humidity')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'shtHum', (sensors -> 'sht40' ->> 'humidity')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'humFused', (fusion -> 'humidity' ->> 'fused')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'bh1750', (sensors -> 'bh1750' ->> 'illuminance')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'ldr', (sensors -> 'ldr' ->> 'illuminance')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'lightFused', (fusion -> 'light' ->> 'fused')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'lightMean', (fusion -> 'light' ->> 'arithmetic_mean')::double precision);
  perform public.add_rollup(p_home, v_hour_id, hour_start, 'lightWeighted', (fusion -> 'light' ->> 'weighted_mean')::double precision);
  if sensors -> 'pir' ->> 'status' = 'online' and jsonb_typeof(sensors -> 'pir' -> 'motion') = 'boolean' then
    perform public.add_rollup(
      p_home,
      v_hour_id,
      hour_start,
      'pirMotion',
      case when (sensors -> 'pir' ->> 'motion') = 'true' then 1 else 0 end
    );
  end if;
  if sensors -> 'mq2' ->> 'status' = 'online' then
    perform public.add_rollup(p_home, v_hour_id, hour_start, 'mq2Raw', (sensors -> 'mq2' ->> 'raw_adc')::double precision);
  end if;

  if appliances -> 'fan' ->> 'state' in ('on', 'off') then
    perform public.add_rollup(p_home, v_hour_id, hour_start, 'fanSpeed', (appliances -> 'fan' ->> 'speed')::double precision);
    if appliances -> 'fan' ->> 'state' = 'on' then
      update public.rollups
      set data = data || jsonb_build_object('fanOnCount', coalesce((data ->> 'fanOnCount')::integer, 0) + 1)
      where home_id = p_home and hour_id = v_hour_id;
    end if;
  end if;
  if appliances -> 'led' ->> 'state' in ('on', 'off') then
    perform public.add_rollup(p_home, v_hour_id, hour_start, 'led', (appliances -> 'led' ->> 'brightness')::double precision);
    if appliances -> 'led' ->> 'state' = 'on' then
      update public.rollups
      set data = data || jsonb_build_object('ledOnCount', coalesce((data ->> 'ledOnCount')::integer, 0) + 1)
      where home_id = p_home and hour_id = v_hour_id;
    end if;
  end if;

  update public.devices set last_reading_at = now() where home_id = p_home and device_id = p_device;
end;
$$;

create or replace function public.create_home(p_name text, p_info text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  home uuid;
  device text;
  device_key text;
  sync text;
  owned integer;
  profile public.profiles%rowtype;
  defaults jsonb := public.default_automation();
begin
  if uid is null then
    raise exception 'Sign in required.';
  end if;
  p_name := trim(coalesce(p_name, ''));
  p_info := left(trim(coalesce(p_info, '')), 300);
  if length(p_name) < 2 or length(p_name) > 60 then
    raise exception 'Enter a home name of at least 2 characters.';
  end if;
  select count(*) into owned from public.home_members where user_id = uid and role = 'owner' and status = 'active';
  if owned >= 3 then
    raise exception 'This account already owns the maximum of 3 homes.';
  end if;
  select * into profile from public.profiles where id = uid;
  home := gen_random_uuid();
  device := 'pico_' || substr(encode(gen_random_bytes(4), 'hex'), 1, 8);
  device_key := public.random_token(24);
  sync := current_setting('app.settings.supabase_url', true);
  insert into public.homes (id, name, info, owner_id, device_id) values (home, p_name, p_info, uid, device);
  insert into public.home_members (home_id, user_id, email, display_name, role, status)
  values (home, uid, coalesce(profile.email, ''), coalesce(profile.display_name, 'User'), 'owner', 'active');
  insert into public.devices (home_id, device_id, sync_url) values (home, device, null);
  insert into public.device_secrets (home_id, device_id, key_hash) values (home, device, public.sha256_hex(device_key));
  insert into public.automation_configs (home_id, version, mode, temperature, light, motion, updated_by)
  values (home, 1, 'manual', defaults -> 'temperature', defaults -> 'light', defaults -> 'motion', uid);
  return jsonb_build_object(
    'homeId', home,
    'homeName', p_name,
    'deviceId', device,
    'deviceKey', device_key,
    'syncUrl', ''
  );
end;
$$;

create or replace function public.update_home(p_home uuid, p_name text, p_info text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(public.member_role(p_home), '') not in ('owner', 'admin') then
    raise exception 'Only an owner or admin can edit home information.';
  end if;
  p_name := trim(coalesce(p_name, ''));
  if length(p_name) < 2 or length(p_name) > 60 then
    raise exception 'Enter a home name of at least 2 characters.';
  end if;
  update public.homes set name = p_name, info = left(trim(coalesce(p_info, '')), 300) where id = p_home;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.update_automation(p_home uuid, p_config jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  mode text;
  temperature jsonb;
  light jsonb;
  motion jsonb;
  next_version integer;
  on_above double precision;
  off_below double precision;
  min_speed integer;
  max_speed integer;
  min_brightness integer;
  max_brightness integer;
begin
  if coalesce(public.member_role(p_home), '') not in ('owner', 'admin') then
    raise exception 'Only an owner or admin can change automation.';
  end if;
  mode := p_config ->> 'mode';
  if mode not in ('automatic', 'manual') then
    raise exception 'Mode must be automatic or manual.';
  end if;
  temperature := coalesce(p_config -> 'temperature', '{}'::jsonb);
  light := coalesce(p_config -> 'light', '{}'::jsonb);
  motion := coalesce(p_config -> 'motion', '{}'::jsonb);
  on_above := public.require_number(temperature -> 'onAboveC', -20, 80, 'Upper temperature threshold must be between -20 and 80 °C.');
  off_below := public.require_number(temperature -> 'offBelowC', -20, 80, 'Lower temperature threshold must be between -20 and 80 °C.');
  if on_above < off_below + 0.5 then
    raise exception 'The upper temperature threshold must be at least 0.5 °C above the lower threshold.';
  end if;
  min_speed := public.require_integer(temperature -> 'minSpeed', 0, 100, 'Minimum fan speed must be an integer from 0 to 100.');
  max_speed := public.require_integer(temperature -> 'maxSpeed', 0, 100, 'Maximum fan speed must be an integer from 0 to 100.');
  if min_speed > max_speed then
    raise exception 'Minimum fan speed cannot exceed maximum fan speed.';
  end if;
  min_brightness := public.require_integer(light -> 'minBrightness', 0, 100, 'Minimum brightness must be an integer from 0 to 100.');
  max_brightness := public.require_integer(light -> 'maxBrightness', 0, 100, 'Maximum brightness must be an integer from 0 to 100.');
  if min_brightness > max_brightness then
    raise exception 'Minimum brightness cannot exceed maximum brightness.';
  end if;
  if jsonb_typeof(temperature -> 'enabled') <> 'boolean' or jsonb_typeof(light -> 'enabled') <> 'boolean' or jsonb_typeof(motion -> 'enabled') <> 'boolean' then
    raise exception 'Each automation rule needs an enabled flag.';
  end if;
  temperature := jsonb_build_object(
    'enabled', temperature -> 'enabled',
    'onAboveC', on_above,
    'offBelowC', off_below,
    'minSwitchSeconds', public.require_integer(temperature -> 'minSwitchSeconds', 5, 600, 'Fan switch hold-off must be from 5 to 600 seconds.'),
    'minSpeed', min_speed,
    'maxSpeed', max_speed,
    'speedSpanC', public.require_number(temperature -> 'speedSpanC', 0.5, 20, 'Fan speed span must be from 0.5 to 20 °C.')
  );
  light := jsonb_build_object(
    'enabled', light -> 'enabled',
    'targetLux', public.require_number(light -> 'targetLux', 1, 100000, 'Target illumination must be from 1 to 100000 lux.'),
    'minBrightness', min_brightness,
    'maxBrightness', max_brightness
  );
  motion := jsonb_build_object(
    'enabled', motion -> 'enabled',
    'onBrightness', public.require_integer(motion -> 'onBrightness', 0, 100, 'Occupancy brightness must be an integer from 0 to 100.'),
    'inactivitySeconds', public.require_integer(motion -> 'inactivitySeconds', 5, 3600, 'Inactivity time must be from 5 to 3600 seconds.')
  );
  insert into public.automation_configs (home_id, version, mode, temperature, light, motion, updated_by)
  values (p_home, 1, mode, temperature, light, motion, auth.uid())
  on conflict (home_id) do update
  set version = public.automation_configs.version + 1,
      mode = excluded.mode,
      temperature = excluded.temperature,
      light = excluded.light,
      motion = excluded.motion,
      updated_at = now(),
      updated_by = auth.uid()
  returning version into next_version;
  return jsonb_build_object('version', next_version);
end;
$$;

create or replace function public.issue_command(p_home uuid, p_type text, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  role text := public.member_role(p_home);
  member public.home_members%rowtype;
  mode text;
  state text;
  level integer;
  cleaned jsonb;
  command_id uuid;
begin
  if role is null then
    raise exception 'Your role cannot control this home.';
  end if;
  select * into member from public.home_members
  where home_id = p_home and user_id = auth.uid() and status = 'active';

  if p_type in ('door_open', 'door_close') then
    if role is distinct from 'owner' then
      raise exception 'Only the owner can open or close the door.';
    end if;
    cleaned := '{}'::jsonb;
  else
    if role = 'guest' and coalesce(member.can_control, false) is not true then
      raise exception 'This guest cannot control appliances.';
    end if;
    if role not in ('owner', 'admin', 'member', 'guest') then
      raise exception 'Your role cannot control appliances.';
    end if;
    if p_type not in ('fan_set', 'led_set', 'buzzer_set') then
      raise exception 'Unknown appliance command.';
    end if;
    select automation_configs.mode into mode from public.automation_configs where home_id = p_home;
    if coalesce(mode, 'manual') = 'automatic' then
      raise exception 'Automatic mode is active. Switch to manual mode before sending appliance commands.';
    end if;
    state := p_payload ->> 'state';
    if p_type = 'buzzer_set' then
      if state not in ('on', 'off') then
        raise exception 'Buzzer state must be on or off.';
      end if;
      cleaned := jsonb_build_object('state', state);
    else
      if state not in ('on', 'off') then
        raise exception 'Appliance state must be on or off.';
      end if;
      level := public.require_integer(p_payload -> case when p_type = 'fan_set' then 'speed' else 'brightness' end, 0, 100, 'Level must be an integer from 0 to 100.');
      if state = 'off' and level <> 0 then
        raise exception 'Turn the appliance off with level 0.';
      end if;
      if state = 'on' and level = 0 then
        raise exception 'Turn the appliance on with a level from 1 to 100.';
      end if;
      cleaned := jsonb_build_object('state', state, case when p_type = 'fan_set' then 'speed' else 'brightness' end, level);
    end if;
  end if;

  perform public.expire_pending_commands(p_home);
  insert into public.commands (home_id, type, payload, requested_by)
  values (p_home, p_type, cleaned, auth.uid())
  returning id into command_id;
  return jsonb_build_object('commandId', command_id);
end;
$$;

create or replace function public.create_invitation(
  p_home uuid,
  p_role text,
  p_minutes integer,
  p_can_control boolean default false,
  p_can_open_door boolean default false,
  p_access_hours integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  token text;
  invite uuid;
  expires timestamptz;
  access_end timestamptz;
  home_name text;
  profile_name text;
begin
  if public.member_role(p_home) is distinct from 'owner' then
    raise exception 'Only the owner can create invitations.';
  end if;
  if p_role not in ('admin', 'member', 'guest') then
    raise exception 'Choose an admin, member, or guest role.';
  end if;
  if p_role = 'guest' then
    if p_minutes <> 10 then
      raise exception 'A guest invitation expires after 10 minutes.';
    end if;
  elsif p_minutes not in (60, 1440, 10080) then
    raise exception 'Choose an expiration of 1 hour, 24 hours, or 7 days.';
  end if;
  if p_access_hours is not null and (p_access_hours < 1 or p_access_hours > 720) then
    raise exception 'Choose an access period from 1 to 720 hours.';
  end if;
  select name into home_name from public.homes where id = p_home;
  select display_name into profile_name from public.profiles where id = auth.uid();
  token := public.random_token(32);
  expires := now() + make_interval(mins => p_minutes);
  access_end := case when p_access_hours is null then null else now() + make_interval(hours => p_access_hours) end;
  insert into public.invitations (
    home_id, token_hash, role, created_by, created_by_name, expires_at, can_control, can_open_door, access_until
  )
  values (
    p_home, public.sha256_hex(token), p_role, auth.uid(), coalesce(profile_name, 'Owner'), expires,
    case when p_role = 'guest' then coalesce(p_can_control, false) else true end,
    case when p_role = 'guest' then coalesce(p_can_open_door, false) else true end,
    case when p_role = 'guest' then access_end else null end
  )
  returning id into invite;
  return jsonb_build_object(
    'invitationId', invite,
    'token', token,
    'role', p_role,
    'homeName', coalesce(home_name, 'Smart home'),
    'expiresAt', expires,
    'qrPayload', 'smartsense://invite?t=' || token
  );
end;
$$;

create or replace function public.preview_invitation(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  invite public.invitations%rowtype;
  home_name text;
begin
  if auth.uid() is null then
    raise exception 'Sign in required.';
  end if;
  if p_token is null or length(p_token) < 20 or length(p_token) > 200 then
    raise exception 'This QR code is not a My Home invitation.';
  end if;
  select * into invite from public.invitations where token_hash = public.sha256_hex(p_token);
  if not found then
    raise exception 'This invitation is invalid.';
  end if;
  if invite.status = 'pending' and invite.expires_at <= now() then
    update public.invitations set status = 'expired' where id = invite.id;
    invite.status := 'expired';
  end if;
  if invite.status <> 'pending' then
    raise exception '%', case invite.status
      when 'expired' then 'This invitation has expired.'
      when 'revoked' then 'This invitation was revoked.'
      when 'accepted' then 'This invitation has already been used.'
      else 'This invitation is no longer valid.'
    end;
  end if;
  select name into home_name from public.homes where id = invite.home_id;
  return jsonb_build_object(
    'homeName', coalesce(home_name, 'Smart home'),
    'role', invite.role,
    'invitedBy', invite.created_by_name,
    'expiresAt', invite.expires_at,
    'status', 'pending'
  );
end;
$$;

create or replace function public.accept_invitation(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  invite public.invitations%rowtype;
  profile public.profiles%rowtype;
  existing text;
begin
  if auth.uid() is null then
    raise exception 'Sign in required.';
  end if;
  select * into invite from public.invitations where token_hash = public.sha256_hex(p_token) for update;
  if not found then
    raise exception 'This invitation is invalid.';
  end if;
  if invite.status = 'pending' and invite.expires_at <= now() then
    update public.invitations set status = 'expired' where id = invite.id;
    raise exception 'This invitation has expired.';
  end if;
  if invite.status <> 'pending' then
    raise exception 'This invitation is no longer valid.';
  end if;
  select status into existing from public.home_members where home_id = invite.home_id and user_id = auth.uid();
  if existing = 'active' then
    raise exception 'This account already has access to the home.';
  end if;
  select * into profile from public.profiles where id = auth.uid();
  update public.invitations set status = 'accepted', accepted_by = auth.uid() where id = invite.id;
  insert into public.home_members (
    home_id, user_id, email, display_name, role, status, joined_at, can_control, can_open_door, access_until
  )
  values (
    invite.home_id, auth.uid(), coalesce(profile.email, ''), coalesce(profile.display_name, 'User'),
    invite.role, 'active', now(), invite.can_control, invite.can_open_door, invite.access_until
  )
  on conflict (home_id, user_id) do update
  set role = excluded.role, status = 'active', email = excluded.email, display_name = excluded.display_name,
      joined_at = now(), can_control = excluded.can_control, can_open_door = excluded.can_open_door, access_until = excluded.access_until;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.revoke_invitation(p_home uuid, p_invitation uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.member_role(p_home) is distinct from 'owner' then
    raise exception 'Only the owner can revoke invitations.';
  end if;
  update public.invitations
  set status = 'revoked'
  where id = p_invitation and home_id = p_home and status = 'pending';
  if not found then
    raise exception 'Only a pending invitation can be revoked.';
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.update_member_role(p_home uuid, p_member uuid, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  target text;
begin
  if public.member_role(p_home) is distinct from 'owner' then
    raise exception 'Only the owner can change roles.';
  end if;
  if p_role not in ('admin', 'member', 'guest') then
    raise exception 'Choose an admin, member, or guest role.';
  end if;
  if p_member = auth.uid() then
    raise exception 'The owner role cannot be changed here.';
  end if;
  select role into target from public.home_members where home_id = p_home and user_id = p_member and status = 'active';
  if target is null then
    raise exception 'That person does not have active access.';
  end if;
  if target = 'owner' then
    raise exception 'The owner role cannot be changed here.';
  end if;
  update public.home_members set role = p_role where home_id = p_home and user_id = p_member;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.revoke_member(p_home uuid, p_member uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  actor text := public.member_role(p_home);
  target text;
begin
  if p_member = auth.uid() then
    raise exception 'You cannot revoke your own access.';
  end if;
  select role into target from public.home_members where home_id = p_home and user_id = p_member and status = 'active';
  if target is null then
    raise exception 'That person does not have active access.';
  end if;
  if target = 'owner' then
    raise exception 'Owner access cannot be revoked here.';
  end if;
  if (actor = 'owner' or (actor = 'admin' and target = 'guest')) is not true then
    raise exception 'You cannot revoke this person''s access.';
  end if;
  update public.home_members set status = 'revoked' where home_id = p_home and user_id = p_member;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.rotate_device_key(p_home uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  device text;
  device_key text;
  home_name text;
begin
  if public.member_role(p_home) is distinct from 'owner' then
    raise exception 'Only the owner can rotate the controller key.';
  end if;
  select device_id, name into device, home_name from public.homes where id = p_home;
  if device is null then
    raise exception 'This home has no controller record.';
  end if;
  device_key := public.random_token(24);
  update public.device_secrets set key_hash = public.sha256_hex(device_key), created_at = now()
  where home_id = p_home and device_id = device;
  return jsonb_build_object(
    'homeId', p_home,
    'homeName', coalesce(home_name, 'Smart home'),
    'deviceId', device,
    'deviceKey', device_key,
    'syncUrl', ''
  );
end;
$$;

create or replace function public.set_door_pin(p_home uuid, p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  next_version integer;
begin
  if public.member_role(p_home) is distinct from 'owner' then
    raise exception 'Only the owner can set the door code.';
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    raise exception 'Enter a 4-digit door code.';
  end if;
  insert into public.door_access (home_id, pin_hash, version, updated_at, updated_by)
  values (p_home, public.sha256_hex(p_pin), 1, now(), auth.uid())
  on conflict (home_id) do update
  set pin_hash = excluded.pin_hash,
      version = public.door_access.version + 1,
      updated_at = now(),
      updated_by = auth.uid()
  returning version into next_version;
  return jsonb_build_object('version', next_version, 'set', true);
end;
$$;

create or replace function public.door_pin_status(p_home uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  current_version integer;
begin
  if public.member_role(p_home) is distinct from 'owner' then
    raise exception 'Only the owner can view the door code status.';
  end if;
  select version into current_version from public.door_access where home_id = p_home;
  return jsonb_build_object(
    'set', current_version is not null,
    'version', coalesce(current_version, 0)
  );
end;
$$;

create or replace function public.device_sync(p_device_key text, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  home uuid;
  device text;
  stored_hash text;
  telemetry jsonb;
  result jsonb;
  command_id uuid;
  pending jsonb;
  config public.automation_configs%rowtype;
  door_hash text;
  door_version integer;
begin
  if p_device_key is null or length(p_device_key) < 20 or length(p_device_key) > 200 or p_payload is null then
    raise exception 'unauthorized';
  end if;
  begin
    home := nullif(p_payload ->> 'home_id', '')::uuid;
  exception when invalid_text_representation then
    raise exception 'unauthorized';
  end;
  device := left(trim(coalesce(p_payload ->> 'device_id', '')), 128);
  select key_hash into stored_hash from public.device_secrets where home_id = home and device_id = device;
  if stored_hash is null or stored_hash <> public.sha256_hex(p_device_key) then
    raise exception 'unauthorized';
  end if;

  telemetry := public.sanitize_telemetry(p_payload);
  if jsonb_typeof(p_payload -> 'command_results') = 'array' then
    for result in select value from jsonb_array_elements(p_payload -> 'command_results') limit 10
    loop
      if result ->> 'status' in ('acknowledged', 'failed') and result ->> 'command_id' is not null then
        begin
          command_id := (result ->> 'command_id')::uuid;
          update public.commands
          set status = result ->> 'status',
              detail = left(coalesce(result ->> 'detail', ''), 200),
              resolved_at = now()
          where id = command_id and home_id = home and status = 'pending';
        exception when invalid_text_representation then
          null;
        end;
      end if;
    end loop;
  end if;

  if jsonb_typeof(p_payload -> 'door_events') = 'array' then
    for result in select value from jsonb_array_elements(p_payload -> 'door_events') limit 8
    loop
      if result ->> 'action' in ('open', 'close') then
        insert into public.door_log (home_id, device_id, action, source, actor_name, command_id)
        values (
          home,
          device,
          result ->> 'action',
          left(coalesce(result ->> 'source', 'controller'), 40),
          case result ->> 'source'
            when 'gas' then 'Gas alarm'
            when 'button' then 'Mode button'
            when 'timer' then 'Auto close'
            when 'keypad' then 'Door keypad'
            else 'Controller'
          end,
          case when result ->> 'command_id' is null then null else (result ->> 'command_id')::uuid end
        );
      end if;
    end loop;
  end if;

  perform public.expire_pending_commands(home);

  insert into public.device_state (home_id, device_id, received_at, payload)
  values (home, device, now(), telemetry || jsonb_build_object('deviceId', device, 'homeId', home, 'receivedAt', now()))
  on conflict (home_id, device_id) do update
  set received_at = excluded.received_at, payload = excluded.payload;

  update public.devices
  set last_seen = now(),
      firmware = telemetry ->> 'firmware',
      wifi = telemetry -> 'wifi',
      last_gas_alert = coalesce((telemetry -> 'sensors' -> 'mq2' ->> 'status') = 'online' and (telemetry -> 'sensors' -> 'mq2' ->> 'alert') = 'true', false),
      last_motion = coalesce((telemetry -> 'sensors' -> 'pir' ->> 'status') = 'online' and (telemetry -> 'sensors' -> 'pir' ->> 'motion') = 'true', false)
  where home_id = home and device_id = device;

  perform public.write_history(home, device, telemetry);

  select * into config from public.automation_configs where home_id = home;
  select pin_hash, version into door_hash, door_version from public.door_access where home_id = home;
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'type', type, 'payload', payload) order by created_at), '[]'::jsonb)
    into pending
  from (
    select id, type, payload, created_at
    from public.commands
    where home_id = home and status = 'pending'
    order by created_at
    limit 10
  ) waiting;

  return jsonb_build_object(
    'ok', true,
    'server_time', now(),
    'automation', jsonb_build_object(
      'version', coalesce(config.version, 0),
      'mode', coalesce(config.mode, 'manual'),
      'temperature', coalesce(config.temperature, public.default_automation() -> 'temperature'),
      'light', coalesce(config.light, public.default_automation() -> 'light'),
      'motion', coalesce(config.motion, public.default_automation() -> 'motion')
    ),
    'commands', pending,
    'door', jsonb_build_object(
      'version', coalesce(door_version, 0),
      'pin_hash', door_hash
    )
  );
end;
$$;



drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles for insert to authenticated with check (id = auth.uid());

revoke all on public.door_access from PUBLIC, anon, authenticated;
grant select on public.profiles, public.homes, public.home_members, public.devices, public.device_state, public.commands, public.automation_configs, public.readings, public.rollups, public.invitations, public.door_log to authenticated;
grant insert on public.profiles to authenticated;
grant update (display_name, notification_prefs) on public.profiles to authenticated;

alter table public.home_members replica identity full;
alter table public.device_state replica identity full;
alter table public.commands replica identity full;
alter table public.automation_configs replica identity full;
alter table public.homes replica identity full;
alter table public.devices replica identity full;
alter table public.invitations replica identity full;
alter table public.profiles replica identity full;
alter table public.door_log replica identity full;

do $$
begin
  begin
    alter publication supabase_realtime add table public.home_members;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.device_state;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.commands;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.automation_configs;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.homes;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.devices;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.invitations;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.profiles;
  exception when duplicate_object then null;
  end;
  begin
    alter publication supabase_realtime add table public.door_log;
  exception when duplicate_object then null;
  end;
end;
$$;
-- Scope execution to the app roles each function actually needs.
revoke execute on function public.is_active_member(uuid) from PUBLIC, anon, authenticated;
revoke execute on function public.member_role(uuid) from PUBLIC, anon, authenticated;
revoke execute on function public.handle_new_user() from PUBLIC, anon, authenticated;
revoke execute on function public.sha256_hex(text) from PUBLIC, anon, authenticated;
revoke execute on function public.random_token(integer) from PUBLIC, anon, authenticated;
revoke execute on function public.default_automation() from PUBLIC, anon, authenticated;
revoke execute on function public.require_number(jsonb, double precision, double precision, text) from PUBLIC, anon, authenticated;
revoke execute on function public.require_integer(jsonb, integer, integer, text) from PUBLIC, anon, authenticated;
revoke execute on function public.json_number(jsonb, text, double precision, double precision) from PUBLIC, anon, authenticated;
revoke execute on function public.clean_status(text) from PUBLIC, anon, authenticated;
revoke execute on function public.sanitize_temp(jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.sanitize_climate(jsonb, boolean, double precision) from PUBLIC, anon, authenticated;
revoke execute on function public.sanitize_light(jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.sanitize_fusion(jsonb, text, double precision, double precision) from PUBLIC, anon, authenticated;
revoke execute on function public.sanitize_level(jsonb, text) from PUBLIC, anon, authenticated;
revoke execute on function public.sanitize_rule(jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.sanitize_telemetry(jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.expire_pending_commands(uuid) from PUBLIC, anon, authenticated;
revoke execute on function public.add_rollup(uuid, text, timestamptz, text, double precision) from PUBLIC, anon, authenticated;
revoke execute on function public.write_history(uuid, text, jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.create_home(text, text) from PUBLIC, anon, authenticated;
revoke execute on function public.update_home(uuid, text, text) from PUBLIC, anon, authenticated;
revoke execute on function public.update_automation(uuid, jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.issue_command(uuid, text, jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.create_invitation(uuid, text, integer, boolean, boolean, integer) from PUBLIC, anon, authenticated;
revoke execute on function public.preview_invitation(text) from PUBLIC, anon, authenticated;
revoke execute on function public.accept_invitation(text) from PUBLIC, anon, authenticated;
revoke execute on function public.revoke_invitation(uuid, uuid) from PUBLIC, anon, authenticated;
revoke execute on function public.update_member_role(uuid, uuid, text) from PUBLIC, anon, authenticated;
revoke execute on function public.revoke_member(uuid, uuid) from PUBLIC, anon, authenticated;
revoke execute on function public.rotate_device_key(uuid) from PUBLIC, anon, authenticated;
revoke execute on function public.device_sync(text, jsonb) from PUBLIC, anon, authenticated;
revoke execute on function public.set_door_pin(uuid, text) from PUBLIC, anon, authenticated;
revoke execute on function public.door_pin_status(uuid) from PUBLIC, anon, authenticated;

grant execute on function public.device_sync(text, jsonb) to anon, authenticated;
grant execute on function public.create_home(text, text) to authenticated;
grant execute on function public.update_home(uuid, text, text) to authenticated;
grant execute on function public.update_automation(uuid, jsonb) to authenticated;
grant execute on function public.issue_command(uuid, text, jsonb) to authenticated;
grant execute on function public.create_invitation(uuid, text, integer, boolean, boolean, integer) to authenticated;
grant execute on function public.preview_invitation(text) to authenticated;
grant execute on function public.accept_invitation(text) to authenticated;
grant execute on function public.revoke_invitation(uuid, uuid) to authenticated;
grant execute on function public.update_member_role(uuid, uuid, text) to authenticated;
grant execute on function public.revoke_member(uuid, uuid) to authenticated;
grant execute on function public.rotate_device_key(uuid) to authenticated;
grant execute on function public.set_door_pin(uuid, text) to authenticated;
grant execute on function public.door_pin_status(uuid) to authenticated;
grant execute on function public.is_active_member(uuid), public.member_role(uuid) to authenticated;
grant select on public.door_log to authenticated;
-- Run supabase/gap_fill.sql on an existing project to add guest permission
-- arguments, device_commands, and the full door-log actor lookup.

commit;
