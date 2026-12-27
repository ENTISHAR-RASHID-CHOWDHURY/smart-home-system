-- Owner-only door open/close. Guests do not use the app.
-- Safe to run on the live My Home project. Does not drop home data.

begin;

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
  analog_temp jsonb := coalesce(sensors -> 'tmp36', sensors -> 'lm35');
  reference jsonb := coalesce(sensors -> 'sht40', sensors -> 'sht31');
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
      'tmp36', public.sanitize_temp(analog_temp),
      'dht11', public.sanitize_climate(sensors -> 'dht11', true, -55),
      'bh1750', public.sanitize_light(sensors -> 'bh1750'),
      'ldr', public.sanitize_light(sensors -> 'ldr'),
      'sht40', public.sanitize_climate(reference, false, -40),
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
      'gas', case when automation ->> 'gas' in ('alarm', 'clear', 'unavailable') then automation ->> 'gas' else null end,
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
  event jsonb;
  actor uuid;
  actor_name text;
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
    for event in select value from jsonb_array_elements(p_payload -> 'door_events') limit 8
    loop
      if event ->> 'action' in ('open', 'close') then
        actor := null;
        command_id := null;
        actor_name := case event ->> 'source'
          when 'gas' then 'Gas alarm'
          when 'button' then 'Mode button'
          when 'timer' then 'Auto close'
          when 'keypad' then 'Door keypad'
          else 'Controller'
        end;
        if event ->> 'command_id' is not null then
          begin
            command_id := (event ->> 'command_id')::uuid;
            select requested_by into actor from public.commands where id = command_id and home_id = home;
            select display_name into actor_name from public.profiles where id = actor;
          exception when invalid_text_representation then
            null;
          end;
        end if;
        insert into public.door_log (home_id, device_id, action, source, actor_id, actor_name, command_id)
        values (
          home,
          device,
          event ->> 'action',
          left(coalesce(event ->> 'source', 'controller'), 40),
          actor,
          left(coalesce(actor_name, 'Controller'), 80),
          command_id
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

grant execute on function public.issue_command(uuid, text, jsonb) to authenticated;
grant execute on function public.device_sync(text, jsonb) to anon, authenticated;

commit;
