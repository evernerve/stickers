import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';

/// A square with up to 16 random stickers of [pack], which stay the same as long as its stickers do.
class PackMosaic extends StatelessWidget {
  const PackMosaic(this.pack, {super.key});

  final StickerPack pack;

  static const _maxColumns = 4;

  static List<Sticker> choose(StickerPack pack) {
    final shuffled = pack.stickers.toList()..shuffle(Random(pack.id.hashCode));
    return shuffled.take(_maxColumns * _maxColumns).toList();
  }

  @override
  Widget build(BuildContext context) {
    final stickers = choose(pack);
    // Fewer and larger ones for small packs, so that they fill it too.
    var columns = 1;
    while (columns * columns < stickers.length) {
      columns++;
    }
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.maxWidth / columns;
          final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
          return Wrap(
            children: [
              for (final sticker in stickers)
                Container(
                  width: size,
                  height: size,
                  padding: const EdgeInsets.all(2),
                  child: Image(
                    image: StickerStillImage(sticker.source, pixels),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The first frame of a sticker, decoded at a [width] in pixels, as playing this many would be too slow.
@immutable
class StickerStillImage extends ImageProvider<StickerStillImage> {
  const StickerStillImage(this.path, this.width);

  final String path;
  final int width;

  @override
  Future<StickerStillImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(StickerStillImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(key._load());

  Future<ImageInfo> _load() async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (originalWidth, _) => ui.TargetImageSize(width: min(max(width, 1), originalWidth)),
    );
    try {
      return ImageInfo(image: (await codec.getNextFrame()).image);
    } finally {
      codec.dispose();
    }
  }

  @override
  bool operator ==(Object other) => other is StickerStillImage && other.path == path && other.width == width;

  @override
  int get hashCode => Object.hash(path, width);
}
