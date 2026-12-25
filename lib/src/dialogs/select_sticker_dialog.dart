import 'dart:io';

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';

/// Lets the user choose one of the stickers in [packs], grouped by pack.
class SelectStickerDialog extends StatelessWidget {
  const SelectStickerDialog({super.key, required this.callback, this.firstPack});

  final void Function(Sticker) callback;

  /// The pack whose stickers are shown before those of the others.
  final StickerPack? firstPack;

  @override
  Widget build(BuildContext context) {
    final first = firstPack;
    final groups = [
      ?first,
      ...packs.where((pack) => pack != first),
    ].where((pack) => pack.stickers.isNotEmpty);
    return AlertDialog(
      title: Text(AppLocalizations.of(context)!.chooseASticker),
      content: SizedBox(
        width: 10000, //FIXME make this dynamic
        height: 10000,
        child: CustomScrollView(
          slivers: [
            for (final pack in groups) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(pack.title, style: Theme.of(context).textTheme.titleMedium),
                ),
              ),
              SliverGrid.builder(
                itemCount: pack.stickers.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemBuilder: (context, index) => _buildSticker(context, pack.stickers[index]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSticker(BuildContext context, Sticker sticker) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            offset: const Offset(1, 1),
            blurRadius: 3,
            color: Theme.of(context).brightness == Brightness.light ? Colors.black26 : Colors.black12,
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          callback(sticker);
          Navigator.of(context).pop();
        },
        borderRadius: BorderRadius.circular(10),
        child: StickerThumbnail(
          file: File(sticker.source),
        ),
      ),
    );
  }
}
