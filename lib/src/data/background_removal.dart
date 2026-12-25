import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/util.dart';

const _methodChannel = MethodChannel('de.loicezt.stickers/methods');

/// Enough for stickers, which are 512 pixels wide, even if only a part of the image is used.
const _maxSize = 2048;

/// An image without its background.
typedef Cutout = ({File file, ui.Size size});

/// Why an image has no [Cutout].
enum BackgroundRemovalError {
  /// The model is still being downloaded.
  notReady,
  noSubject,
  other;

  static BackgroundRemovalError of(Object error) => switch (error) {
    PlatformException(code: "MODEL_UNAVAILABLE") => notReady,
    PlatformException(code: "NO_SUBJECT") => noSubject,
    _ => other,
  };
}

/// Creates a PNG with the subject of the image at [path], or its first frame, on a transparent background.
///
/// It may be smaller than the image, but has the same aspect ratio.
Future<Cutout> removeBackground(String path) async {
  // Decoded here, as it applies the orientation of photos and supports the same formats as the preview.
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = min(1.0, _maxSize / max(width, height));
      return ui.TargetImageSize(
        width: max(1, (width * scale).round()),
        height: max(1, (height * scale).round()),
      );
    },
  );
  final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  final size = ui.Size(image.width.toDouble(), image.height.toDouble());
  final source = File("$mediaCacheDir/subject_source_${uid()}.png");
  final target = File("$mediaCacheDir/subject_${uid()}.png");
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await source.writeAsBytes(data!.buffer.asUint8List());
    await _methodChannel.invokeMethod<void>("removeBackground", {"source": source.path, "target": target.path});
  } finally {
    image.dispose();
    if (await source.exists()) await source.delete();
  }
  return (file: target, size: size);
}
