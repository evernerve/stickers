import 'dart:io';

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/widgets/pack_type_icon.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';

/// Lets the user choose the pack that [count] stickers of [source] are moved to, and returns it.
///
/// Packs that can't hold them are shown disabled.
class SelectPackDialog extends StatelessWidget {
  const SelectPackDialog({super.key, required this.source, required this.count});

  final StickerPack source;
  final int count;

  @override
  Widget build(BuildContext context) {
    final targets = packs.where((pack) => pack != source).toList();
    return AlertDialog(
      title: Text(AppLocalizations.of(context)!.moveToPack),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: targets.length,
          itemBuilder: (context, index) {
            final pack = targets[index];
            final trayPath = pack.trayIcon ?? pack.stickers.firstOrNull?.source;
            return ListTile(
              enabled: pack.animated == source.animated && pack.stickers.length + count <= 30,
              leading: SizedBox.square(
                dimension: 40,
                child: trayPath != null && File(trayPath).existsSync()
                    ? StickerThumbnail(file: File(trayPath), targetSize: 40)
                    : null,
              ),
              title: Text(pack.title),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [Text("${pack.stickers.length}/30"), const SizedBox(width: 8), PackTypeIcon(pack)],
              ),
              onTap: () => Navigator.of(context).pop(pack),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.of(context)!.cancel),
        ),
      ],
    );
  }
}
