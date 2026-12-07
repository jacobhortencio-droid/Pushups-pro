import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme/app_theme.dart';
import 'models/workout_models.dart';
import 'models/workout_draft.dart';
import 'models/foundation_plan.dart';
import 'screens/natal_screen.dart';
import 'screens/routines_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/preference_import_dialog.dart';
import 'screens/stats_screen.dart';
import 'screens/workout_screen.dart';
import 'screens/guide_screen.dart';
import 'screens/dashboard_screen.dart';
import 'services/feedback_service.dart';
import 'services/storage_service.dart';
import 'services/workout_draft_store.dart';
import 'services/screen_awake.dart';
import 'services/training_backup.dart';
import 'services/preference_backup.dart';
import 'services/training_backup_files.dart';
import 'services/legacy_training_csv.dart';

typedef _BackupContent = ({
  List<WorkoutRecord>? history,
  bool legacy,
  PreferenceBackup? preferences,
});

_BackupContent _parseBackupFile(String content) {
  final input = content.startsWith('\uFEFF') ? content.substring(1) : content;
  if (!input.trimLeft().startsWith('{')) {
    return (
      history: LegacyTrainingCsv.decode(input),
      legacy: true,
      preferences: null,
    );
  }
  final document = PreferenceBackup.parseJson(input);
  if (document is Map<String, dynamic> &&
      document['format'] == PreferenceBackup.format) {
    return (
      history: null,
      legacy: false,
      preferences: PreferenceBackup.fromJson(document),
    );
  }
  return (
    history: TrainingBackup.decodeDocument(document),
    legacy: false,
    preferences: null,
  );
}

String _encodePreferencesBackup(PreferenceBackup backup) => backup.encode();

void main() {
  runApp(const FlexoesProApp());
}

class FlexoesProApp extends StatelessWidget {
  const FlexoesProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flexões Pro',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.historyDecoder,
    this.decodeBackupInline = false,
    this.storage,
    this.draftStore,
    this.workoutWallClock,
    this.workoutClock,
  });

  @visibleForTesting
  final Future<List<WorkoutRecord>> Function(String)? historyDecoder;
  @visibleForTesting
  final bool decodeBackupInline;
  @visibleForTesting
  final StorageService? storage;
  @visibleForTesting
  final SharedPreferencesWorkoutDraftStore? draftStore;
  @visibleForTesting
  final DateTime Function()? workoutWallClock;
  @visibleForTesting
  final DateTime Function()? workoutClock;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final _storage = widget.storage ?? StorageService();
  late final _draftStore =
      widget.draftStore ?? SharedPreferencesWorkoutDraftStore.instance;
  final FeedbackService _feedback = FeedbackService();
  final GlobalKey<WorkoutScreenState> _workoutKey = GlobalKey();
  final _workoutEntry = ValueNotifier(WorkoutEntryStatus.loading);

  static const _primaryTabs = [0, 1, 4, 3];
  int _tabIndex = 0;
  int _lastPrimaryTab = 0;

  void _selectTab(int index) {
    setState(() {
      _tabIndex = index;
      if (_primaryTabs.contains(index)) _lastPrimaryTab = index;
    });
    _applyWakelock();
  }

  bool _loaded = false;
  AppSettings _settings = AppSettings();
  List<PushUpRoutine> _routines = List<PushUpRoutine>.from(kDefaultRoutines);
  TrainingState _training = TrainingState(
    history: [],
    natalDone: {},
    gamification: GamificationState(),
  );
  List<WorkoutRecord> get _history => _training.history;
  Map<String, bool> get _natalDone => _training.natalDone;
  GamificationState get _gamification => _training.gamification;
  Future<void> _trainingWrites = Future<void>.value();
  bool _loadFailed = false;
  PreferenceRecoveryRequired? _preferenceRecovery;
  bool _historyTransferBusy = false;
  late PushUpRoutine _activeRoutine;

  @override
  void initState() {
    super.initState();
    _activeRoutine = _routines.firstWhere((routine) => routine.id == 'free',
        orElse: () => _routines.first);
    _initData();
  }

  Future<void> _initData() async {
    try {
      final training = await _storage.loadTrainingState();
      final (:settings, :routines) = await _storage.loadPreferenceSnapshot();

      if (!mounted) return;
      setState(() {
        _settings = settings;
        _routines = routines;
        _training = training;
        _activeRoutine = _routines.firstWhere((routine) => routine.id == 'free',
            orElse: () => _routines.first);
        _loaded = true;
        _loadFailed = false;
        _preferenceRecovery = null;
      });
      if (training.legacyRecoveryNeeded) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _notice(
                'Alguns dados antigos não puderam ser lidos. A cópia original foi mantida.');
          }
        });
      }
      _applyWakelock();
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loadFailed = true;
          _preferenceRecovery =
              error is PreferenceRecoveryRequired ? error : null;
        });
      }
    }
  }

  Future<void> _confirmPreferenceRecovery() async {
    final pending = _preferenceRecovery;
    if (pending == null) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Recuperar preferências?'),
        content: const Text(
          'A app guarda a cópia danificada e usa as definições e rotinas '
          'anteriores disponíveis, ou as predefinidas. Alterações mais '
          'recentes podem não aparecer. Treinos, progresso e rascunhos '
          'não são alterados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Recuperar'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || _preferenceRecovery != pending) return;
    setState(() => _loadFailed = false);
    try {
      if (await _storage.recoverPreferences(pending.digest)) {
        await _initData();
        if (mounted && _loaded) _notice('Preferências recuperadas.');
        return;
      }
    } on Object {
      // Keep the recovery state available; do not reset unrelated records.
    }
    if (mounted) {
      setState(() => _loadFailed = true);
      _notice(
          'Não foi possível recuperar com segurança. Nenhum treino foi alterado.');
    }
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  int _settingsRevision = 0;
  int _routinesRevision = 0;

  void _savePreferences({required bool settings}) {
    final revision = settings ? ++_settingsRevision : ++_routinesRevision;
    final future = settings
        ? _storage.saveSettings(_settings)
        : _storage.saveRoutines(_routines);
    unawaited(future.catchError((Object _, StackTrace __) {
      if (!mounted ||
          revision != (settings ? _settingsRevision : _routinesRevision)) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(settings
            ? 'Não foi possível guardar as definições.'
            : 'Não foi possível guardar as rotinas.'),
        action: SnackBarAction(
          label: 'Tentar de novo',
          onPressed: () => _savePreferences(settings: settings),
        ),
      ));
    }));
  }

  Future<void> _changeTraining(
    FutureOr<TrainingState?> Function(TrainingState next) transform,
  ) {
    final nextWrite = _trainingWrites.then((_) async {
      final next = await transform(_training.copy());
      if (next == null) return;
      await _storage.saveTrainingState(next);
      if (mounted) {
        setState(() => _training = next);
      } else {
        _training = next;
      }
    });
    // A failed write must not prevent the next explicit retry.
    _trainingWrites =
        nextWrite.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return nextWrite;
  }

  Future<void> _tryChangeTraining(
    TrainingState Function(TrainingState next) transform,
  ) async {
    try {
      await _changeTraining(transform);
    } on Object {
      _notice('Não foi possível guardar todas as alterações. Tenta novamente.');
    }
  }

  Future<void> _claimChallenge(String id) async {
    try {
      await _changeTraining((next) {
        final challenge = kPushUpChallenges
            .where((challenge) => challenge.id == id)
            .firstOrNull;
        if (challenge == null ||
            next.gamification.completedChallengeIds.contains(id)) {
          return null;
        }
        final progress =
            challenge.progress(next.history, today: DateTime.now());
        if (progress == null || progress.achieved < progress.goal) return null;
        next.gamification.completeChallenge(id);
        return next;
      });
    } on Object {
      _notice('Não foi possível guardar todas as alterações. Tenta novamente.');
    }
  }

  Future<void> _persistWorkout(WorkoutDraft draft) async {
    final routine = draft.routine;
    final setsCompleted = draft.resultSets;
    final targets = routine.sets;
    final finished = targets.isNotEmpty &&
        setsCompleted.length == targets.length &&
        List.generate(targets.length, (i) => setsCompleted[i] >= targets[i])
            .every((met) => met);
    var created = false;
    await _changeTraining((next) {
      if (next.draftGeneration != draft.generation ||
          next.history.any((record) => record.id == draft.sessionId)) {
        return null;
      }
      next.history.insert(
        0,
        WorkoutRecord(
          id: draft.sessionId,
          dateISO: draft.dateISO,
          routineName: routine.name,
          setsCompleted: setsCompleted,
          totalReps: draft.totalReps,
          durationSec: draft.elapsedSeconds,
          bodyPart:
              draft.attribution?.bodyPart.name ?? WorkoutRecord.unknownBodyPart,
          attribution: draft.attribution,
        ),
      );
      if (routine.natalKey != null && finished) {
        next.natalDone[routine.natalKey!] = true;
      }
      next.gamification.registerWorkoutDay(draft.dateISO);
      final prior = next.foundation;
      next.foundation = prior?.credit(
          routine: routine,
          dateISO: draft.dateISO,
          setsCompleted: setsCompleted);
      if (prior?.isComplete == false && next.foundation?.isComplete == true) {
        next.gamification.completePlan(FoundationEnrollment.planId);
      }
      created = true;
      return next;
    });
    if (created) {
      _notice(finished || targets.isEmpty
          ? 'Treino guardado: ${draft.totalReps} flexões.'
          : 'Treino parcial guardado: ${draft.totalReps} flexões.');
    }
  }

  Future<void> _deleteHistoryRecord(WorkoutRecord selected) async {
    int? retiredGeneration;
    var staleSelection = false;
    try {
      await _changeTraining((next) async {
        // The queued snapshot keeps the same row objects. If an import or
        // another deletion replaced the selected row, never guess by ID.
        final index =
            next.history.indexWhere((record) => identical(record, selected));
        if (index < 0) {
          staleSelection = true;
          return null;
        }
        next.history.removeAt(index);
        final id = selected.id;
        if (next.history.any((record) => record.id == id)) return next;
        WorkoutDraft? draft;
        try {
          draft = await _draftStore.load();
        } on FormatException {
          // An invalid draft can't replay as this record.
        }
        if (draft?.sessionId == id &&
            draft?.generation == next.draftGeneration) {
          // Idempotence depends on history until a matching entry is deleted.
          // Invalidate its single outstanding checkpoint in the same write.
          retiredGeneration = next.draftGeneration + 1;
          return next.copy(draftGeneration: retiredGeneration);
        }
        return next;
      });
    } on Object {
      _notice('Não foi possível eliminar o treino. Tenta novamente.');
      return;
    }
    if (staleSelection) {
      _notice('O histórico mudou. Seleciona novamente o treino a eliminar.');
      return;
    }
    if (retiredGeneration != null) {
      try {
        await _draftStore.clearObsolete(retiredGeneration!);
      } on Object {
        _notice(
            'Treino eliminado. Não foi possível remover a cópia antiga do rascunho; já não pode ser retomada.');
      }
    }
  }

  Future<void> _clearHistory() async {
    int? retiredGeneration;
    try {
      await _changeTraining((next) {
        retiredGeneration = next.draftGeneration + 1;
        return TrainingState(
          history: [],
          natalDone: {},
          gamification: next.gamification,
          draftGeneration: retiredGeneration!,
        );
      });
    } on Object {
      _notice('O histórico não foi apagado. Tenta novamente.');
      return;
    }
    var leftovers = false;
    try {
      await _draftStore.clearObsolete(retiredGeneration!,
          removeUnreadable: true);
    } on Object {
      leftovers = true;
    }
    try {
      await _storage.clearLegacyTrainingState();
    } on Object {
      leftovers = true;
    }
    _notice(
      leftovers
          ? 'Histórico apagado. Algumas cópias antigas não foram removidas. Repete a limpeza para tentar de novo.'
          : 'Histórico apagado. O XP e as conquistas foram mantidos.',
    );
  }

  String _backupError(Object error) {
    if (error is FormatException) {
      return 'Ficheiro incompatível ou inválido. Nenhum dado foi alterado.';
    }
    if (error is PlatformException) {
      return switch (error.code) {
        'file_too_large' => 'O ficheiro excede o limite de 4 MB.',
        'picker_unavailable' => 'O seletor de ficheiros do Android não abriu.',
        'busy' => 'Já tens uma operação de cópia em curso.',
        'invalid_backup' =>
          'O ficheiro está vazio ou não é texto UTF-8 válido.',
        _ => 'Não foi possível aceder ao ficheiro. Tenta outra localização.',
      };
    }
    return 'Não foi possível concluir a operação da cópia.';
  }

  Future<void> _exportHistory() async {
    if (_historyTransferBusy) return;
    setState(() => _historyTransferBusy = true);
    try {
      await _trainingWrites;
      if (!mounted) return;
      if (_history.isEmpty) {
        _notice('Não há treinos no histórico para exportar.');
        return;
      }
      final content = await compute(TrainingBackup.encode, _history);
      if (!mounted) return;
      if (await TrainingBackupFiles.save(content)) {
        _notice('Cópia do histórico guardada.');
      }
    } on Object catch (error) {
      _notice(_backupError(error));
    } finally {
      if (mounted) setState(() => _historyTransferBusy = false);
    }
  }

  Future<void> _exportPreferences() async {
    if (_historyTransferBusy) return;
    setState(() => _historyTransferBusy = true);
    try {
      final snapshot = PreferenceBackup.capture(_settings, _routines);
      final content = widget.decodeBackupInline
          ? snapshot.encode()
          : await compute(_encodePreferencesBackup, snapshot);
      if (!mounted) return;
      if (await TrainingBackupFiles.save(content, preferences: true)) {
        _notice('Cópia de definições e rotinas guardada.');
      }
    } on Object catch (error) {
      _notice(_backupError(error));
    } finally {
      if (mounted) setState(() => _historyTransferBusy = false);
    }
  }

  void _replaceSettings(AppSettings next) {
    if (_settings.soundMode == SoundMode.offlineVoice &&
        next.soundMode != SoundMode.offlineVoice) {
      FeedbackService.stopVoice();
    }
    _settings = next;
  }

  Future<void> _importPreferences(PreferenceBackup backup) async {
    final settingsRevision = _settingsRevision;
    final routinesRevision = _routinesRevision;
    final expectedSettings = AppSettings.fromJson(_settings.toJson());
    final expectedRoutines =
        _routines.map((routine) => routine.frozen()).toList(growable: false);
    final preview = PreferenceBackupPreview.inspect(
      expectedSettings,
      expectedRoutines,
      backup,
    );
    final applied = await showDialog<bool>(
      barrierDismissible: false,
      context: context,
      builder: (_) => PreferenceImportDialog(
        preview: preview,
        onApply: (applySettings, addRoutines) async {
          if (settingsRevision != _settingsRevision ||
              routinesRevision != _routinesRevision) {
            return false;
          }
          final changes = applySettings ? backup.settings : null;
          final routines =
              addRoutines ? List.of(preview.resultingRoutines) : null;
          final committed = await _storage.savePortablePreferences(
            expectedSettings: expectedSettings,
            expectedRoutines: expectedRoutines,
            settings: changes,
            routines: routines,
          );
          if (committed && mounted) {
            setState(() {
              if (changes != null) {
                _replaceSettings(changes);
                _settingsRevision++;
              }
              if (routines != null) {
                _routines = routines;
                _routinesRevision++;
              }
            });
            _applyWakelock();
          } else if (!committed && mounted) {
            final current = await _storage.loadPreferenceSnapshot();
            if (mounted &&
                settingsRevision == _settingsRevision &&
                routinesRevision == _routinesRevision) {
              setState(() {
                _replaceSettings(current.settings);
                _routines = current.routines;
              });
              _applyWakelock();
            }
          }
          return committed;
        },
      ),
    );
    if (applied == true) {
      _notice('Seleção importada.');
    }
  }

  Future<void> _importHistory() async {
    if (_historyTransferBusy) return;
    setState(() => _historyTransferBusy = true);
    try {
      final raw = await TrainingBackupFiles.open();
      if (raw == null || !mounted) return;
      final decoder = widget.historyDecoder;
      final parsed = widget.decodeBackupInline || decoder != null
          ? _parseBackupFile(raw)
          : await compute(_parseBackupFile, raw);
      if (!mounted) return;
      if (parsed.preferences case final preferences?) {
        await _importPreferences(preferences);
        return;
      }
      final imported = decoder == null ? parsed.history! : await decoder(raw);
      final isLegacy = parsed.legacy;
      await _trainingWrites;
      if (!mounted) return;
      final inspectedState = _training;
      final restoreEmpty = !isLegacy && inspectedState.history.isEmpty;
      final preview = TrainingBackup.merge(
        inspectedState.history,
        imported,
        restoreEmptyHistory: restoreEmpty,
      );
      final importPolicy = restoreEmpty
          ? 'O histórico está vazio: serão mantidos todos os treinos do ficheiro.'
          : 'Os treinos deste aparelho são preservados, incluindo nos conflitos.';
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const Text('Prévia da importação'),
          content: Text(
            '${preview.added} a adicionar · ${preview.skipped} já existentes'
            ' · ${preview.conflicts} em conflito.\n\n'
            '$importPolicy '
            'As marcações do Desafio de Natal e a inscrição na Fundação Técnica não são importadas. '
            'A importação também não altera definições, rotinas, XP nem treinos em curso.'
            '${isLegacy ? "\n\nO CSV antigo não tem identificadores. Evita importar os mesmos treinos também por JSON." : ""}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(preview.added == 0 ? 'Fechar' : 'Cancelar'),
            ),
            if (preview.added > 0)
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Importar treinos'),
              ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
      var changedDuringPreview = false;
      await _changeTraining((next) {
        // Do not apply a preview against a different state. The callback runs
        // in the same queue as the normal history, XP and deletion writes.
        if (!identical(_training, inspectedState)) {
          changedDuringPreview = true;
          return null;
        }
        return TrainingState(
          history: List.of(preview.history),
          natalDone: next.natalDone,
          gamification: next.gamification,
          legacyRecoveryNeeded: next.legacyRecoveryNeeded,
          draftGeneration: next.draftGeneration,
          foundation: next.foundation,
        );
      });
      _notice(changedDuringPreview
          ? 'O histórico mudou. Abre o ficheiro de novo para rever a importação.'
          : '${preview.added} novos treinos importados.');
    } on Object catch (error) {
      _notice(_backupError(error));
    } finally {
      if (mounted) setState(() => _historyTransferBusy = false);
    }
  }

  bool _holdingWorkoutScreen = false;

  void _applyWakelock() {
    final active = _loaded && _tabIndex == 1 && _settings.keepScreenOn;
    if (active == _holdingWorkoutScreen) return;
    _holdingWorkoutScreen = active;
    ScreenAwake.set(ScreenAwakeScope.workout, active);
  }

  @override
  void dispose() {
    if (_holdingWorkoutScreen) {
      ScreenAwake.set(ScreenAwakeScope.workout, false);
    }
    _workoutEntry.dispose();
    super.dispose();
  }

  Future<void> _startFromDashboard() async {
    final workout = _workoutKey.currentState;
    if (_history.isNotEmpty || workout == null || !workout.canStartQuickly) {
      _selectTab(1);
      if (_workoutEntry.value == WorkoutEntryStatus.recoverable) {
        workout?.resumeFromDashboard();
      }
      return;
    }
    final mode = await showModalBottomSheet<CountingMode>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('A primeira flexão',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text(
                  'Escolhe como contar. O treino só começa na primeira flexão registada.'),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, CountingMode.manual),
                icon: const Icon(Icons.touch_app_outlined),
                label:
                    const Text('Contar por toque', textAlign: TextAlign.center),
              ),
              if (workout.canQuickStartCamera) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context, CountingMode.camera),
                  icon: const Icon(Icons.center_focus_weak),
                  label: const Text('Testar enquadramento',
                      textAlign: TextAlign.center),
                ),
                const SizedBox(height: 6),
                const Text(
                    'Experimenta a câmara de lado. Nada conta até escolheres começar.'),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted || mode == null || _tabIndex != 0) return;
    _selectTab(1);
    // Make the counter visible before scrolling it or pushing the camera.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _tabIndex != 1 ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      unawaited(_workoutKey.currentState?.quickStart(mode));
    });
  }

  Future<void> _openRoutine(PushUpRoutine routine) async {
    if ((_activeRoutine.id != routine.id ||
            !listEquals(_activeRoutine.sets, routine.sets)) &&
        _workoutKey.currentState?.hasActiveSession == true) {
      if (!await _workoutKey.currentState!.confirmDiscard()) return;
    }
    if (!mounted) return;
    setState(() {
      _activeRoutine = routine;
      _tabIndex = 1;
      _lastPrimaryTab = 1;
    });
    _applyWakelock();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return Scaffold(
        body: Center(
          child: _loadFailed
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _preferenceRecovery == null
                            ? 'Não foi possível ler os dados do treino. Nenhum dado foi alterado.'
                            : 'A cópia local das preferências não pôde ser lida. Nenhum treino foi alterado.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () {
                          setState(() => _loadFailed = false);
                          _initData();
                        },
                        child: const Text('Tentar novamente'),
                      ),
                      if (_preferenceRecovery != null)
                        TextButton(
                          onPressed: _confirmPreferenceRecovery,
                          child: const Text('Recuperar preferências'),
                        ),
                    ],
                  ),
                )
              : const CircularProgressIndicator(
                  semanticsLabel: 'A carregar treinos',
                ),
        ),
      );
    }
    final screens = [
      ValueListenableBuilder(
        valueListenable: _workoutEntry,
        builder: (context, status, _) => DashboardScreen(
          history: _history,
          plans: kTrainingPlans,
          challenges: kPushUpChallenges,
          gamification: _gamification,
          foundation: _training.foundation,
          onOpenFoundation: () => _selectTab(3),
          onStartWorkout: _startFromDashboard,
          workoutActionLabel: switch (status) {
            WorkoutEntryStatus.recoverable => 'Retomar treino',
            WorkoutEntryStatus.active => 'Continuar treino',
            WorkoutEntryStatus.checkDraft => 'Verificar treino',
            _ => 'Treinar',
          },
          onStartPlan: (plan) => plan.id == FoundationEnrollment.planId
              ? _selectTab(3)
              : _openRoutine(plan.starterRoutine),
        ),
      ),
      WorkoutScreen(
        key: _workoutKey,
        activeRoutine: _activeRoutine,
        routines: _routines.where((routine) => !routine.archived).toList(),
        settings: _settings,
        feedback: _feedback,
        onSelectRoutine: (r) => setState(() => _activeRoutine = r),
        onPersistWorkout: _persistWorkout,
        draftStore: _draftStore,
        draftGeneration: _training.draftGeneration,
        onEntryStatusChanged: (value) => _workoutEntry.value = value,
        wallClock: widget.workoutWallClock,
        clock: widget.workoutClock,
      ),
      NatalScreen(
        natalDone: _natalDone,
        doubleSession: _settings.doubleSessionNatal,
        onToggleDouble: (v) {
          setState(() => _settings.doubleSessionNatal = v);
          _savePreferences(settings: true);
        },
        onToggleDone: (key, v) => _tryChangeTraining((next) {
          next.natalDone[key] = v;
          return next;
        }),
        onStartDay: (plan, slot) {
          final slotLabel = _settings.doubleSessionNatal
              ? (slot == 'manha' ? ' (07h)' : ' (18h)')
              : '';
          _openRoutine(
            PushUpRoutine(
              id: 'natal_${plan.day}_$slot',
              name: 'Desafio Natal — ${plan.label}$slotLabel',
              sets: plan.sets,
              restSeconds: _settings.restSeconds,
              description: plan.note,
              natalKey: '${plan.day}_$slot',
            ),
          );
        },
      ),
      RoutinesScreen(
        routines: _routines,
        plans: kTrainingPlans,
        challenges: kPushUpChallenges,
        onStartRoutine: _openRoutine,
        onChangeRoutines: (routines) {
          setState(() => _routines = routines);
          _savePreferences(settings: false);
        },
        gamification: _gamification,
        history: _history,
        foundation: _training.foundation,
        onEnrollFoundation: (date, lighter) => _changeTraining((next) {
          if (next.foundation != null && !next.foundation!.isComplete)
            return null;
          next.foundation = FoundationEnrollment.create(date, lighter);
          return next;
        }),
        onCompleteChallenge: _claimChallenge,
      ),
      StatsScreen(
        history: _history,
        buildCsv: () => _storage.buildCsv(_history),
        onDeleteRecord: _deleteHistoryRecord,
      ),
      SettingsScreen(
        settings: _settings,
        onExportHistory: TrainingBackupFiles.supported && !_historyTransferBusy
            ? _exportHistory
            : null,
        onImportHistory: TrainingBackupFiles.supported && !_historyTransferBusy
            ? _importHistory
            : null,
        onExportPreferences:
            TrainingBackupFiles.supported && !_historyTransferBusy
                ? _exportPreferences
                : null,
        historyTransferAvailable: TrainingBackupFiles.supported,
        historyTransferBusy: _historyTransferBusy,
        onChanged: () {
          setState(() {});
          _savePreferences(settings: true);
          _applyWakelock();
        },
        onClearHistory: _clearHistory,
      ),
      const GuideScreen(),
    ];

    final secondary = !_primaryTabs.contains(_tabIndex);
    return PopScope(
      canPop: !secondary,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && secondary) _selectTab(_lastPrimaryTab);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (_tabIndex) {
            2 => 'Desafio de Natal',
            5 => 'Ajustes',
            6 => 'Guia',
            _ => 'Flexões Pro',
          }),
          leading: secondary
              ? BackButton(onPressed: () => _selectTab(_lastPrimaryTab))
              : null,
          actions: [
            PopupMenuButton<int>(
              tooltip: 'Mais opções',
              onSelected: _selectTab,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 2,
                  child: ListTile(
                    leading: Icon(Icons.calendar_month),
                    title: Text('Desafio de Natal'),
                  ),
                ),
                PopupMenuItem(
                  value: 6,
                  child: ListTile(
                    leading: Icon(Icons.menu_book),
                    title: Text('Guia de treino'),
                  ),
                ),
                PopupMenuItem(
                  value: 5,
                  child: ListTile(
                    leading: Icon(Icons.tune),
                    title: Text('Ajustes'),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: _tabIndex != 1,
              child: ExcludeFocus(
                excluding: _tabIndex != 1,
                child: TickerMode(enabled: _tabIndex == 1, child: screens[1]),
              ),
            ),
            if (_tabIndex != 1) screens[_tabIndex],
          ],
        ),
        bottomNavigationBar: secondary
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                child: Align(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 570),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(27),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(1),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(26),
                          child: NavigationBar(
                            height: 68,
                            labelBehavior:
                                MediaQuery.textScalerOf(context).scale(12) > 18
                                    ? NavigationDestinationLabelBehavior
                                        .onlyShowSelected
                                    : NavigationDestinationLabelBehavior
                                        .alwaysShow,
                            selectedIndex: _primaryTabs.indexOf(_tabIndex),
                            onDestinationSelected: (index) =>
                                _selectTab(_primaryTabs[index]),
                            destinations: const [
                              NavigationDestination(
                                icon: Icon(Icons.space_dashboard_outlined),
                                label: 'Hoje',
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.touch_app),
                                label: 'Treino',
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.bar_chart),
                                label: 'Progresso',
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.layers),
                                label: 'Planos',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
