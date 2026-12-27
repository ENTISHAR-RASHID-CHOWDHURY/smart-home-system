-- Store PIR motion in hourly history. Safe to run on the live My Home project.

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
