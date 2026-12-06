/// Shared limits for custom routines and recoverable workout checkpoints.
abstract final class RoutineLimits {
  static const maxNameLength = 512;
  static const maxDescriptionLength = 4096;
  static const maxSets = 1000;
  static const maxRepsPerSet = 1000000;
  static const maxRestSeconds = 600;

  static List<int>? parseSets(String text) {
    // Accept commas and semicolons, with no silently discarded invalid set.
    final parts = text.split(RegExp(r'[,;]'));
    if (parts.length > maxSets) return null;
    final values = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part.trim());
      if (value == null || value < 1 || value > maxRepsPerSet) return null;
      values.add(value);
    }
    return values;
  }

  static int? parseRest(String text) {
    final value = int.tryParse(text.trim());
    return value != null && value >= 1 && value <= maxRestSeconds
        ? value
        : null;
  }
}
