import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_handler/share_handler.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/load_store.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/data/sticker_sorter.dart';
import 'package:stickers/src/data/storage.dart';
import 'package:stickers/src/dialogs/create_pack_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/crop_page.dart';
import 'package:stickers/src/pages/default_page.dart';
import 'package:stickers/src/pages/video_crop_page.dart';
import 'package:stickers/src/util.dart';
import 'package:stickers/src/widgets/sticker_pack_preview_card.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';

class SelectPackPage extends StatefulWidget {
  final SharedMedia media;

  const SelectPackPage(this.media, {super.key});

  static const routeName = "/selectPack";

  @override
  State<SelectPackPage> createState() => _SelectPackPageState();
}

class _SelectPackPageState extends State<SelectPackPage> {
  late final SharedAttachment _attachment = widget.media.attachments!.first!;

  /// GIFs can be added to both types of packs, but only their first frame to static ones.
  late final bool _isGif = isGif(_attachment.path);
  late final bool _isVideo = _attachment.type == SharedAttachmentType.video || isSupportedVideo(_attachment.path);

  bool _canAddTo(StickerPack pack) => pack.stickers.length < 30 && (_isGif || pack.animated == _isVideo);

  /// Null if automatic sorting is off, or doesn't support the file.
  late final Future<StickerSuggestion>? _suggestion = _canSuggest ? _suggest() : null;

  /// Once it's known.
  List<String>? _suggestedEmojis;

  bool get _canSuggest =>
      settings.geminiApiKey.value.isNotEmpty && !_isVideo && (_isGif || isSupportedImage(_attachment.path));

  Future<StickerSuggestion> _suggest() async {
    final sorter = StickerSorter(settings.geminiApiKey.value);
    try {
      final suggestion = await sorter.suggest(_attachment.path, packs.where(_canAddTo).toList());
      if (suggestion.emojis.isNotEmpty) _suggestedEmojis = suggestion.emojis;
      return suggestion;
    } finally {
      sorter.close();
    }
  }

  void _select(StickerPack pack) {
    Navigator.pushNamed(
      context,
      pack.animated ? VideoCropPage.routeName : CropPage.routeName,
      arguments: EditArguments(
        pack: pack,
        index: pack.stickers.length,
        mediaPath: _attachment.path,
        emojis: _suggestedEmojis,
      ),
    ).then(
      (_) {
        if (!mounted) return;
        final navigator = Navigator.of(context);
        if (!closeRoute(context)) return;
        navigator.pushNamed("/");
        navigator.pushNamed("/pack", arguments: pack);
      },
    );
  }

  /// As high while loading as with the suggestion, so that the packs below don't move.
  Widget _buildSuggestion(Future<StickerSuggestion> future) {
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder(
      future: future,
      builder: (context, snapshot) {
        final suggestion = snapshot.data;
        final pack = suggestion?.pack;
        final trayPath = pack?.trayIcon ?? pack?.stickers.firstOrNull?.source;
        final Widget leading;
        final String title;
        final String subtitle;
        if (pack != null) {
          leading = trayPath == null
              ? const Icon(Icons.auto_awesome)
              : StickerThumbnail(file: File(trayPath), targetSize: 40);
          title = pack.title;
          subtitle = [l10n.suggestedPack, ...suggestion!.emojis].join(" ");
        } else if (snapshot.connectionState != ConnectionState.done) {
          leading = const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 3));
          title = l10n.suggestedPack;
          subtitle = l10n.findingPack;
        } else {
          leading = Icon(snapshot.hasError ? Icons.error_outline : Icons.auto_awesome);
          title = l10n.suggestedPack;
          subtitle = snapshot.hasError ? "${snapshot.error}" : l10n.noPackFits;
        }
        return Card(
          margin: const EdgeInsets.all(8),
          child: ListTile(
            leading: SizedBox.square(dimension: 40, child: leading),
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: pack == null ? null : const Icon(Icons.chevron_right),
            // It may have been filled since.
            onTap: pack == null || !_canAddTo(pack) ? null : () => _select(pack),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    // The shared file has been made into a sticker, or the user gave up.
    deleteTemporaryFile(widget.media.attachments?.firstOrNull?.path);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final suggestion = _suggestion;
    return DefaultSliverActivity(
      fab: FloatingActionButton(
        onPressed: () {
          showDialog(context: context, builder: (_) => CreatePackDialog(packs, animated: _isVideo || _isGif)).then(
            (_) {
              savePacks(packs);
              if (mounted) setState(() {});
            },
          );
        },
        child: const Icon(Icons.add),
      ),
      title: AppLocalizations.of(context)!.selectStickerPack,
      child: ListView.separated(
        separatorBuilder: (context, index) => Container(),
        itemBuilder: (context, index) {
          if (suggestion != null) {
            if (index == 0) return _buildSuggestion(suggestion);
            index--;
          }
          final pack = packs[index];
          final disabled = !_canAddTo(pack);
          return Stack(
            children: [
// dart format off
              ColorFiltered(
                colorFilter: disabled
                    ? ColorFilter.matrix(<double>[
                        0.2126,
                        0.7152,
                        0.0722,
                        0,
                        0,
                        0.2126,
                        0.7152,
                        0.0722,
                        0,
                        0,
                        0.2126,
                        0.7152,
                        0.0722,
                        0,
                        0,
                        0,
                        0,
                        0,
                        1,
                        0
                      ])
                    : ColorFilter.matrix(<double>[1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0]),
                child: IgnorePointer(
                  child: StickerPackPreviewCard(pack, () {
                    setState(() {});
                  }),
                ),
              ),
// dart format on
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                right: 0,
                child: GestureDetector(
                  onTap: disabled ? null : () => _select(pack),
                ),
              ),
            ],
          );
        },
        itemCount: packs.length + (suggestion == null ? 0 : 1),
      ),
    );
  }
}
