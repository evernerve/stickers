import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker_pack.dart';

/// Shows whether [pack] is animated, where its stickers can't be seen or don't move.
class PackTypeIcon extends StatelessWidget {
  const PackTypeIcon(this.pack, {super.key, this.size = 18});

  final StickerPack pack;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return Tooltip(
      message: pack.animated ? l10n.animatedPack : l10n.staticPack,
      child: Icon(
        pack.animated ? Icons.motion_photos_on : Icons.image_outlined,
        size: size,
        color: pack.animated ? colors.primary : colors.onSurfaceVariant.withAlpha(150),
      ),
    );
  }
}
