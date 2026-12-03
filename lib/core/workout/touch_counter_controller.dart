class TouchCounterController {
  int cooldownMs;
  DateTime _lastAccepted = DateTime.fromMillisecondsSinceEpoch(0);

  TouchCounterController({this.cooldownMs = 600});

  bool tryRegister({DateTime? at}) {
    final now = at ?? DateTime.now();
    if (now.difference(_lastAccepted).inMilliseconds < cooldownMs) return false;
    _lastAccepted = now;
    return true;
  }

  void reset() => _lastAccepted = DateTime.fromMillisecondsSinceEpoch(0);
}
