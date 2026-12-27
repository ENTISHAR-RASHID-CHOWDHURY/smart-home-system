import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_colors.dart';
import '../core/utils/formatters.dart';
import 'common.dart';

class ChartSeries {
  const ChartSeries({required this.label, required this.color, required this.points});

  final String label;
  final Color color;
  final List<ChartPoint> points;
}

class ChartPoint {
  const ChartPoint(this.time, this.value);

  final DateTime time;
  final double value;
}

class HistoryChart extends StatelessWidget {
  const HistoryChart({
    required this.series,
    required this.unit,
    required this.emptyMessage,
    this.hourly = false,
    super.key,
  });

  final List<ChartSeries> series;
  final String unit;
  final String emptyMessage;
  final bool hourly;

  @override
  Widget build(BuildContext context) {
    final usable = series.where((item) => item.points.isNotEmpty).toList();
    if (usable.isEmpty) {
      return SizedBox(height: 220, child: EmptyState(title: 'No measurements', message: emptyMessage));
    }
    final points = usable.expand((item) => item.points).toList();
    var minX = points.first.time.millisecondsSinceEpoch.toDouble();
    var maxX = minX;
    var minY = points.first.value;
    var maxY = minY;
    for (final point in points) {
      final x = point.time.millisecondsSinceEpoch.toDouble();
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (point.value < minY) minY = point.value;
      if (point.value > maxY) maxY = point.value;
    }
    if (minX == maxX) {
      minX -= 60000;
      maxX += 60000;
    }
    final yPad = (maxY - minY).abs() < 0.5 ? 1.0 : (maxY - minY) * 0.15;
    final includeDay = maxX - minX > const Duration(hours: 20).inMilliseconds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 230,
          child: LineChart(
            LineChartData(
              minX: minX,
              maxX: maxX,
              minY: minY - yPad,
              maxY: maxY + yPad,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) => const FlLine(color: AppColors.line, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (value, meta) => Text(
                      value.toStringAsFixed(0),
                      style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 32,
                    interval: (maxX - minX) / 3,
                    getTitlesWidget: (value, meta) => Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        formatChartTime(
                          DateTime.fromMillisecondsSinceEpoch(value.round()),
                          includeDay: includeDay,
                        ),
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                      ),
                    ),
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => AppColors.elevated,
                  getTooltipItems: (spots) {
                    return spots.map((spot) {
                      final series = usable[spot.barIndex];
                      final time = DateTime.fromMillisecondsSinceEpoch(spot.x.round());
                      return LineTooltipItem(
                        '${series.label}\n${spot.y.toStringAsFixed(1)} $unit\n${formatChartTime(time, includeDay: true)}',
                        TextStyle(color: series.color, fontSize: 12, fontWeight: FontWeight.w600),
                      );
                    }).toList();
                  },
                ),
              ),
              lineBarsData: [
                for (final item in usable)
                  LineChartBarData(
                    spots: [
                      for (final point in item.points)
                        FlSpot(point.time.millisecondsSinceEpoch.toDouble(), point.value),
                    ],
                    isCurved: item.points.length > 2,
                    color: item.color,
                    barWidth: 2.4,
                    dotData: FlDotData(show: item.points.length < 8),
                    belowBarData: BarAreaData(show: false),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            for (final item in usable)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: item.color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(item.label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ],
              ),
          ],
        ),
        if (hourly)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Hourly average of values reported by the controller.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

List<ChartPoint> pointsFor(List<({DateTime time, double? value})> rows) {
  return [
    for (final row in rows)
      if (row.value != null) ChartPoint(row.time, row.value!),
  ];
}
