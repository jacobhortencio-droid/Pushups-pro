import 'dart:ui';

import 'package:flexoes_pro/core/workout/pose_framing_advice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

PoseLandmark _point(PoseLandmarkType type, double x, double y,
        {double likelihood = .9}) =>
    PoseLandmark(type: type, x: x, y: y, z: 0, likelihood: likelihood);

Pose _pose({
  double shoulder = 120,
  double span = 145,
  double drift = 0,
  double wrist = 126,
  double confidence = .9,
}) {
  final points = [
    _point(PoseLandmarkType.leftShoulder, shoulder, 130),
    _point(PoseLandmarkType.leftElbow, shoulder, 155),
    _point(PoseLandmarkType.leftWrist, wrist, 187, likelihood: confidence),
    _point(PoseLandmarkType.leftHip, shoulder + span, 130 + drift),
  ];
  return Pose(landmarks: {for (final point in points) point.type: point});
}

PoseFramingAdvice _advice(Pose? pose,
        {Size frame = const Size(640, 360),
        InputImageRotation rotation = InputImageRotation.rotation0deg}) =>
    PoseFramingAdvice.estimate(
      pose,
      InputImageMetadata(
        size: frame,
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: frame.width.toInt(),
      ),
      maximumTorsoTilt: 35,
    );

void main() {
  test('separa pose ausente, pontos incertos e posição válida', () {
    expect(_advice(null), PoseFramingAdvice.noBody);
    expect(_advice(_pose(confidence: .2)), PoseFramingAdvice.incomplete);
    expect(_advice(_pose(wrist: double.nan)), PoseFramingAdvice.incomplete);
    expect(_advice(_pose()), PoseFramingAdvice.ready);
  });

  test('separa distância aparente, margem e tronco inclinado', () {
    expect(_advice(_pose(span: 40)), PoseFramingAdvice.small);
    expect(_advice(_pose(wrist: -10)), PoseFramingAdvice.nearEdge);
    expect(_advice(_pose(wrist: 625)), PoseFramingAdvice.nearEdge);
    expect(_advice(_pose(span: 70, drift: 125)), PoseFramingAdvice.adjustSide);
  });

  test('rotação muda os limites; ao espelhar mantém a mesma orientação', () {
    final nearRight = _pose(shoulder: 300, span: 90, wrist: 320);
    expect(_advice(nearRight), PoseFramingAdvice.ready);
    expect(_advice(nearRight, rotation: InputImageRotation.rotation90deg),
        PoseFramingAdvice.nearEdge);
    expect(_advice(nearRight, rotation: InputImageRotation.rotation270deg),
        PoseFramingAdvice.nearEdge);
    expect(_advice(_pose(shoulder: 520, span: -145, wrist: 514)),
        PoseFramingAdvice.ready);
  });

  test('um braço bem enquadrado é suficiente', () {
    final pose = _pose(wrist: 1);
    final good = [
      _point(PoseLandmarkType.rightShoulder, 145, 135),
      _point(PoseLandmarkType.rightElbow, 153, 160),
      _point(PoseLandmarkType.rightWrist, 157, 192),
      _point(PoseLandmarkType.rightHip, 285, 143),
    ];
    final both = Pose(landmarks: {
      ...pose.landmarks,
      for (final point in good) point.type: point,
    });
    expect(_advice(both), PoseFramingAdvice.ready);
  });

  test('exige três amostras consistentes e esquece estado ao reiniciar', () {
    final stable = StableFramingAdvice();
    expect(stable.update(PoseFramingAdvice.small), isFalse);
    expect(stable.update(PoseFramingAdvice.small), isFalse);
    expect(stable.current, isNull);
    expect(stable.update(PoseFramingAdvice.small), isTrue);
    expect(stable.update(PoseFramingAdvice.nearEdge), isFalse);
    expect(stable.update(PoseFramingAdvice.ready), isFalse);
    expect(stable.update(PoseFramingAdvice.nearEdge), isFalse);
    expect(stable.current, PoseFramingAdvice.small);
    stable.reset();
    expect(stable.current, isNull);
    expect(stable.update(PoseFramingAdvice.nearEdge), isFalse);
  });
}
