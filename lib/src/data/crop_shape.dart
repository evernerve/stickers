import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker_render.dart';

/// What is left of a crop.
enum CropShape {
  rectangle(Icons.crop_square),
  rounded(Icons.rounded_corner),
  circle(Icons.circle_outlined),
  heart(Icons.favorite_border),
  star(Icons.star_border);

  const CropShape(this.icon);

  final IconData icon;

  String label(AppLocalizations l10n) => switch (this) {
    rectangle => l10n.shapeRectangle,
    rounded => l10n.shapeRounded,
    circle => l10n.shapeCircle,
    heart => l10n.shapeHeart,
    star => l10n.shapeStar,
  };

  /// The largest shape in [rect], which it's stretched to.
  Path path(Rect rect) {
    Offset at(double x, double y) => Offset(rect.left + x * rect.width, rect.top + y * rect.height);
    switch (this) {
      case rectangle:
        return Path()..addRect(rect);
      case rounded:
        return Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide * .18)));
      case circle:
        return Path()..addOval(rect);
      case heart:
        final path = Path()..moveTo(at(.5, 1).dx, at(.5, 1).dy);
        void curve(double x1, double y1, double x2, double y2, double x, double y) {
          final (a, b, c) = (at(x1, y1), at(x2, y2), at(x, y));
          path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
        }
        curve(.2, .78, 0, .55, 0, .29);
        curve(0, .1, .13, 0, .27, 0);
        curve(.37, 0, .46, .06, .5, .16);
        curve(.54, .06, .63, 0, .73, 0);
        curve(.87, 0, 1, .1, 1, .29);
        curve(1, .55, .8, .78, .5, 1);
        return path..close();
      case star:
        // A regular star doesn't reach all sides, so it's stretched to.
        final points = [
          for (var i = 0; i < 10; i++)
            Offset(sin(i * pi / 5), -cos(i * pi / 5)) * (i.isEven ? 1 : .5),
        ];
        final right = sin(2 * pi / 5), bottom = cos(pi / 5);
        return Path()
          ..addPolygon([
            for (final point in points) at((point.dx + right) / (2 * right), (point.dy + 1) / (bottom + 1)),
          ], true);
    }
  }
}

/// Where a crop with the given [aspectRatio] is in a sticker.
Rect _contentRect(double aspectRatio, {required bool stretch}) {
  const size = Size.square(stickerSize + .0);
  if (stretch) return Offset.zero & size;
  final content = aspectRatio > 1 ? Size(size.width, size.width / aspectRatio) : Size(size.width * aspectRatio, size.height);
  return Alignment.center.inscribe(content, Offset.zero & size);
}

/// Makes the [sticker] transparent outside of [shape]. It was created from a crop with the given [aspectRatio].
Future<Uint8List> applyShape(
  Uint8List sticker,
  CropShape shape, {
  required double aspectRatio,
  required bool stretch,
}) async {
  if (shape == CropShape.rectangle) return sticker;
  final codec = await ui.instantiateImageCodec(sticker);
  final source = (await codec.getNextFrame()).image;
  codec.dispose();
  final image = await _draw((canvas) {
    canvas.clipPath(shape.path(_contentRect(aspectRatio, stretch: stretch)));
    canvas.drawImage(source, Offset.zero, Paint());
  });
  source.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// The opacity of each pixel of a sticker with [shape], or null if it's the same everywhere.
Future<Uint8List?> shapeMask(CropShape shape, {required double aspectRatio, required bool stretch}) async {
  if (shape == CropShape.rectangle) return null;
  final image = await _draw(
    (canvas) => canvas.drawPath(
      shape.path(_contentRect(aspectRatio, stretch: stretch)),
      Paint()..color = Colors.white,
    ),
  );
  return opacityOf(image);
}

/// The opacity of each pixel of [image], which is disposed.
Future<Uint8List> opacityOf(ui.Image image) async {
  final data = await image.toByteData();
  image.dispose();
  final opacity = Uint8List(data!.lengthInBytes ~/ 4);
  for (var i = 0; i < opacity.length; i++) {
    opacity[i] = data.getUint8(i * 4 + 3);
  }
  return opacity;
}

Future<ui.Image> _draw(void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(stickerSize, stickerSize);
  } finally {
    picture.dispose();
  }
}
