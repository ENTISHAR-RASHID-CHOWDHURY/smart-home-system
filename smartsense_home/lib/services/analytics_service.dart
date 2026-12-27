import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors/app_exception.dart';
import '../models/history_sample.dart';
import '../models/telemetry.dart';

class AnalyticsService {
  AnalyticsService(this._client);

  final SupabaseClient _client;

  Future<List<HistorySample>> load({
    required String homeId,
    required HistoryRange range,
    DateTime? now,
  }) async {
    final clock = now ?? DateTime.now();
    final start = clock.subtract(range.duration);
    try {
      if (range.hourly) {
        return await _rollups(homeId, start);
      }
      return await _readings(homeId, start);
    } on PostgrestException catch (error) {
      throw AppException(error.message.isEmpty ? 'Historical data could not be loaded.' : error.message);
    }
  }

  Future<List<HistorySample>> _readings(String homeId, DateTime start) async {
    final rows = await _client
        .from('readings')
        .select('received_at, payload')
        .eq('home_id', homeId)
        .gte('received_at', start.toUtc().toIso8601String())
        .order('received_at', ascending: false)
        .limit(2000);
    final samples = rows.map((row) {
      try {
        final payload = row['payload'] is Map ? Map<String, dynamic>.from(row['payload'] as Map) : <String, dynamic>{};
        payload['receivedAt'] = row['received_at'] ?? payload['receivedAt'];
        final telemetry = DeviceTelemetry.fromMap(payload);
        final time = telemetry.receivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return HistorySample(
          time: time,
          hourlyAverage: false,
          values: _valuesFromTelemetry(telemetry),
        );
      } catch (_) {
        return null;
      }
    }).whereType<HistorySample>().toList();
    return samples.reversed.toList();
  }

  Future<List<HistorySample>> _rollups(String homeId, DateTime start) async {
    final rows = await _client
        .from('rollups')
        .select('start_at, data')
        .eq('home_id', homeId)
        .gte('start_at', start.toUtc().toIso8601String())
        .order('start_at')
        .limit(800);
    return rows.map((row) {
      final data = row['data'] is Map ? Map<String, dynamic>.from(row['data'] as Map) : <String, dynamic>{};
      data['start'] = row['start_at'] ?? data['start'];
      return _sampleFromRollup(data);
    }).whereType<HistorySample>().toList();
  }

  Map<String, double> _valuesFromTelemetry(DeviceTelemetry telemetry) {
    final values = <String, double>{};
    void put(String key, double? value) {
      if (value != null) values[key] = value;
    }

    put(HistoryKeys.tempFused, telemetry.temperatureFusion.fused);
    put(HistoryKeys.tempMean, telemetry.temperatureFusion.arithmeticMean);
    put(HistoryKeys.tempWeighted, telemetry.temperatureFusion.weightedMean);
    put(HistoryKeys.ds18b20, telemetry.ds18b20.celsius);
    put(HistoryKeys.tmp36, telemetry.tmp36.celsius);
    put(HistoryKeys.lm35, telemetry.tmp36.celsius);
    put(HistoryKeys.dhtTemp, telemetry.dht11.celsius);
    put(HistoryKeys.dhtHum, telemetry.dht11.humidity);
    put(HistoryKeys.shtHum, telemetry.sht40.humidity);
    put(HistoryKeys.humFused, telemetry.humidityFusion.fused);
    put(HistoryKeys.bh1750, telemetry.bh1750.lux);
    put(HistoryKeys.ldr, telemetry.ldr.lux);
    put(HistoryKeys.lightFused, telemetry.lightFusion.fused);
    put(HistoryKeys.lightMean, telemetry.lightFusion.arithmeticMean);
    put(HistoryKeys.lightWeighted, telemetry.lightFusion.weightedMean);
    put(HistoryKeys.fanSpeed, telemetry.fan.level?.toDouble());
    put(HistoryKeys.ledBrightness, telemetry.led.level?.toDouble());
    if (telemetry.fan.isOn != null) {
      values[HistoryKeys.fanDuty] = telemetry.fan.isOn! ? 100 : 0;
    }
    if (telemetry.led.isOn != null) {
      values[HistoryKeys.ledDuty] = telemetry.led.isOn! ? 100 : 0;
    }
    if (telemetry.pir.motion != null) {
      values[HistoryKeys.pirMotion] = telemetry.pir.motion! ? 1 : 0;
    }
    put(HistoryKeys.mq2Raw, telemetry.mq2.rawAdc?.toDouble());
    return values;
  }

  HistorySample? _sampleFromRollup(Map<String, dynamic> map) {
    final time = dateTimeFrom(map['start']);
    if (time == null) return null;
    final samples = finiteInt(map['samples']);
    final values = <String, double>{};
    void average(String key, String field) {
      final sum = finiteDouble(map['${field}Sum']);
      final count = finiteInt(map['${field}Count']);
      if (sum == null || count == null || count <= 0) return;
      values[key] = sum / count;
    }

    average(HistoryKeys.tempFused, 'tempFused');
    average(HistoryKeys.tempMean, 'tempMean');
    average(HistoryKeys.tempWeighted, 'tempWeighted');
    average(HistoryKeys.ds18b20, 'ds18b20');
    average(HistoryKeys.tmp36, 'tmp36');
    average(HistoryKeys.lm35, 'lm35');
    average(HistoryKeys.dhtTemp, 'dhtTemp');
    average(HistoryKeys.dhtHum, 'dhtHum');
    average(HistoryKeys.shtHum, 'shtHum');
    average(HistoryKeys.humFused, 'humFused');
    average(HistoryKeys.bh1750, 'bh1750');
    average(HistoryKeys.ldr, 'ldr');
    average(HistoryKeys.lightFused, 'lightFused');
    average(HistoryKeys.lightMean, 'lightMean');
    average(HistoryKeys.lightWeighted, 'lightWeighted');
    average(HistoryKeys.fanSpeed, 'fanSpeed');
    average(HistoryKeys.ledBrightness, 'led');
    final fanOn = finiteInt(map['fanOnCount']);
    final ledOn = finiteInt(map['ledOnCount']);
    if (samples != null && samples > 0 && fanOn != null) {
      values[HistoryKeys.fanDuty] = fanOn / samples * 100;
    }
    if (samples != null && samples > 0 && ledOn != null) {
      values[HistoryKeys.ledDuty] = ledOn / samples * 100;
    }
    average(HistoryKeys.pirMotion, 'pirMotion');
    average(HistoryKeys.mq2Raw, 'mq2Raw');
    return HistorySample(
      time: time,
      values: values,
      hourlyAverage: true,
      sampleCount: samples,
    );
  }
}
