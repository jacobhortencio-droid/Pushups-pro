import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/progress_share_card.dart';
import '../models/workout_models.dart';
import '../models/foundation_plan.dart';
import '../services/history_index.dart';
import '../services/training_backup_files.dart';
import '../services/variant_progress.dart';
import 'progress_card_dialog.dart';

class StatsScreen extends StatefulWidget {
  final List<WorkoutRecord> history;
  final String Function() buildCsv;
  final ValueChanged<WorkoutRecord> onDeleteRecord;

  const StatsScreen({
    super.key,
    required this.history,
    required this.buildCsv,
    required this.onDeleteRecord,
  });

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

enum _RecordingFilter {
  all('Todas as origens'),
  manual('Contagem manual'),
  camera('Câmara'),
  mixed('Câmara e manual'),
  legacy('Origem não registada');

  const _RecordingFilter(this.label);
  final String label;

  bool matches(WorkoutRecord record) {
    final mode = record.attribution?.effectiveMode;
    return switch (this) {
      all => true,
      manual => mode == EffectiveCountingMode.manual,
      camera => mode == EffectiveCountingMode.camera,
      mixed => mode == EffectiveCountingMode.mixed,
      legacy => mode == null,
    };
  }
}

enum _VariantFilter {
  all,
  wall(PushUpVariant.wall),
  incline(PushUpVariant.incline),
  knees(PushUpVariant.knees),
  floor(PushUpVariant.floor),
  unidentified;

  const _VariantFilter([this.variant]);
  final PushUpVariant? variant;

  String get label => switch (this) {
        all => 'Todas as variantes',
        unidentified => 'Sem variante identificada',
        _ => variant!.label,
      };

  bool matches(WorkoutRecord record) {
    final id = record.attribution?.variantId;
    return switch (this) {
      all => true,
      unidentified => PushUpVariant.fromId(id) == null,
      _ => id == variant!.id,
    };
  }
}

class _StatsScreenState extends State<StatsScreen> {
  static const _periods = [7, 30, 90];

  int _days = 7;
  late List<WorkoutRecord> _indexedSource;
  late HistoryIndex _allHistory;
  late HistoryIndex _index;
  ({HistoryIndex index, String day, int days})? _variantProgressKey;
  VariantProgress? _variantProgress;
  int _visibleRecords = HistoryIndex.pageSize;
  _RecordingFilter _mode = _RecordingFilter.all;
  bool _onlyFoundation = false;
  _VariantFilter _variant = _VariantFilter.all;

  bool get _hasFilter =>
      _mode != _RecordingFilter.all ||
      _onlyFoundation ||
      _variant != _VariantFilter.all;

  @override
  void initState() {
    super.initState();
    _reindexHistory();
  }

  @override
  void didUpdateWidget(StatsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Compare with our own snapshot: the owner can edit a List in place.
    if (!listEquals(_indexedSource, widget.history)) _reindexHistory();
  }

  void _reindexHistory() {
    _indexedSource = List.of(widget.history, growable: false);
    _allHistory = HistoryIndex(_indexedSource);
    _rebuildFilteredIndex();
  }

  void _rebuildFilteredIndex() {
    _index = !_hasFilter
        ? _allHistory
        : _allHistory.filtered(
            (record) =>
                _mode.matches(record) &&
                _variant.matches(record) &&
                (!_onlyFoundation ||
                    FoundationEnrollment.isSessionId(
                        record.attribution?.routineId)),
          );
    _variantProgressKey = null;
    _variantProgress = null;
  }

  VariantProgress _progressFor(DateTime today) {
    final key =
        (index: _index, day: HistoryIndex.calendarKey(today), days: _days);
    if (_variantProgressKey == key && _variantProgress != null) {
      return _variantProgress!;
    }
    _variantProgressKey = key;
    return _variantProgress =
        VariantProgress.fromIndex(_index, today: today, days: _days);
  }

  Future<void> _filterHistory() async {
    var mode = _mode;
    var onlyFoundation = _onlyFoundation;
    var variant = _variant;
    final selection = await showDialog<
        ({_RecordingFilter mode, bool onlyFoundation, _VariantFilter variant})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, choose) => AlertDialog(
          scrollable: true,
          title: const Text('Filtrar evolução'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Origem das repetições'),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final item in _RecordingFilter.values)
                    ChoiceChip(
                      label: Text(item.label),
                      selected: item == mode,
                      onSelected: (selected) {
                        if (selected) choose(() => mode = item);
                      },
                    ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Só Fundação Técnica'),
                value: onlyFoundation,
                onChanged: (checked) =>
                    choose(() => onlyFoundation = checked ?? false),
              ),
              const Text('Variante da flexão'),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final item in _VariantFilter.values)
                    ChoiceChip(
                      label: Text(item.label),
                      selected: item == variant,
                      onSelected: (selected) {
                        if (selected) choose(() => variant = item);
                      },
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                (mode: mode, onlyFoundation: onlyFoundation, variant: variant),
              ),
              child: const Text('Aplicar'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        selection == null ||
        (selection.mode == _mode &&
            selection.onlyFoundation == _onlyFoundation &&
            selection.variant == _variant)) {
      return;
    }
    setState(() {
      _mode = selection.mode;
      _onlyFoundation = selection.onlyFoundation;
      _variant = selection.variant;
      _visibleRecords = HistoryIndex.pageSize;
      _rebuildFilteredIndex();
    });
  }

  Future<void> _showCalendar() async {
    final today = DateTime.now();
    await showDialog<void>(
      context: context,
      builder: (context) =>
          _HistoryCalendar(index: _index, today: today, filtered: _hasFilter),
    );
  }

  List<_ActivityDay> _daysInPeriod(DateTime today) {
    return List.generate(_days, (i) {
      // Shift calendar components, not 24-hour durations, across DST.
      final date = DateTime(today.year, today.month, today.day - _days + 1 + i);
      final totals = _index.activityOn(date);
      return _ActivityDay(
        date: date,
        reps: totals.reps,
        sessions: totals.sessions,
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
        content: Text(
          '${record.routineName} · ${record.totalReps} repetições\n\nO XP, a sequência e o progresso já atribuídos são mantidos.',
        ),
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
    if (confirmed == true && mounted) widget.onDeleteRecord(record);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = DateTime.now();
    final selectedPeriod = _days;
    final days = _daysInPeriod(today);
    final reps = days.fold(0, (sum, day) => sum + day.reps);
    final sessions = days.fold(0, (sum, day) => sum + day.sessions);
    final activeDays = days.where((day) => day.sessions > 0).length;
    final peak = days.fold(0, (max, day) => math.max(max, day.reps));
    final progress = _progressFor(today);
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;
    final history = _index.records;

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
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: _showCalendar,
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: const Text('Calendário de treino'),
                    ),
                    TextButton.icon(
                      onPressed: _filterHistory,
                      icon: const Icon(Icons.filter_list),
                      label: Text(_hasFilter ? 'Filtros ativos' : 'Filtrar'),
                    ),
                    if (TrainingBackupFiles.supported)
                      TextButton.icon(
                        onPressed: sessions == 0
                            ? null
                            : () => showDialog<void>(
                                  context: context,
                                  builder: (_) => ProgressCardDialog(
                                    days: selectedPeriod,
                                    totals: {
                                      ProgressCardMetric.repetitions: reps,
                                      ProgressCardMetric.workouts: sessions,
                                      ProgressCardMetric.activeDays: activeDays,
                                      ProgressCardMetric.peak: peak,
                                    },
                                  ),
                                ),
                        icon:
                            const Icon(Icons.photo_size_select_actual_outlined),
                        label: const Text('Cartão de evolução'),
                      ),
                  ],
                ),
                if (_variant != _VariantFilter.all)
                  Text('Variante: ${_variant.label}',
                      style: theme.textTheme.bodySmall),
                _MetricGrid(
                  repetitions: reps,
                  sessions: sessions,
                  activeDays: activeDays,
                  peak: peak,
                ),
                const SizedBox(height: 12),
                _ActivityCard(days: days, totalReps: reps),
                const SizedBox(height: 12),
                _VariantRecordsCard(progress: progress, days: _days),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                          _hasFilter
                              ? 'Histórico filtrado'
                              : 'Histórico completo',
                          style: theme.textTheme.titleLarge),
                    ),
                    TextButton.icon(
                      onPressed: _indexedSource.isEmpty ? null : _copyCsv,
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      label: const Text('Copiar CSV'),
                    ),
                  ],
                ),
                Text(
                  _hasFilter
                      ? 'O CSV inclui todos os treinos, sem estes filtros.'
                      : 'O período altera os gráficos, não a lista completa.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
        if (history.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            sliver: SliverToBoxAdapter(
              child: Center(
                  child: Text(_hasFilter
                      ? 'Nenhum treino corresponde a estes filtros.'
                      : 'Nenhum registo ainda.')),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomSafeArea),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) {
                  final record = history[i];
                  return _HistoryCard(
                    key: ObjectKey(record),
                    record: record,
                    onDelete: () => _confirmDelete(record),
                  );
                },
                childCount: math.min(_visibleRecords, history.length),
              ),
            ),
          ),
        if (_visibleRecords < history.length)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: 16 + bottomSafeArea),
              child: TextButton(
                onPressed: () =>
                    setState(() => _visibleRecords += HistoryIndex.pageSize),
                child: const Text('Mostrar mais treinos'),
              ),
            ),
          ),
      ],
    );
  }
}

const _monthNames = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];

String _monthLabel(DateTime date) =>
    '${_monthNames[date.month - 1]} de ${date.year}';
String _fullDayLabel(DateTime date) => '${date.day} de ${_monthLabel(date)}';

class _HistoryCalendar extends StatefulWidget {
  final HistoryIndex index;
  final DateTime today;

  final bool filtered;

  const _HistoryCalendar({
    required this.index,
    required this.today,
    required this.filtered,
  });

  @override
  State<_HistoryCalendar> createState() => _HistoryCalendarState();
}

class _HistoryCalendarState extends State<_HistoryCalendar> {
  late DateTime _month = DateTime(widget.today.year, widget.today.month);
  DateTime? _selected;

  void _shiftMonth(int offset) {
    setState(() {
      _month = DateTime(_month.year, _month.month + offset);
      _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final monthDays = widget.index.monthDays(_month);
    final selected = _selected;
    final canGoForward =
        _month.isBefore(DateTime(widget.today.year, widget.today.month));
    return AlertDialog(
      title: const Text('Calendário de treino'),
      scrollable: true,
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(_monthLabel(_month)),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Mês anterior',
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Mês seguinte',
                  onPressed: canGoForward ? () => _shiftMonth(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            Wrap(
              children: [
                for (final day in monthDays)
                  _CalendarDay(
                    day: day,
                    count: widget.index.activityOn(day).sessions,
                    isSelected: selected == day,
                    onPressed: () => setState(() => _selected = day),
                  ),
              ],
            ),
            const Divider(),
            if (selected == null)
              const Text('Escolhe um dia para ver os treinos.')
            else ...[
              Text(_fullDayLabel(selected)),
              if (widget.index.recordsOn(selected).isEmpty)
                Text(widget.filtered
                    ? 'Sem treinos com estes filtros neste dia.'
                    : 'Sem treinos neste dia.')
              else
                for (final record in widget.index.recordsOn(selected).take(10))
                  Text(record.attribution?.variantId == null
                      ? '${record.routineName} · ${record.totalReps} rep.'
                      : '${record.routineName} · ${record.totalReps} rep.\n'
                          '${PushUpVariant.labelFor(record.attribution?.variantId)}'),
              if (widget.index.recordsOn(selected).length > 10)
                const Text(
                    'Consulta o histórico para ver os restantes treinos.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}

class _CalendarDay extends StatelessWidget {
  final DateTime day;
  final int count;
  final bool isSelected;
  final VoidCallback onPressed;

  const _CalendarDay(
      {required this.day,
      required this.count,
      required this.isSelected,
      required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final dateLabel = _fullDayLabel(day);
    return Semantics(
      label: '$dateLabel, ${count == 1 ? '1 treino' : '$count treinos'}',
      selected: isSelected,
      button: true,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox(
        width: 49,
        height: 49,
        child: TextButton(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            foregroundColor: count > 0 ? AppColors.mint : AppColors.muted,
            backgroundColor: isSelected ? AppColors.field : Colors.transparent,
          ),
          onPressed: onPressed,
          child: Text(count > 0 ? '${day.day} •' : '${day.day}'),
        ),
      ),
    );
  }
}

class _ActivityDay {
  final DateTime date;
  final int reps;
  final int sessions;

  const _ActivityDay({
    required this.date,
    required this.reps,
    required this.sessions,
  });
}

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';

class _MetricGrid extends StatelessWidget {
  final int repetitions;
  final int sessions;
  final int activeDays;
  final int peak;

  const _MetricGrid({
    required this.repetitions,
    required this.sessions,
    required this.activeDays,
    required this.peak,
  });

  @override
  Widget build(BuildContext context) {
    const lime = AppColors.mint;
    const violet = AppColors.violet;
    final metrics = [
      ('Repetições', repetitions, Icons.bolt_rounded, lime),
      ('Sessões', sessions, Icons.layers_outlined, violet),
      ('Dias ativos', activeDays, Icons.calendar_today_outlined, violet),
      ('Pico diário de volume', peak, Icons.trending_up_rounded, lime),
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

class _VariantRecordsCard extends StatelessWidget {
  final VariantProgress progress;
  final int days;

  const _VariantRecordsCard({required this.progress, required this.days});

  String _weekLabel(DateTime monday) =>
      '${_dateLabel(monday)} a ${_dateLabel(monday.add(const Duration(days: 6)))}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerLow,
      child: ExpansionTile(
        key: const PageStorageKey<String>('variant-records'),
        expansionAnimationStyle: MediaQuery.disableAnimationsOf(context) ||
                MediaQuery.accessibleNavigationOf(context)
            ? AnimationStyle.noAnimation
            : null,
        leading: const Icon(Icons.emoji_events_outlined, color: AppColors.mint),
        title: const Text('Recordes por variante'),
        subtitle: Text('Últimos $days dias e comparação semanal'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (progress.marks.isEmpty)
            const Text('Sem treinos com variante identificada nesta seleção.')
          else ...[
            Text(
                'Volume das duas últimas semanas completas (segunda a domingo)',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(
              '${_weekLabel(progress.previousWeekStart)} → '
              '${_weekLabel(progress.lastWeekStart)}',
              style: theme.textTheme.bodySmall,
            ),
            for (final mark in progress.marks) ...[
              const Divider(height: 20),
              Semantics(
                header: true,
                child:
                    Text(mark.variant.label, style: theme.textTheme.titleSmall),
              ),
              Text('Melhor série: '
                  '${mark.bestSet == 0 ? 'sem dados' : '${mark.bestSet} rep.'}'),
              Text('Melhor sessão: '
                  '${mark.bestSession == 0 ? 'sem dados' : '${mark.bestSession} rep.'}'),
              Text(
                  'Volume semanal: ${mark.previousWeek} → ${mark.lastWeek} rep.'),
            ],
          ],
        ],
      ),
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
                  if (record.attribution?.variantId != null)
                    Text(PushUpVariant.labelFor(record.attribution?.variantId),
                        style: theme.textTheme.bodySmall),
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
