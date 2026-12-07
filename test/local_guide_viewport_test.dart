import 'package:flexoes_pro/core/widgets/local_guide_viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _GuideBundle extends CachingAssetBundle {
  final reads = <String>[];
  bool missing = false;

  @override
  Future<ByteData> load(String key) async {
    reads.add(key);
    if (missing) throw FlutterError('Missing test asset');
    final data = Uint8List.fromList([0, 17, 32, 0]);
    return ByteData.sublistView(data, 1, 3);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const base = 'https://flex-guide.invalid';
  const model = 'assets/models/push_up_wall.glb';
  const resources = Guide3DResources(model);

  test('only fixed resources and the per-view model are served', () async {
    final bundle = _GuideBundle();
    const routes = {
      '/index.html': ('assets/guide/viewer.html', 'text/html'),
      '/viewer.css': ('assets/guide/viewer.css', 'text/css'),
      '/viewer.js': ('assets/guide/viewer.js', 'text/javascript'),
      '/engine.js': (
        'packages/flutter_3d_controller/assets/model_viewer.min.js',
        'text/javascript'
      ),
      '/model.glb': (model, 'model/gltf-binary'),
    };
    for (final entry in routes.entries) {
      final response =
          await resources.intercept('$base${entry.key}', 'GET', bundle: bundle);
      expect(response.statusCode, 200);
      expect(response.contentType, entry.value.$2);
      expect(response.data, [17, 32]);
      expect(response.headers?['Content-Security-Policy'],
          contains("default-src 'none'"));
      expect(response.headers?['Cache-Control'], 'no-store');
    }
    expect(bundle.reads, routes.values.map((entry) => entry.$1));
  });

  test('the production bundle actually includes the page, engine and wall',
      () async {
    for (final path in [
      '/index.html',
      '/viewer.css',
      '/viewer.js',
      '/engine.js',
      '/model.glb'
    ]) {
      final response = await resources.intercept('$base$path', 'GET');
      expect(response.statusCode, 200, reason: path);
      expect(response.data, isNotEmpty, reason: path);
      if (path == '/model.glb') {
        expect(response.data!.take(4), 'glTF'.codeUnits);
      }
    }
  });

  test('other origins, queries, ports and methods never read assets', () async {
    final bundle = _GuideBundle();
    const denied = [
      ('file:///assets/models/push_up_wall.glb', 'GET'),
      ('http://flex-guide.invalid/index.html', 'GET'),
      ('$base:443/index.html', 'GET'),
      ('$base/model.glb?url=https://example.com', 'GET'),
      ('$base/not-packaged', 'GET'),
      ('$base/model.glb', 'POST'),
      ('$base/index.html', null),
      ('https://example.com/model.glb', 'GET'),
    ];
    for (final (url, method) in denied) {
      final response = await resources.intercept(url, method, bundle: bundle);
      expect(response.statusCode, 403);
      expect(response.data, isEmpty);
    }
    expect(bundle.reads, isEmpty);
  });

  test('missing bundled asset produces a closed response', () async {
    final bundle = _GuideBundle()..missing = true;
    final response =
        await resources.intercept('$base/model.glb', 'GET', bundle: bundle);
    expect(response.statusCode, 404);
    expect(response.data, isEmpty);
  });
}
