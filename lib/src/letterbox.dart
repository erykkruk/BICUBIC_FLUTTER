import 'dart:math' as math;
import 'dart:typed_data';

import 'bicubic_resizer.dart';

/// Grey value Ultralytics YOLO pads letterboxed images with (`114`).
const int kLetterboxPadValue = 114;

/// Highest value one 8-bit colour channel can hold.
const int _maxChannelValue = 255;

/// Bytes per pixel of the RGB buffers the letterbox helpers work on.
const int _rgbChannels = 3;

/// Biases the centre split of an odd padding the way Ultralytics does, so the
/// extra pixel goes to the bottom / right edge.
const double _paddingRoundingBias = 0.1;

/// Where a resized image sits inside the letterbox canvas, and how to map
/// coordinates between the two.
///
/// A letterbox keeps the whole image: it scales the image to fit the
/// [targetWidth] x [targetHeight] canvas without distortion and fills the
/// rest with a solid colour. Detection models (YOLO, SSD, EfficientDet)
/// are trained on such input, and their boxes come back in canvas
/// coordinates. [toSourceRect] turns them back into coordinates of the
/// original image.
///
/// ```dart
/// final transform = BicubicResizer.computeLetterbox(
///   sourceWidth: 1280,
///   sourceHeight: 720,
///   targetWidth: 640,
///   targetHeight: 640,
/// );
/// // transform.contentWidth == 640, contentHeight == 360, padTop == 140
///
/// final box = transform.toSourceRect(100, 200, 300, 400);
/// // box == (left: 200.0, top: 120.0, right: 600.0, bottom: 520.0)
/// ```
final class LetterboxTransform {
  /// Creates a transform from its raw values.
  ///
  /// Usually obtained from [BicubicResizer.computeLetterbox] or from a
  /// letterbox result rather than built by hand.
  const LetterboxTransform({
    required this.sourceWidth,
    required this.sourceHeight,
    required this.targetWidth,
    required this.targetHeight,
    required this.contentWidth,
    required this.contentHeight,
    required this.padLeft,
    required this.padTop,
  });

  /// Width of the source image in pixels, after EXIF orientation when it was
  /// applied.
  final int sourceWidth;

  /// Height of the source image in pixels, after EXIF orientation when it was
  /// applied.
  final int sourceHeight;

  /// Width of the letterbox canvas (the model input width).
  final int targetWidth;

  /// Height of the letterbox canvas (the model input height).
  final int targetHeight;

  /// Width of the resized image inside the canvas.
  final int contentWidth;

  /// Height of the resized image inside the canvas.
  final int contentHeight;

  /// Padding columns left of the image.
  final int padLeft;

  /// Padding rows above the image.
  final int padTop;

  /// Padding columns right of the image.
  int get padRight => targetWidth - contentWidth - padLeft;

  /// Padding rows below the image.
  int get padBottom => targetHeight - contentHeight - padTop;

  /// Horizontal scale from source to canvas pixels
  /// (`contentWidth / sourceWidth`).
  double get scaleX => contentWidth / sourceWidth;

  /// Vertical scale from source to canvas pixels
  /// (`contentHeight / sourceHeight`).
  double get scaleY => contentHeight / sourceHeight;

  /// Maps a point in canvas coordinates back to source image coordinates.
  ///
  /// Points in the padding map outside the source image; they are not
  /// clamped.
  ({double x, double y}) toSourcePoint(double x, double y) => (
        x: (x - padLeft) / scaleX,
        y: (y - padTop) / scaleY,
      );

  /// Maps a box in canvas coordinates back to source image coordinates,
  /// clamped to the source image bounds.
  ///
  /// Use it on the boxes a detection model returns for a letterboxed input.
  ({double left, double top, double right, double bottom}) toSourceRect(
    double left,
    double top,
    double right,
    double bottom,
  ) {
    final topLeft = toSourcePoint(left, top);
    final bottomRight = toSourcePoint(right, bottom);
    return (
      left: topLeft.x.clamp(0.0, sourceWidth.toDouble()),
      top: topLeft.y.clamp(0.0, sourceHeight.toDouble()),
      right: bottomRight.x.clamp(0.0, sourceWidth.toDouble()),
      bottom: bottomRight.y.clamp(0.0, sourceHeight.toDouble()),
    );
  }

  /// Maps a point in source image coordinates into canvas coordinates.
  ({double x, double y}) fromSourcePoint(double x, double y) => (
        x: x * scaleX + padLeft,
        y: y * scaleY + padTop,
      );

  @override
  bool operator ==(Object other) =>
      other is LetterboxTransform &&
      other.sourceWidth == sourceWidth &&
      other.sourceHeight == sourceHeight &&
      other.targetWidth == targetWidth &&
      other.targetHeight == targetHeight &&
      other.contentWidth == contentWidth &&
      other.contentHeight == contentHeight &&
      other.padLeft == padLeft &&
      other.padTop == padTop;

  @override
  int get hashCode => Object.hash(
        sourceWidth,
        sourceHeight,
        targetWidth,
        targetHeight,
        contentWidth,
        contentHeight,
        padLeft,
        padTop,
      );

  @override
  String toString() => 'LetterboxTransform(${sourceWidth}x$sourceHeight -> '
      '${contentWidth}x$contentHeight at ($padLeft, $padTop) '
      'in ${targetWidth}x$targetHeight)';
}

/// Raw RGB pixels of a letterboxed image, with the [transform] that placed
/// the image on the canvas.
///
/// Returned by [BicubicResizer.letterboxRgb]. The bytes are interleaved RGB
/// (HWC), `transform.targetWidth * transform.targetHeight * 3` long: the
/// input format of quantized (uint8) TFLite detection models.
final class LetterboxedImage {
  /// Creates a result from its parts.
  const LetterboxedImage({required this.rgb, required this.transform});

  /// Interleaved RGB bytes of the whole canvas, padding included.
  final Uint8List rgb;

  /// Where the image sits on the canvas.
  final LetterboxTransform transform;
}

/// A normalized model tensor of a letterboxed image, with the [transform]
/// that placed the image on the canvas.
///
/// Returned by [BicubicResizer.letterboxForModel] and
/// [BicubicResizer.letterboxForModelPreset].
final class LetterboxedTensor {
  /// Creates a result from its parts.
  const LetterboxedTensor({required this.tensor, required this.transform});

  /// Normalized float tensor of the whole canvas, padding included.
  final Float32List tensor;

  /// Where the image sits on the canvas.
  final LetterboxTransform transform;
}

/// Computes where an image of [sourceWidth] x [sourceHeight] lands in a
/// [targetWidth] x [targetHeight] letterbox. See
/// [BicubicResizer.computeLetterbox].
LetterboxTransform computeLetterboxTransform({
  required int sourceWidth,
  required int sourceHeight,
  required int targetWidth,
  required int targetHeight,
  required bool allowUpscale,
  required CropAnchor anchor,
}) {
  if (sourceWidth <= 0 || sourceHeight <= 0) {
    throw ArgumentError(
      'sourceWidth and sourceHeight must be positive, '
      'got ${sourceWidth}x$sourceHeight',
    );
  }
  if (targetWidth <= 0 || targetHeight <= 0) {
    throw ArgumentError(
      'targetWidth and targetHeight must be positive, '
      'got ${targetWidth}x$targetHeight',
    );
  }

  var scale = math.min(targetWidth / sourceWidth, targetHeight / sourceHeight);
  if (!allowUpscale && scale > 1.0) {
    scale = 1.0;
  }

  final contentWidth = (sourceWidth * scale).round().clamp(1, targetWidth);
  final contentHeight = (sourceHeight * scale).round().clamp(1, targetHeight);
  final freeX = targetWidth - contentWidth;
  final freeY = targetHeight - contentHeight;

  return LetterboxTransform(
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
    contentWidth: contentWidth,
    contentHeight: contentHeight,
    padLeft: _leadingPadding(freeX, _horizontalFraction(anchor)),
    padTop: _leadingPadding(freeY, _verticalFraction(anchor)),
  );
}

int _leadingPadding(int free, double fraction) =>
    (free * fraction - _paddingRoundingBias).round().clamp(0, free);

double _horizontalFraction(CropAnchor anchor) => switch (anchor) {
      CropAnchor.topLeft ||
      CropAnchor.centerLeft ||
      CropAnchor.bottomLeft =>
        0.0,
      CropAnchor.topRight ||
      CropAnchor.centerRight ||
      CropAnchor.bottomRight =>
        1.0,
      CropAnchor.center ||
      CropAnchor.topCenter ||
      CropAnchor.bottomCenter =>
        0.5,
    };

double _verticalFraction(CropAnchor anchor) => switch (anchor) {
      CropAnchor.topLeft || CropAnchor.topCenter || CropAnchor.topRight => 0.0,
      CropAnchor.bottomLeft ||
      CropAnchor.bottomCenter ||
      CropAnchor.bottomRight =>
        1.0,
      CropAnchor.center ||
      CropAnchor.centerLeft ||
      CropAnchor.centerRight =>
        0.5,
    };

/// Throws [ArgumentError] unless [value] fits one 8-bit colour channel.
void checkPadChannel(int value, String name) {
  if (value < 0 || value > _maxChannelValue) {
    throw ArgumentError.value(value, name, 'must be between 0 and 255');
  }
}

/// Places the interleaved RGB [content] on a canvas filled with
/// ([padR], [padG], [padB]) as described by [transform].
///
/// Throws [ArgumentError] if [content] is not
/// `contentWidth * contentHeight * 3` bytes long.
Uint8List composeLetterbox({
  required Uint8List content,
  required LetterboxTransform transform,
  required int padR,
  required int padG,
  required int padB,
}) {
  final contentRowBytes = transform.contentWidth * _rgbChannels;
  if (content.length != contentRowBytes * transform.contentHeight) {
    throw ArgumentError.value(
      content.length,
      'content',
      'must be ${transform.contentWidth}x${transform.contentHeight} RGB',
    );
  }

  final canvasRowBytes = transform.targetWidth * _rgbChannels;
  final canvas = Uint8List(canvasRowBytes * transform.targetHeight);
  if (padR != 0 || padG != 0 || padB != 0) {
    for (var i = 0; i < canvas.length; i += _rgbChannels) {
      canvas[i] = padR;
      canvas[i + 1] = padG;
      canvas[i + 2] = padB;
    }
  }

  final leftBytes = transform.padLeft * _rgbChannels;
  for (var row = 0; row < transform.contentHeight; row++) {
    final dst = (transform.padTop + row) * canvasRowBytes + leftBytes;
    final src = row * contentRowBytes;
    canvas.setRange(dst, dst + contentRowBytes, content, src);
  }
  return canvas;
}
