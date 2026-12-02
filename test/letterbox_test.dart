import 'dart:typed_data';

import 'package:flutter_bicubic_resize/flutter_bicubic_resize.dart';
import 'package:flutter_bicubic_resize/src/letterbox.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BicubicResizer.computeLetterbox - centre anchor', () {
    test('landscape source gets padding above and below', () {
      // Arrange + Act
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 1280,
        sourceHeight: 720,
        targetWidth: 640,
        targetHeight: 640,
      );

      // Assert
      expect(transform.contentWidth, 640);
      expect(transform.contentHeight, 360);
      expect(transform.padLeft, 0);
      expect(transform.padTop, 140);
      expect(transform.padRight, 0);
      expect(transform.padBottom, 140);
    });

    test('portrait source gets padding left and right', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 3000,
        sourceHeight: 4000,
        targetWidth: 640,
        targetHeight: 640,
      );

      expect(transform.contentWidth, 480);
      expect(transform.contentHeight, 640);
      expect(transform.padLeft, 80);
      expect(transform.padRight, 80);
      expect(transform.padTop, 0);
    });

    test('odd padding puts the extra pixel at the bottom like Ultralytics', () {
      // dh / 2 = 106.5: Ultralytics rounds top to 106 and bottom to 107.
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 640,
        sourceHeight: 427,
        targetWidth: 640,
        targetHeight: 640,
      );

      expect(transform.contentHeight, 427);
      expect(transform.padTop, 106);
      expect(transform.padBottom, 107);
    });

    test('same aspect ratio needs no padding', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 1000,
        sourceHeight: 1000,
        targetWidth: 224,
        targetHeight: 224,
      );

      expect(transform.contentWidth, 224);
      expect(transform.contentHeight, 224);
      expect(transform.padLeft, 0);
      expect(transform.padTop, 0);
    });

    test('non-square canvas fits the limiting side', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 1000,
        sourceHeight: 1000,
        targetWidth: 320,
        targetHeight: 240,
      );

      expect(transform.contentWidth, 240);
      expect(transform.contentHeight, 240);
      expect(transform.padLeft, 40);
      expect(transform.padTop, 0);
    });

    test('extreme aspect ratio keeps at least one pixel of content', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 10000,
        sourceHeight: 1,
        targetWidth: 64,
        targetHeight: 64,
      );

      expect(transform.contentWidth, 64);
      expect(transform.contentHeight, 1);
      expect(transform.padTop + transform.padBottom, 63);
    });
  });

  group('BicubicResizer.computeLetterbox - upscale and anchors', () {
    test('small image is upscaled by default', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 100,
        sourceHeight: 50,
        targetWidth: 640,
        targetHeight: 640,
      );

      expect(transform.contentWidth, 640);
      expect(transform.contentHeight, 320);
    });

    test('allowUpscale false keeps a small image at its size', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 100,
        sourceHeight: 50,
        targetWidth: 640,
        targetHeight: 640,
        allowUpscale: false,
      );

      expect(transform.contentWidth, 100);
      expect(transform.contentHeight, 50);
      expect(transform.padLeft, 270);
      expect(transform.padTop, 295);
    });

    test('allowUpscale false still downscales a large image', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 1280,
        sourceHeight: 720,
        targetWidth: 640,
        targetHeight: 640,
        allowUpscale: false,
      );

      expect(transform.contentWidth, 640);
      expect(transform.contentHeight, 360);
    });

    test('topLeft anchor puts all padding right and below', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 100,
        sourceHeight: 50,
        targetWidth: 300,
        targetHeight: 300,
        allowUpscale: false,
        anchor: CropAnchor.topLeft,
      );

      expect(transform.padLeft, 0);
      expect(transform.padTop, 0);
      expect(transform.padRight, 200);
      expect(transform.padBottom, 250);
    });

    test('bottomRight anchor puts all padding left and above', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 100,
        sourceHeight: 50,
        targetWidth: 300,
        targetHeight: 300,
        allowUpscale: false,
        anchor: CropAnchor.bottomRight,
      );

      expect(transform.padLeft, 200);
      expect(transform.padTop, 250);
      expect(transform.padRight, 0);
      expect(transform.padBottom, 0);
    });

    test('every anchor keeps the content inside the canvas', () {
      for (final anchor in CropAnchor.values) {
        final transform = BicubicResizer.computeLetterbox(
          sourceWidth: 333,
          sourceHeight: 77,
          targetWidth: 101,
          targetHeight: 99,
          anchor: anchor,
        );

        expect(transform.padLeft, greaterThanOrEqualTo(0), reason: '$anchor');
        expect(transform.padTop, greaterThanOrEqualTo(0), reason: '$anchor');
        expect(transform.padRight, greaterThanOrEqualTo(0), reason: '$anchor');
        expect(transform.padBottom, greaterThanOrEqualTo(0), reason: '$anchor');
      }
    });
  });

  group('BicubicResizer.computeLetterbox - validation', () {
    test('throws on a non-positive source size', () {
      expect(
        () => BicubicResizer.computeLetterbox(
          sourceWidth: 0,
          sourceHeight: 10,
          targetWidth: 10,
          targetHeight: 10,
        ),
        throwsArgumentError,
      );
    });

    test('throws on a non-positive target size', () {
      expect(
        () => BicubicResizer.computeLetterbox(
          sourceWidth: 10,
          sourceHeight: 10,
          targetWidth: 10,
          targetHeight: -1,
        ),
        throwsArgumentError,
      );
    });
  });

  group('LetterboxTransform - coordinate mapping', () {
    final transform = BicubicResizer.computeLetterbox(
      sourceWidth: 1280,
      sourceHeight: 720,
      targetWidth: 640,
      targetHeight: 640,
    );

    test('toSourceRect maps a model box back onto the photo', () {
      final box = transform.toSourceRect(100, 200, 300, 400);

      expect(box.left, 200);
      expect(box.top, 120);
      expect(box.right, 600);
      expect(box.bottom, 520);
    });

    test('toSourceRect clamps boxes that reach into the padding', () {
      final box = transform.toSourceRect(-10, 0, 640, 640);

      expect(box.left, 0);
      expect(box.top, 0);
      expect(box.right, 1280);
      expect(box.bottom, 720);
    });

    test('toSourcePoint does not clamp points in the padding', () {
      final point = transform.toSourcePoint(0, 0);

      expect(point.x, 0);
      expect(point.y, -280);
    });

    test('fromSourcePoint and toSourcePoint are inverse', () {
      final canvas = transform.fromSourcePoint(640, 360);
      final source = transform.toSourcePoint(canvas.x, canvas.y);

      expect(canvas.x, 320);
      expect(canvas.y, 320);
      expect(source.x, closeTo(640, 1e-9));
      expect(source.y, closeTo(360, 1e-9));
    });

    test('scale reflects the resized content per axis', () {
      expect(transform.scaleX, 0.5);
      expect(transform.scaleY, 0.5);
    });

    test('equal transforms are equal and share a hash code', () {
      final copy = BicubicResizer.computeLetterbox(
        sourceWidth: 1280,
        sourceHeight: 720,
        targetWidth: 640,
        targetHeight: 640,
      );

      expect(copy, transform);
      expect(copy.hashCode, transform.hashCode);
      expect(transform.toString(), contains('640x360'));
    });
  });

  group('composeLetterbox', () {
    test('places the content and fills the padding with the pad colour', () {
      // Arrange: a 2x1 image (red, green) in a 2x3 canvas, centred.
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 2,
        sourceHeight: 1,
        targetWidth: 2,
        targetHeight: 3,
      );
      final content = Uint8List.fromList([255, 0, 0, 0, 255, 0]);

      // Act
      final canvas = composeLetterbox(
        content: content,
        transform: transform,
        padR: 1,
        padG: 2,
        padB: 3,
      );

      // Assert
      expect(transform.padTop, 1);
      expect(canvas, [
        1, 2, 3, 1, 2, 3, //
        255, 0, 0, 0, 255, 0, //
        1, 2, 3, 1, 2, 3, //
      ]);
    });

    test('honours a horizontal offset', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 1,
        sourceHeight: 1,
        targetWidth: 3,
        targetHeight: 1,
        anchor: CropAnchor.centerRight,
      );

      final canvas = composeLetterbox(
        content: Uint8List.fromList([9, 9, 9]),
        transform: transform,
        padR: 0,
        padG: 0,
        padB: 0,
      );

      expect(canvas, [0, 0, 0, 0, 0, 0, 9, 9, 9]);
    });

    test('throws when the content size does not match the transform', () {
      final transform = BicubicResizer.computeLetterbox(
        sourceWidth: 2,
        sourceHeight: 2,
        targetWidth: 4,
        targetHeight: 4,
      );

      expect(
        () => composeLetterbox(
          content: Uint8List(3),
          transform: transform,
          padR: 0,
          padG: 0,
          padB: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Letterbox entry points - argument validation', () {
    final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);

    test('letterboxRgb rejects a pad value above 255', () {
      expect(
        () => BicubicResizer.letterboxRgb(
          bytes: bytes,
          outputWidth: 64,
          outputHeight: 64,
          padG: 256,
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'padG')),
      );
    });

    test('letterboxRgb rejects a negative pad value', () {
      expect(
        () => BicubicResizer.letterboxRgb(
          bytes: bytes,
          outputWidth: 64,
          outputHeight: 64,
          padR: -1,
        ),
        throwsArgumentError,
      );
    });

    test('letterboxRgb rejects a non-positive output size', () {
      expect(
        () => BicubicResizer.letterboxRgb(
          bytes: bytes,
          outputWidth: 0,
          outputHeight: 64,
        ),
        throwsArgumentError,
      );
    });

    test('letterboxForModel rejects a zero custom std before decoding', () {
      expect(
        () => BicubicResizer.letterboxForModel(
          bytes: bytes,
          outputWidth: 64,
          outputHeight: 64,
          normalization: NormalizationType.custom,
          stdB: 0.0,
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'stdB')),
      );
    });

    test('letterboxForModelPreset rejects a half-given size override', () {
      expect(
        () => BicubicResizer.letterboxForModelPreset(
          bytes: bytes,
          preset: NormalizationPreset.yolo,
          outputWidth: 320,
        ),
        throwsArgumentError,
      );
    });

    test('letterboxForModelPresetAsync validates on the calling isolate', () {
      expect(
        () => BicubicResizer.letterboxForModelPresetAsync(
          bytes: bytes,
          preset: NormalizationPreset.yolo,
          outputHeight: 320,
        ),
        throwsArgumentError,
      );
    });

    test('letterboxForModelPresetBatch rejects a zero concurrency', () {
      expect(
        BicubicResizer.letterboxForModelPresetBatch(
          images: [bytes],
          preset: NormalizationPreset.yolo,
          concurrency: 0,
        ),
        throwsArgumentError,
      );
    });

    test('letterboxForModelPresetBatch returns an empty list for no images',
        () async {
      final results = await BicubicResizer.letterboxForModelPresetBatch(
        images: const [],
        preset: NormalizationPreset.yolo,
      );

      expect(results, isEmpty);
    });

    test('the default pad value is the Ultralytics grey', () {
      expect(kLetterboxPadValue, 114);
    });
  });
}
