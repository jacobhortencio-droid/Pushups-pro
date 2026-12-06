package io.flutter.plugins.camera.media;

import java.nio.ByteBuffer;

/** Runs the shipped numeric conversion with synthetic planes only. */
public final class AnalysisNv21HostChecks {
  public static void main(String[] args) {
    assertTrue(AnalysisNv21.shouldReduce(1280, 720), "expected 720p reduction");
    assertTrue(AnalysisNv21.shouldReduce(720, 1280), "portrait expected");
    assertTrue(!AnalysisNv21.shouldReduce(640, 480), "preserve small source");
    assertTrue(!AnalysisNv21.shouldReduce(1282, 720), "preserve even chroma output");
    assertTrue(!AnalysisNv21.shouldReduce(1280, 716), "protect short model edge");
    assertTrue(!AnalysisNv21.shouldReduce(Integer.MAX_VALUE - 3, 720), "protect allocation");
    planarHd();
    interleavedPortrait();
    System.out.println("PASS analysis resolution, planar and interleaved NV21, fallback");
  }

  private static void planarHd() {
    int w = 1280;
    int h = 720;
    ByteBuffer y = plane(w, h, w + 18, 1, 7, 255);
    ByteBuffer u = plane(w / 2, h / 2, w / 2 + 4, 1, 3, 56);
    ByteBuffer v = plane(w / 2, h / 2, w / 2 + 6, 1, 5, 201);
    int pos = y.position();
    y.put(pos, (byte) 0);
    y.put(pos + 1, (byte) 200);
    y.put(pos + w + 18, (byte) 100);
    y.put(pos + w + 19, (byte) 220);
    byte[] result = AnalysisNv21.reduce(
        w, h, new AnalysisNv21.Plane(y, w + 18, 1),
        new AnalysisNv21.Plane(u, w / 2 + 4, 1),
        new AnalysisNv21.Plane(v, w / 2 + 6, 1));
    int luma = 640 * 360;
    assertTrue(result.length == 345600, "exact payload");
    assertTrue((result[0] & 255) == 130, "2x2 average");
    assertTrue((result[luma - 1] & 255) == 255, "last luma sample");
    assertTrue((result[luma] & 255) == 201, "V follows luma");
    assertTrue((result[luma + 1] & 255) == 56, "U follows V");
    assertTrue(y.position() == 7 && u.position() == 3 && v.position() == 5, "no view mutation");
    u.limit(u.limit() - 1);
    assertTrue(AnalysisNv21.reduce(
        w, h, new AnalysisNv21.Plane(y, w + 18, 1),
        new AnalysisNv21.Plane(u, w / 2 + 4, 1),
        new AnalysisNv21.Plane(v, w / 2 + 6, 1)) == null, "truncated fallback");
  }

  private static void interleavedPortrait() {
    int w = 720;
    int h = 1280;
    int stride = w + 12;
    int last = (h / 2 - 1) * stride + w;
    ByteBuffer uv = ByteBuffer.allocateDirect(last);
    for (int row = 0; row < h / 2; row++) {
      for (int col = 0; col < w / 2; col++) {
        uv.put(row * stride + col * 2, (byte) 220);
        uv.put(row * stride + col * 2 + 1, (byte) 70);
      }
    }
    ByteBuffer y = plane(w, h, w, 1, 0, 163);
    ByteBuffer u = uv.asReadOnlyBuffer();
    u.position(1);
    ByteBuffer v = uv.asReadOnlyBuffer();
    v.limit(last - 1);
    byte[] result = AnalysisNv21.reduce(
        w, h, new AnalysisNv21.Plane(y, w, 1),
        new AnalysisNv21.Plane(u, stride, 2),
        new AnalysisNv21.Plane(v, stride, 2));
    assertTrue(result.length == 345600, "portrait payload");
    assertTrue((result[result.length - 2] & 255) == 220, "final V");
    assertTrue((result[result.length - 1] & 255) == 70, "final U");
    assertTrue(u.position() == 1 && v.limit() == last - 1, "unchanged aliased views");
  }

  private static ByteBuffer plane(int w, int h, int stride, int pixel, int start, int value) {
    ByteBuffer buffer = ByteBuffer.allocate(start + (h - 1) * stride + (w - 1) * pixel + 1);
    buffer.position(start);
    for (int row = 0; row < h; row++) {
      for (int col = 0; col < w; col++) {
        buffer.put(start + row * stride + col * pixel, (byte) value);
      }
    }
    return buffer;
  }

  private static void assertTrue(boolean condition, String message) {
    if (!condition) throw new AssertionError(message);
  }
}
