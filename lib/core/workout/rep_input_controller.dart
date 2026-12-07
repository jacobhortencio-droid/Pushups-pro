import 'touch_counter_controller.dart';

enum RepInputSource { manual, camera }

/// Deduplicates a movement across input sources after the UI checks whether
/// that source is currently allowed. Camera-to-camera timing belongs to the
/// pose detector, not the manual anti-double-touch setting.
class RepInputController {
  static const _sourceSwitchGap = Duration(milliseconds: 300);

  final _touch = TouchCounterController();
  ({DateTime at, RepInputSource source})? _last;

  bool tryAccept(RepInputSource source, DateTime at,
      {required int cooldownMs}) {
    final last = _last;
    if (last != null &&
        source != last.source &&
        at.difference(last.at) < _sourceSwitchGap) {
      return false;
    }
    if (source == RepInputSource.manual) {
      _touch.cooldownMs = cooldownMs;
      if (!_touch.tryRegister(at: at)) return false;
    }
    _last = (at: at, source: source);
    return true;
  }

  void reset() {
    _touch.reset();
    _last = null;
  }
}
