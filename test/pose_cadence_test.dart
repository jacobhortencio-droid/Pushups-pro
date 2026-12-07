import 'package:flexoes_pro/core/workout/pose_cadence.dart';
import 'package:flexoes_pro/core/workout/push_up_pose_counter.dart';
import 'package:flutter_test/flutter_test.dart';

const _angles = [172.0, 122.0, 120.0, 91.0, 136.0, 141.0, 172.0];

({int counted, PoseCadenceEstimate? estimate}) _track({
  List<double> angles = _angles,
  List<int> at = const [0, 100, 200, 300, 400, 500, 600],
  int? lowerConfidence,
  int? lost,
  int? switchArm,
  int? resetAt,
}) {
  final counter = PushUpPoseCounter();
  final observer = PoseCadenceObserver();
  var counted = 0;
  PoseCadenceEstimate? estimate;
  for (var i = 0; i < angles.length; i++) {
    if (i == resetAt) observer.reset();
    final time = DateTime.utc(2000).add(Duration(milliseconds: at[i]));
    final sample = i == lost
        ? null
        : PushUpPoseSample(
            elbowAngle: angles[i],
            bodyDeviation: 7,
            confidence: i == lowerConfidence ? .65 : .90,
            trackedArm: switchArm != null && i >= switchArm
                ? PushUpTrackedArm.right
                : PushUpTrackedArm.left,
            at: time,
          );
    final result = sample == null
        ? counter.trackingUnavailable(time)
        : counter.add(sample);
    if (result.repCompleted) {
      counted++;
    }
    estimate = observer.observe(sample, result) ?? estimate;
  }
  return (counted: counted, estimate: estimate);
}

void main() {
  test('measures completed cycle only with continuous same-side samples', () {
    final result = _track();
    expect(result.counted, 1);
    expect(result.estimate?.cycle, const Duration(milliseconds: 600));
    expect(result.estimate?.frameCount, 7);
  });

  test('uses last stable top, not rest or wall clock time', () {
    final result = _track(
      angles: [172, 172, ..._angles],
      at: [0, 200, 2000, 2100, 2200, 2300, 2400, 2500, 2600],
    );
    expect(result.counted, 1);
    expect(result.estimate?.cycle, const Duration(milliseconds: 600));
    expect(result.estimate?.frameCount, 7);
  });

  test('preserves the rep when continuity or evidence is inadequate', () {
    final conditions = [
      _track(at: [0, 100, 200, 500, 600, 700, 800]),
      _track(at: [0, 100, 200, 300, 400, 400, 600]),
      _track(lowerConfidence: 2),
      _track(switchArm: 3),
      _track(lost: 2),
      _track(resetAt: 3),
      _track(angles: [172, 90, 172], at: [0, 160, 320]),
    ];
    for (final result in conditions) {
      expect(result.counted, 1, reason: 'counting stays unchanged');
      expect(result.estimate, isNull, reason: 'timing is withheld');
    }
  });

  test('a long hold is not reported as regular cadence', () {
    final result = _track(
      angles: [
        172,
        122,
        120,
        91,
        ...List.filled(59, 91.0),
        136,
        141,
        172,
      ],
      at: List.generate(66, (i) => i * 200),
    );
    expect(result.counted, 1);
    expect(result.estimate, isNull);
  });
}
