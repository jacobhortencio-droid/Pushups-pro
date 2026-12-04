import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/workout_models.dart';

class StatsScreen extends StatelessWidget {
  final List<WorkoutRecord> history;
  final String csvContent;
  final ValueChanged<String> onDeleteRecord;

  const StatsScreen({
    super.key,
    required this.history,
    required this.csvContent,
    required this.onDeleteRecord,
  });

  @override
  Widget build(BuildContext context) {
    final totalReps = history.fold<int>(0, (sum, h) => sum + h.totalReps);
    final best =
        history.fold<int>(0, (m, h) => h.totalReps > m ? h.totalReps : m);
    final activeDays = history.map((h) => h.dateISO).toSet().length;

    final Map<String, int> byDate = {};
    for (final h in history) {
      byDate[h.dateISO] = (byDate[h.dateISO] ?? 0) + h.totalReps;
    }
    final sortedDates = byDate.keys.toList()..sort();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            _StatCard(label: 'Total', value: '$totalReps'),
            const SizedBox(width: 8),
            _StatCard(label: 'Sessões', value: '${history.length}'),
            const SizedBox(width: 8),
            _StatCard(label: 'Melhor', value: '$best'),
            const SizedBox(width: 8),
            _StatCard(label: 'Dias', value: '$activeDays'),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          height: 220,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF1E293B)),
          ),
          child: sortedDates.isEmpty
              ? const Center(
                  child: Text('Conclua um treino para ver o gráfico.',
                      style: TextStyle(color: Color(0xFF94A3B8))))
              : BarChart(
                  BarChartData(
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(
                      topTitles:
                          AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles:
                          AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    ),
                    barGroups: List.generate(sortedDates.length, (i) {
                      return BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: byDate[sortedDates[i]]!.toDouble(),
                            color: const Color(0xFF10B981),
                            width: 16,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ],
                      );
                    }),
                  ),
                ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Histórico',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: csvContent));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content:
                          Text('CSV copiado para a área de transferência!')),
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copiar CSV'),
            ),
          ],
        ),
        if (history.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
                child: Text('Nenhum registo ainda.',
                    style: TextStyle(color: Color(0xFF94A3B8)))),
          )
        else
          ...history.map((h) => Card(
                color: const Color(0xFF0F172A),
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(h.routineName,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                      '${h.dateISO} · Séries: ${h.setsCompleted.join('+')}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${h.totalReps}',
                          style: const TextStyle(
                              color: Color(0xFF34D399),
                              fontWeight: FontWeight.w900,
                              fontSize: 18)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Color(0xFFF87171), size: 20),
                        onPressed: () => onDeleteRecord(h.id),
                      ),
                    ],
                  ),
                ),
              )),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  const _StatCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF1E293B)),
        ),
        child: Column(
          children: [
            Text(label,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
            const SizedBox(height: 4),
            Text(value,
                style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontSize: 18,
                    fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}
