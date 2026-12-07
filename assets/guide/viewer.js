const viewer = document.getElementById('guide');
function report(status) {
  window.flutter_inappwebview.callHandler('guideStatus', status).catch(() => {});
}
viewer.addEventListener('load', () => report('ready'), {once: true});
viewer.addEventListener('error', () => report('error'));
window.guide3D = {
  orbit(theta, phi, radius) {
    viewer.cameraOrbit = `${theta}deg ${phi}deg ${radius}%`;
  },
  play(clip, repeats) {
    if (!viewer.availableAnimations.includes(clip)) {
      report('error');
      return;
    }
    viewer.pause();
    viewer.animationName = clip;
    viewer.currentTime = 0;
    viewer.play({repetitions: repeats});
  },
  pause() { viewer.pause(); },
  stop() {
    viewer.pause();
    viewer.currentTime = 0;
  },
};

async function start() {
  if (!window.flutter_inappwebview?.callHandler) {
    await new Promise(resolve => window.addEventListener(
      'flutterInAppWebViewPlatformReady', resolve, {once: true},
    ));
  }
  try {
    await import('/engine.js');
    await customElements.whenDefined('model-viewer');
    viewer.setAttribute('src', '/model.glb');
  } catch (_) {
    report('error');
  }
}
start();
