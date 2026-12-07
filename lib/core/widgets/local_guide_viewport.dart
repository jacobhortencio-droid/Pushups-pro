import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// One connection per viewport, invalidated before its platform view is removed.
class Guide3DController {
  Future<void> Function(String)? _evaluate;
  VoidCallback? _onError;

  void setCameraOrbit(double theta, double phi, double radius) =>
      _send('orbit', [theta, phi, radius]);

  void playAnimation({required String animationName, required int loopCount}) =>
      _send('play', [animationName, loopCount]);

  void pauseAnimation() => _send('pause', const []);

  void stopAnimation() => _send('stop', const []);

  void _send(String method, List<Object> arguments) {
    final evaluate = _evaluate;
    if (evaluate == null) return;
    final args = arguments.map(jsonEncode).join(',');
    unawaited(_evaluateCommand(evaluate, 'window.guide3D.$method($args)'));
  }

  Future<void> _evaluateCommand(
      Future<void> Function(String) evaluate, String command) async {
    try {
      await evaluate(command);
    } on Exception {
      if (identical(_evaluate, evaluate)) _onError?.call();
    }
  }

  void _disconnect() {
    _evaluate = null;
    _onError = null;
  }
}

/// Synthetic HTTPS origin: only these bundled files are served. No socket,
/// network fallback, URL redirects or arbitrary Flutter asset paths.
class Guide3DResources {
  const Guide3DResources(this.modelAsset);

  final String modelAsset;
  static final page = WebUri('https://flex-guide.invalid/index.html');

  static const _headers = {
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Content-Security-Policy': "default-src 'none'; script-src 'self'; "
        "style-src 'self' 'unsafe-inline'; connect-src 'self'; "
        "img-src 'self' data: blob:; base-uri 'none'; form-action 'none'",
  };

  Future<WebResourceResponse> intercept(
    String url,
    String? method, {
    AssetBundle? bundle,
  }) async {
    if (method != 'GET') return _response(403, 'Forbidden');
    final (asset, type) = switch (url) {
      'https://flex-guide.invalid/index.html' => (
          'assets/guide/viewer.html',
          'text/html'
        ),
      'https://flex-guide.invalid/viewer.css' => (
          'assets/guide/viewer.css',
          'text/css'
        ),
      'https://flex-guide.invalid/viewer.js' => (
          'assets/guide/viewer.js',
          'text/javascript'
        ),
      'https://flex-guide.invalid/engine.js' => (
          'packages/flutter_3d_controller/assets/model_viewer.min.js',
          'text/javascript'
        ),
      'https://flex-guide.invalid/model.glb' => (
          modelAsset,
          'model/gltf-binary'
        ),
      _ => ('', ''),
    };
    if (asset.isEmpty) return _response(403, 'Forbidden');
    try {
      final data = await (bundle ?? rootBundle).load(asset);
      return _response(200, 'OK',
          type: type,
          bytes:
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } on FlutterError {
      return _response(404, 'Not Found');
    }
  }

  static WebResourceResponse _response(
    int code,
    String reason, {
    String type = 'text/plain',
    Uint8List? bytes,
  }) =>
      WebResourceResponse(
        statusCode: code,
        reasonPhrase: reason,
        headers: _headers,
        contentType: type,
        data: bytes ?? Uint8List(0),
      );
}

class LocalGuideViewport extends StatefulWidget {
  const LocalGuideViewport({
    super.key,
    required this.controller,
    required this.modelAsset,
    required this.onLoad,
    required this.onError,
  });

  final Guide3DController controller;
  final String modelAsset;
  final VoidCallback onLoad;
  final VoidCallback onError;

  @override
  State<LocalGuideViewport> createState() => _LocalGuideViewportState();
}

class _LocalGuideViewportState extends State<LocalGuideViewport> {
  late final Guide3DResources _resources;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _resources = Guide3DResources(widget.modelAsset);
  }

  @override
  void dispose() {
    _disposed = true;
    widget.controller._disconnect();
    super.dispose();
  }

  void _fail() {
    if (!_disposed && mounted) widget.onError();
  }

  @override
  Widget build(BuildContext context) => InAppWebView(
        initialUrlRequest: URLRequest(url: Guide3DResources.page),
        initialSettings: InAppWebViewSettings(
          useShouldInterceptRequest: true,
          useShouldOverrideUrlLoading: true,
          allowFileAccess: false,
          allowContentAccess: false,
          cacheEnabled: false,
          domStorageEnabled: false,
          supportMultipleWindows: false,
        ),
        shouldOverrideUrlLoading: (_, navigation) async {
          return !_disposed &&
                  navigation.request.url.toString() ==
                      Guide3DResources.page.toString()
              ? NavigationActionPolicy.ALLOW
              : NavigationActionPolicy.CANCEL;
        },
        shouldInterceptRequest: (_, request) =>
            _resources.intercept(request.url.toString(), request.method),
        gestureRecognizers: const {
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
        onWebViewCreated: (webView) {
          if (_disposed || !mounted) return;
          widget.controller
            .._onError = _fail
            .._evaluate =
                (script) async => webView.evaluateJavascript(source: script);
          webView.addJavaScriptHandler(
            handlerName: 'guideStatus',
            callback: (arguments) {
              if (_disposed || !mounted || arguments.length != 1) return;
              switch (arguments.single) {
                case 'ready':
                  widget.onLoad();
                case 'error':
                  _fail();
              }
            },
          );
        },
        onReceivedError: (_, request, __) {
          if (request.isForMainFrame == true) _fail();
        },
      );
}
