import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/liquid_glass_card.dart';
import '../models/foundation_plan.dart';
import '../models/workout_models.dart';

class FoundationPlanCard extends StatefulWidget {
  final FoundationEnrollment? enrollment;
  final Future<void> Function(DateTime startDate, bool lighter) onEnroll;
  final ValueChanged<PushUpRoutine> onStart;

  const FoundationPlanCard({
    super.key,
    required this.enrollment,
    required this.onEnroll,
    required this.onStart,
  });

  @override
  State<FoundationPlanCard> createState() => _FoundationPlanCardState();
}

class _FoundationPlanCardState extends State<FoundationPlanCard>
    with WidgetsBindingObserver {
  bool? _useLighter;
  bool _saving = false;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDayRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleDayRefresh();
      setState(() {});
    }
  }

  void _scheduleDayRefresh() {
    _midnight?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(tomorrow.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleDayRefresh();
    });
  }

  @override
  void didUpdateWidget(FoundationPlanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.enrollment, oldWidget.enrollment)) _useLighter = null;
  }

  Future<void> _enroll() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: DateTime(today.year, today.month, today.day + 90),
      helpText: 'Início da Fundação Técnica',
      cancelText: 'Cancelar',
      confirmText: 'Escolher data',
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (date == null || !mounted) return;
    final lighter = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Escolhe a meta inicial'),
        content: const Text(
          'Podes escolher uma meta reduzida ou padrão antes de cada sessão.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Meta reduzida'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Meta padrão'),
          ),
        ],
      ),
    );
    if (lighter == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.onEnroll(date, lighter);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível guardar a inscrição.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _format(DateTime date) => '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  void _showCalendar(FoundationEnrollment enrollment) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(children: [
            const Expanded(
              child: Text(
                'Calendário da Fundação Técnica',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: 'Fechar calendário',
              onPressed: () => Navigator.pop(sheetContext),
              icon: const Icon(Icons.close),
            ),
          ]),
          const SizedBox(height: 8),
          const Text(
            'Os dias entre sessões são de descanso. O calendário avança se treinares depois da data.',
          ),
          for (var i = 0; i < FoundationEnrollment.sessionCount; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                i < enrollment.completedCount
                    ? Icons.check_circle_outline
                    : Icons.event_outlined,
              ),
              title: Text(
                'Sessão ${i + 1} · ${_format(enrollment.scheduledDate(i))}',
              ),
              subtitle: Text(
                i < enrollment.completedCount ? 'Concluída' : 'Prevista',
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enrollment = widget.enrollment;
    final next = enrollment?.nextDate;
    final ready = next != null &&
        !FoundationEnrollment.day(DateTime.now()).isBefore(next);
    final lighter = _useLighter ?? enrollment?.lighter ?? false;
    final routine = enrollment?.nextRoutine(useLighter: lighter);
    return LiquidGlassCard(
      tint: AppColors.mint.withValues(alpha: 0.08),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Chip(
            avatar: Icon(Icons.event_available, size: 16),
            label: Text('Plano guiado · 4 semanas'),
          ),
          const SizedBox(height: 10),
          const Text(
            'Fundação Técnica',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            '12 sessões com metas progressivas e dias de descanso.',
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          if (enrollment != null) ...[
            Text(
              '${enrollment.completedCount} de ${FoundationEnrollment.sessionCount} sessões concluídas',
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value:
                  enrollment.completedCount / FoundationEnrollment.sessionCount,
              semanticsLabel: 'Progresso da Fundação Técnica',
              color: AppColors.mint,
            ),
            const SizedBox(height: 10),
            if (next != null && routine != null) ...[
              Text(
                'Próxima sessão: ${_format(next)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (!ready)
                const Text(
                  'Ainda não é dia de treino do plano.',
                  style: TextStyle(color: AppColors.muted),
                ),
              const SizedBox(height: 6),
              Text(
                'Meta: ${routine.sets.join(' + ')} repetições · 90 s de pausa',
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Usar meta reduzida nesta sessão'),
                value: lighter,
                onChanged: (value) => setState(() => _useLighter = value),
              ),
              const Text(
                'Só avanças quando atinges a meta de todas as séries.',
                style: TextStyle(color: AppColors.muted),
              ),
            ],
          ],
          if (enrollment?.isComplete == true)
            const Text(
              'Plano concluído.',
              style: TextStyle(color: AppColors.mint),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (enrollment == null || enrollment.isComplete)
                FilledButton.icon(
                  onPressed: _saving ? null : _enroll,
                  icon: const Icon(Icons.event_available),
                  label: Text(
                    _saving
                        ? 'A guardar…'
                        : enrollment == null
                            ? 'Inscrever-me'
                            : 'Recomeçar plano',
                  ),
                ),
              if (routine != null)
                FilledButton.icon(
                  onPressed: ready ? () => widget.onStart(routine) : null,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Treinar sessão'),
                ),
              if (enrollment != null)
                OutlinedButton(
                  onPressed: () => _showCalendar(enrollment),
                  child: const Text('Ver calendário'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
