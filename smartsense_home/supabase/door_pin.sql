-- Add the owner door code to an existing My Home Supabase project.
-- Safe to run once on the live database. It does not drop home data.

begin;

create table if not exists public.door_access (
  home_id uuid primary key references public.homes (id) on delete cascade,
  pin_hash text not null,
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  updated_by uuid
);

alter table public.door_access enable row level security;
revoke all on public.door_access from PUBLIC, anon, authenticated;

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
      'lm35', public.sanitize_temp(sensors -> 'lm35'),
      'dht11', public.sanitize_climate(sensors -> 'dht11', true, -55),
      'bh1750', public.sanitize_light(sensors -> 'bh1750'),
      'ldr', public.sanitize_light(sensors -> 'ldr'),
      'sht31', public.sanitize_climate(sensors -> 'sht31', false, -40),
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
      'last_result', case when body -> 'door' ->> 'last_result' in ('granted', 'denied', 'locked_out', 'idle') then body -> 'door' ->> 'last_result' else null end
    )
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

revoke execute on function public.set_door_pin(uuid, text) from PUBLIC, anon, authenticated;
revoke execute on function public.door_pin_status(uuid) from PUBLIC, anon, authenticated;
revoke execute on function public.device_sync(text, jsonb) from PUBLIC, anon, authenticated;
grant execute on function public.set_door_pin(uuid, text) to authenticated;
grant execute on function public.door_pin_status(uuid) to authenticated;
grant execute on function public.device_sync(text, jsonb) to anon, authenticated;

commit;
