import 'package:flutter/material.dart';

import '../../models/routine_limits.dart';
import '../theme/app_theme.dart';

/// Checks the actual reps recorded before committing the immutable session.
/// Cancel returns null and leaves the workout untouched.
Future<List<int>?> showSessionReview(
  BuildContext context, {
  required String name,
  required List<int> reps,
  required String source,
  required String duration,
}) =>
    showDialog<List<int>>(
      context: context,
      builder: (context) => SessionReview(
        name: name,
        reps: reps,
        source: source,
        duration: duration,
      ),
    );

class SessionReview extends StatefulWidget {
  final String name;
  final List<int> reps;
  final String source;
  final String duration;

  const SessionReview({
    super.key,
    required this.name,
    required this.reps,
    required this.source,
    required this.duration,
  });

  @override
  State<SessionReview> createState() => _SessionReviewState();
}

class _SessionReviewState extends State<SessionReview> {
  late final _reps = List<int>.of(widget.reps);
  late final _controllers = [
    for (final rep in _reps) TextEditingController(text: '$rep'),
  ];
  late final _valid = List<bool>.filled(_reps.length, true);

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _update(int index, String input) {
    final value = int.tryParse(input);
    final valid =
        value != null && value >= 1 && value <= RoutineLimits.maxRepsPerSet;
    setState(() {
      _valid[index] = valid;
      if (valid) _reps[index] = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme;
    final valid = _valid.every((entry) => entry) && _reps.isNotEmpty;
    return AlertDialog(
      scrollable: true,
      title: const Text('Rever treino'),
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.name, style: title.titleLarge),
            const SizedBox(height: 4),
            Text('${widget.source} · ${widget.duration}'),
            const SizedBox(height: 12),
            Text(
              valid
                  ? '${_reps.fold(0, (sum, reps) => sum + reps)} repetições'
                  : 'Verifica os valores das séries.',
              style: title.titleMedium?.copyWith(color: AppColors.mint),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _reps.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: TextField(
                  controller: _controllers[i],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Série ${i + 1}',
                    errorText: _valid[i]
                        ? null
                        : 'Entre 1 e ${RoutineLimits.maxRepsPerSet}',
                    helperText: _valid[i] && _reps[i] != widget.reps[i]
                        ? 'Contagem original: ${widget.reps[i]}'
                        : null,
                  ),
                  onChanged: (value) => _update(i, value),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Continuar treino'),
        ),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, List<int>.unmodifiable(_reps))
              : null,
          child: const Text('Guardar treino'),
        ),
      ],
    );
  }
}
