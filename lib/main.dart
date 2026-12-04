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

  int _tabIndex = 0;
  AppSettings _settings = AppSettings();
  List<PushUpRoutine> _routines = List<PushUpRoutine>.from(kDefaultRoutines);
  List<WorkoutRecord> _history = [];
  Map<String, bool> _natalDone = {};
  GamificationState _gamification = GamificationState();
  late PushUpRoutine _activeRoutine;

  @override
  void initState() {
    super.initState();
    _activeRoutine = _routines.first;
    _initData();
  }

  Future<void> _initData() async {
    final settings = await _storage.loadSettings();
    final routines = await _storage.loadRoutines();
    final history = await _storage.loadHistory();
    final natalDone = await _storage.loadNatalDone();
    final gamification = await _storage.loadGamification();

    if (!mounted) return;
    setState(() {
      _settings = settings;
      _routines = routines;
      _history = history;
      _natalDone = natalDone;
      _gamification = gamification;
      _activeRoutine = _routines.first;
    });
    _applyWakelock();
  }

  Future<void> _applyWakelock() async {
    // A integração nativa WakeLock será ativada na fase de plataforma.
    // A preferência continua guardada para não alterar o contrato da UI.
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      DashboardScreen(
        history: _history,
        plans: kTrainingPlans,
        challenges: kPushUpChallenges,
        gamification: _gamification,
        hydrationMl: 2200,
        onStartWorkout: () => setState(() => _tabIndex = 1),
        onStartPlan: (plan) => setState(() {
          _activeRoutine = plan.starterRoutine;
          _tabIndex = 1;
        }),
      ),
      WorkoutScreen(
        activeRoutine: _activeRoutine,
        routines: _routines,
        settings: _settings,
        feedback: _feedback,
        onSelectRoutine: (r) => setState(() => _activeRoutine = r),
        onFinishWorkout: (setsCompleted, totalReps, durationSec) {
          final today = DateTime.now().toIso8601String().substring(0, 10);
          setState(() {
            _history.insert(
              0,
              WorkoutRecord(
                id: 'wk_${DateTime.now().millisecondsSinceEpoch}',
                dateISO: today,
                routineName: _activeRoutine.name,
                setsCompleted: setsCompleted,
                totalReps: totalReps,
                durationSec: durationSec,
                bodyPart: _settings.bodyPart.name,
              ),
            );
            if (_activeRoutine.natalKey != null) {
              _natalDone[_activeRoutine.natalKey!] = true;
            }
            _gamification.registerWorkout(DateTime.now());
          });
          _storage.saveHistory(_history);
          _storage.saveNatalDone(_natalDone);
          _storage.saveGamification(_gamification);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content:
                    Text('Treino concluído! $totalReps flexões guardadas.')),
          );
        },
      ),
      NatalScreen(
        natalDone: _natalDone,
        doubleSession: _settings.doubleSessionNatal,
        onToggleDouble: (v) {
          setState(() => _settings.doubleSessionNatal = v);
          _storage.saveSettings(_settings);
        },
        onToggleDone: (key, v) {
          setState(() => _natalDone[key] = v);
          _storage.saveNatalDone(_natalDone);
        },
        onStartDay: (plan, slot) {
          final slotLabel = _settings.doubleSessionNatal
              ? (slot == 'manha' ? ' (07h)' : ' (18h)')
              : '';
          setState(() {
            _activeRoutine = PushUpRoutine(
              id: 'natal_${plan.day}_$slot',
              name: 'Desafio Natal — ${plan.label}$slotLabel',
              sets: plan.sets,
              restSeconds: _settings.restSeconds,
              description: plan.note,
              natalKey: '${plan.day}_$slot',
            );
            _tabIndex = 1;
          });
        },
      ),
      RoutinesScreen(
        routines: _routines,
        plans: kTrainingPlans,
        challenges: kPushUpChallenges,
        onStartRoutine: (r) => setState(() {
          _activeRoutine = r;
          _tabIndex = 1;
        }),
        onAddRoutine: (r) {
          setState(() => _routines.add(r));
          _storage.saveRoutines(_routines);
        },
        onDeleteRoutine: (id) {
          setState(() => _routines.removeWhere((r) => r.id == id));
          _storage.saveRoutines(_routines);
        },
        gamification: _gamification,
        onCompletePlan: (id) {
          setState(() => _gamification.completePlan(id));
          _storage.saveGamification(_gamification);
        },
        onCompleteChallenge: (id) {
          setState(() => _gamification.completeChallenge(id));
          _storage.saveGamification(_gamification);
        },
      ),
      StatsScreen(
        history: _history,
        csvContent: _storage.buildCsv(_history),
        onDeleteRecord: (id) {
          setState(() => _history.removeWhere((h) => h.id == id));
          _storage.saveHistory(_history);
        },
      ),
      SettingsScreen(
        settings: _settings,
        onChanged: () {
          setState(() {});
          _storage.saveSettings(_settings);
          _applyWakelock();
        },
        onClearHistory: () {
          setState(() {
            _history.clear();
            _natalDone.clear();
          });
          _storage.saveHistory(_history);
          _storage.saveNatalDone(_natalDone);
        },
      ),
      const GuideScreen(),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Flexões Pro')),
      body: screens[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.space_dashboard_outlined), label: 'Resumo'),
          NavigationDestination(icon: Icon(Icons.touch_app), label: 'Treino'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month), label: 'Natal'),
          NavigationDestination(icon: Icon(Icons.layers), label: 'Planos'),
          NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Stats'),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Ajustes'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'Guia'),
        ],
      ),
    );
  }
}
