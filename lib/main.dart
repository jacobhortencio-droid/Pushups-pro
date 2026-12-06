import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'models/workout_models.dart';
import 'screens/natal_screen.dart';
import 'screens/routines_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/stats_screen.dart';
import 'screens/workout_screen.dart';
import 'screens/guide_screen.dart';
import 'screens/dashboard_screen.dart';
import 'services/feedback_service.dart';
import 'services/storage_service.dart';
import 'services/screen_awake.dart';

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
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final StorageService _storage = StorageService();
  final FeedbackService _feedback = FeedbackService();
  final GlobalKey<WorkoutScreenState> _workoutKey = GlobalKey();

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
      final settings = await _storage.loadSettings();
      final routines = await _storage.loadRoutines();
      final training = await _storage.loadTrainingState();

      if (!mounted) return;
      setState(() {
        _settings = settings;
        _routines = routines;
        _training = training;
        _activeRoutine = _routines.firstWhere((routine) => routine.id == 'free',
            orElse: () => _routines.first);
        _loaded = true;
        _loadFailed = false;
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
    } on Object {
      if (mounted) setState(() => _loadFailed = true);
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
    TrainingState? Function(TrainingState next) transform, {
    bool clearLegacy = false,
  }) {
    final nextWrite = _trainingWrites.then((_) async {
      final next = transform(_training.copy());
      if (next == null) return;
      await _storage.saveTrainingState(next);
      if (mounted) {
        setState(() => _training = next);
      } else {
        _training = next;
      }
      if (clearLegacy) await _storage.clearLegacyTrainingState();
    });
    // A failed write must not prevent the next explicit retry.
    _trainingWrites =
        nextWrite.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return nextWrite;
  }

  Future<void> _tryChangeTraining(
    TrainingState Function(TrainingState next) transform, {
    bool clearLegacy = false,
  }) async {
    try {
      await _changeTraining(transform, clearLegacy: clearLegacy);
    } on Object {
      _notice('Não foi possível guardar todas as alterações. Tenta novamente.');
    }
  }

  Future<void> _persistWorkout(
    List<int> setsCompleted,
    int totalReps,
    int durationSec,
    String sessionId,
  ) async {
    final routine = _activeRoutine;
    final bodyPart = _settings.bodyPart.name;
    final now = DateTime.now();
    final targets = routine.sets;
    final finished = targets.isNotEmpty &&
        setsCompleted.length == targets.length &&
        List.generate(targets.length, (i) => setsCompleted[i] >= targets[i])
            .every((met) => met);
    await _changeTraining((next) {
      if (next.history.any((record) => record.id == sessionId)) return null;
      next.history.insert(
          0,
          WorkoutRecord(
            id: sessionId,
            dateISO: now.toIso8601String().substring(0, 10),
            routineName: routine.name,
            setsCompleted: List<int>.unmodifiable(setsCompleted),
            totalReps: totalReps,
            durationSec: durationSec,
            bodyPart: bodyPart,
          ));
      if (routine.natalKey != null && finished) {
        next.natalDone[routine.natalKey!] = true;
      }
      next.gamification.registerWorkout(now);
      return next;
    });
    _notice(finished || targets.isEmpty
        ? 'Treino guardado: $totalReps flexões.'
        : 'Treino parcial guardado: $totalReps flexões.');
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
    super.dispose();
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
                      const Text(
                        'Não foi possível ler os dados do treino. Nenhum dado foi alterado.',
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
      DashboardScreen(
        history: _history,
        plans: kTrainingPlans,
        challenges: kPushUpChallenges,
        gamification: _gamification,
        onStartWorkout: () => _selectTab(1),
        onStartPlan: (plan) => _openRoutine(plan.starterRoutine),
      ),
      WorkoutScreen(
        key: _workoutKey,
        activeRoutine: _activeRoutine,
        routines: _routines,
        settings: _settings,
        feedback: _feedback,
        onSelectRoutine: (r) => setState(() => _activeRoutine = r),
        onPersistWorkout: _persistWorkout,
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
        onAddRoutine: (r) {
          setState(() => _routines.add(r));
          _savePreferences(settings: false);
        },
        onDeleteRoutine: (id) {
          setState(() => _routines.removeWhere((r) => r.id == id));
          _savePreferences(settings: false);
        },
        gamification: _gamification,
        onCompletePlan: (id) => _tryChangeTraining((next) {
          next.gamification.completePlan(id);
          return next;
        }),
        onCompleteChallenge: (id) => _tryChangeTraining((next) {
          next.gamification.completeChallenge(id);
          return next;
        }),
      ),
      StatsScreen(
        history: _history,
        buildCsv: () => _storage.buildCsv(_history),
        onDeleteRecord: (id) => _tryChangeTraining((next) {
          next.history.removeWhere((record) => record.id == id);
          return next;
        }),
      ),
      SettingsScreen(
        settings: _settings,
        onChanged: () {
          setState(() {});
          _savePreferences(settings: true);
          _applyWakelock();
        },
        onClearHistory: () => _tryChangeTraining(
          (next) => TrainingState(
            history: [],
            natalDone: {},
            gamification: next.gamification,
          ),
          clearLegacy: true,
        ),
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
