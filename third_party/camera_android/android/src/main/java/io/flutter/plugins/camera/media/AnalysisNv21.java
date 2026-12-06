// Flexões Pro: local analysis transport, independent of the preview surface.
package io.flutter.plugins.camera.media;

import java.nio.ByteBuffer;

/** A 2x2 box filter on supported YUV420 layouts, packed directly into a smaller NV21 array. */
final class AnalysisNv21 {
  private AnalysisNv21() {}

  static boolean shouldReduce(int width, int height) {
    // Keep even output dimensions, full frame, same aspect, and at least
    // 480x360 (either orientation) for the input to the pose model.
    return width > 0
        && height > 0
        && width % 4 == 0
        && height % 4 == 0
        && Math.max(width, height) >= 960
        && Math.min(width, height) >= 720
        && (long) width * height <= 4096L * 4096;
  }

  static final class Plane {
    final ByteBuffer buffer;
    final int rowStride;
    final int pixelStride;

    Plane(ByteBuffer buffer, int rowStride, int pixelStride) {
      this.buffer = buffer;
      this.rowStride = rowStride;
      this.pixelStride = pixelStride;
    }

    boolean valid(int width, int height) {
      if (buffer == null || rowStride <= 0 || pixelStride <= 0) return false;
      long rowBytes = (long) (width - 1) * pixelStride + 1;
      return rowBytes <= rowStride
          && (long) (height - 1) * rowStride + rowBytes <= buffer.remaining();
    }
  }

  /**
   * Returns null when original-size conversion should be used. The caller
   * retains ownership of the planes; get(index) does not move their positions.
   */
  static byte[] reduce(int width, int height, Plane y, Plane u, Plane v) {
    if (!shouldReduce(width, height)
        || !y.valid(width, height)
        || !u.valid(width / 2, height / 2)
        || !v.valid(width / 2, height / 2)) {
      return null;
    }
    int outW = width / 2;
    int outH = height / 2;
    int luma = outW * outH;
    byte[] out = new byte[luma + luma / 2];
    copyAveraged(y, outW, outH, out, 0, 1);
    copyAveraged(v, outW / 2, outH / 2, out, luma, 2);
    copyAveraged(u, outW / 2, outH / 2, out, luma + 1, 2);
    return out;
  }

  private static void copyAveraged(
      Plane plane, int width, int height, byte[] output, int index, int step) {
    final int stride = plane.rowStride;
    final int pixel = plane.pixelStride;
    final ByteBuffer bytes = plane.buffer;
    final int start = bytes.position();
    for (int row = 0; row < height; row++) {
      int top = start + 2 * row * stride;
      int bottom = top + stride;
      for (int col = 0; col < width; col++) {
        int value = (bytes.get(top) & 255) + (bytes.get(top + pixel) & 255)
            + (bytes.get(bottom) & 255) + (bytes.get(bottom + pixel) & 255);
        output[index] = (byte) ((value + 2) / 4);
        index += step;
        top += 2 * pixel;
        bottom += 2 * pixel;
      }
    }
  }
}
