import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';
import '../models/workout_models.dart';

class StatsScreen extends StatefulWidget {
  final List<WorkoutRecord> history;
  final String Function() buildCsv;
  final ValueChanged<String> onDeleteRecord;

  const StatsScreen({
    super.key,
    required this.history,
    required this.buildCsv,
    required this.onDeleteRecord,
  });

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  static const _periods = [7, 30, 90];

  int _days = 7;
  late List<WorkoutRecord> _history;
  late Map<String, _DayTotals> _byDate;

  @override
  void initState() {
    super.initState();
    _reindexHistory();
  }

  @override
  void didUpdateWidget(StatsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The owner may edit the original List in place. Filter changes only
    // rebuild this widget and don't reindex the full history.
    _reindexHistory();
  }

  void _reindexHistory() {
    // Keep ordering among sessions on the same day, since legacy records
    // store a calendar date only, not the time of each session.
    final indexed = widget.history.indexed.toList()
      ..sort((a, b) {
        final order = b.$2.dateISO.compareTo(a.$2.dateISO);
        return order == 0 ? a.$1.compareTo(b.$1) : order;
      });
    _history = indexed.map((entry) => entry.$2).toList(growable: false);

    _byDate = <String, _DayTotals>{};
    for (final workout in widget.history) {
      if (workout.totalReps <= 0) continue;
      final totals = _byDate.putIfAbsent(workout.dateISO, _DayTotals.new);
      totals.reps += workout.totalReps;
      totals.sessions++;
      totals.best = math.max(totals.best, workout.totalReps);
    }
  }

  List<_ActivityDay> _daysInPeriod(DateTime today) {
    return List.generate(_days, (i) {
      // Shift calendar components, not 24-hour durations, across DST.
      final date = DateTime(today.year, today.month, today.day - _days + 1 + i);
      final totals = _byDate[date.toIso8601String().substring(0, 10)];
      return _ActivityDay(
        date: date,
        reps: totals?.reps ?? 0,
        sessions: totals?.sessions ?? 0,
        best: totals?.best ?? 0,
      );
    }, growable: false);
  }

  Future<void> _copyCsv() async {
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: widget.buildCsv()));
      message = 'CSV copiado para a área de transferência!';
    } catch (_) {
      message = 'Não foi possível copiar o CSV.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmDelete(WorkoutRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar este treino?'),
        content: Text(record.routineName),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) widget.onDeleteRecord(record.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = _daysInPeriod(DateTime.now());
    final reps = days.fold(0, (sum, day) => sum + day.reps);
    final sessions = days.fold(0, (sum, day) => sum + day.sessions);
    final activeDays = days.where((day) => day.sessions > 0).length;
    final best = days.fold(0, (max, day) => math.max(max, day.best));
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;

    return CustomScrollView(
      key: const PageStorageKey<String>('flexoes-progress'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.field,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text('REGISTO DE TREINO',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.violet,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        )),
                  ),
                ),
                const SizedBox(height: 9),
                Semantics(
                  header: true,
                  child: Text('A tua evolução',
                      style: theme.textTheme.displaySmall),
                ),
                const SizedBox(height: 6),
                Text(
                  'Acompanha a consistência, não só o recorde.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final period in _periods)
                      ChoiceChip(
                        label: Text('$period dias'),
                        selected: _days == period,
                        onSelected: (selected) {
                          if (selected) setState(() => _days = period);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _MetricGrid(
                  repetitions: reps,
                  sessions: sessions,
                  activeDays: activeDays,
                  best: best,
                ),
                const SizedBox(height: 12),
                _ActivityCard(days: days, totalReps: reps),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text('Histórico completo',
                          style: theme.textTheme.titleLarge),
                    ),
                    TextButton.icon(
                      onPressed: _history.isEmpty ? null : _copyCsv,
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      label: const Text('Copiar CSV'),
                    ),
                  ],
                ),
                Text(
                  'Mostra todos os treinos, independentemente do filtro.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
        if (_history.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 20),
            sliver: SliverToBoxAdapter(
              child: Center(child: Text('Nenhum registo ainda.')),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomSafeArea),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) {
                  final record = _history[i];
                  return _HistoryCard(
                    key: ValueKey(record.id),
                    record: record,
                    onDelete: () => _confirmDelete(record),
                  );
                },
                childCount: _history.length,
              ),
            ),
          ),
      ],
    );
  }
}

class _DayTotals {
  int reps = 0;
  int sessions = 0;
  int best = 0;
}

class _ActivityDay {
  final DateTime date;
  final int reps;
  final int sessions;
  final int best;

  const _ActivityDay({
    required this.date,
    required this.reps,
    required this.sessions,
    required this.best,
  });
}

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';

class _MetricGrid extends StatelessWidget {
  final int repetitions;
  final int sessions;
  final int activeDays;
  final int best;

  const _MetricGrid({
    required this.repetitions,
    required this.sessions,
    required this.activeDays,
    required this.best,
  });

  @override
  Widget build(BuildContext context) {
    const lime = AppColors.mint;
    const violet = AppColors.violet;
    final metrics = [
      ('Repetições', repetitions, Icons.bolt_rounded, lime),
      ('Sessões', sessions, Icons.layers_outlined, violet),
      ('Dias ativos', activeDays, Icons.calendar_today_outlined, violet),
      ('Melhor sessão', best, Icons.emoji_events_outlined, lime),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
        final columns = constraints.maxWidth >= 680 && !largeText
            ? 4
            : constraints.maxWidth >= 254
                ? 2
                : 1;
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, value, icon, accent) in metrics)
              SizedBox(
                width: width,
                child: Card(
                  margin: EdgeInsets.zero,
                  color: scheme.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, color: accent, size: 19),
                        const SizedBox(height: 5),
                        Text(label, style: theme.textTheme.bodyMedium),
                        Text(
                          '$value',
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(
                                  color: accent, fontWeight: FontWeight.w900),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ActivityCard extends StatelessWidget {
  final List<_ActivityDay> days;
  final int totalReps;

  const _ActivityCard({required this.days, required this.totalReps});

  void _showDailyDetails(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        return FractionallySizedBox(
          heightFactor: 0.82,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                  child: Semantics(
                    header: true,
                    child: Text('Detalhe diário',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: days.length,
                    itemBuilder: (context, index) {
                      final day = days[days.length - index - 1];
                      return ListTile(
                        title: Text(_dateLabel(day.date)),
                        subtitle: Text(
                          '${day.reps} ${day.reps == 1 ? 'repetição' : 'repetições'}'
                          ' · ${day.sessions} ${day.sessions == 1 ? 'sessão' : 'sessões'}',
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final dates =
        'De ${_dateLabel(days.first.date)} a ${_dateLabel(days.last.date)}';
    final peak = days.fold<int>(0, (max, day) => math.max(max, day.reps));

    return Card(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Repetições por dia',
                  style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 4),
            Text(dates),
            const SizedBox(height: 12),
            if (peak == 0)
              const Text('Sem treinos registados neste período.')
            else
              Semantics(
                label: 'Gráfico de ${days.length} dias: $totalReps repetições, '
                    'máximo de $peak num dia. $dates.',
                image: true,
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 114,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [Text('$peak'), const Text('0')],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SizedBox(
                              height: 114,
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _Bars(
                                    days
                                        .map((day) => day.reps)
                                        .toList(growable: false),
                                    peak,
                                    scheme.primary,
                                    scheme.outlineVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_dateLabel(days.first.date),
                              style: theme.textTheme.bodySmall),
                          Text(_dateLabel(days.last.date),
                              style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () => _showDailyDetails(context),
              icon: const Icon(Icons.table_rows_outlined, size: 18),
              label: const Text('Ver detalhe diário'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bars extends CustomPainter {
  final List<int> repetitions;
  final int peak;
  final Color bar;
  final Color baseline;

  const _Bars(this.repetitions, this.peak, this.bar, this.baseline);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = baseline;
    final paint = Paint()..color = bar;
    final column = size.width / repetitions.length;
    for (final fraction in [0.0, 0.5, 1.0]) {
      final y = size.height * fraction;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var i = 0; i < repetitions.length; i++) {
      final count = repetitions[i];
      if (count == 0) continue;
      canvas.drawRect(
        Rect.fromLTWH(
          column * (i + 0.12),
          size.height * (1.0 - count / peak),
          column * 0.76,
          size.height * count / peak,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Bars oldDelegate) =>
      oldDelegate.bar != bar ||
      oldDelegate.baseline != baseline ||
      oldDelegate.peak != peak ||
      !listEquals(oldDelegate.repetitions, repetitions);
}

class _HistoryCard extends StatelessWidget {
  final WorkoutRecord record;
  final VoidCallback onDelete;

  const _HistoryCard({
    super.key,
    required this.record,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sets = record.setsCompleted.length;
    final rawDate = DateTime.tryParse(record.dateISO);
    final date = rawDate == null
        ? record.dateISO
        : '${_dateLabel(rawDate)}/${rawDate.year}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(record.routineName, style: theme.textTheme.titleSmall),
                  Text(
                    '$date · ${record.totalReps} reps · $sets ${sets == 1 ? 'série' : 'séries'}',
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (sets > 0)
                    Text(
                      'Reps por série: ${record.setsCompleted.join(' · ')}',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Eliminar treino',
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
