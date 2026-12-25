import 'dart:io';

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/data/sticker_search.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/widgets/pack_type_icon.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';

/// Lets the user choose one of the stickers in [packs], by opening their packs or searching for them.
class SelectStickerDialog extends StatefulWidget {
  const SelectStickerDialog({super.key, required this.callback, this.firstPack});

  final void Function(Sticker) callback;

  /// The pack that is shown before the others, and opened at first.
  final StickerPack? firstPack;

  @override
  State<SelectStickerDialog> createState() => _SelectStickerDialogState();
}

class _SelectStickerDialogState extends State<SelectStickerDialog> {
  late final List<StickerPack> _packs = [
    ?widget.firstPack,
    ...packs.where((pack) => pack != widget.firstPack),
  ].where((pack) => pack.stickers.isNotEmpty).toList();

  late final Set<StickerPack> _opened = {?_packs.firstOrNull};
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isSearching = _query.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(l10n.chooseASticker),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      content: SizedBox(
        width: 10000, //FIXME make this dynamic
        height: 10000,
        child: Column(
          children: [
            TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                hintText: l10n.searchStickersHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: !isSearching
                    ? null
                    : IconButton(
                        tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
                        onPressed: () => setState(_query.clear),
                        icon: const Icon(Icons.clear),
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(child: isSearching ? _buildResults(l10n) : _buildPacks()),
          ],
        ),
      ),
    );
  }

  Widget _buildResults(AppLocalizations l10n) {
    final matches = searchStickers(
      _packs,
      _query.text,
      moodLabels: {for (final mood in Mood.values) mood: mood.label(l10n)},
    );
    if (matches.isEmpty) return Center(child: Text(l10n.noStickersFound));
    return GridView.builder(
      gridDelegate: _gridDelegate,
      itemCount: matches.length,
      itemBuilder: (context, index) => _buildSticker(matches[index].pack.stickers[matches[index].index]),
    );
  }

  Widget _buildPacks() {
    return CustomScrollView(
      slivers: [
        for (final pack in _packs) ...[
          SliverToBoxAdapter(child: _buildHeader(pack)),
          if (_opened.contains(pack))
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 8),
              sliver: SliverGrid.builder(
                itemCount: pack.stickers.length,
                gridDelegate: _gridDelegate,
                itemBuilder: (context, index) => _buildSticker(pack.stickers[index]),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildHeader(StickerPack pack) {
    final isOpen = _opened.contains(pack);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: StickerThumbnail(file: File(pack.trayIcon ?? pack.stickers.first.source), targetSize: 40),
      ),
      title: Text(pack.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text("${pack.stickers.length}"),
          const SizedBox(width: 8),
          PackTypeIcon(pack),
          const SizedBox(width: 8),
          AnimatedRotation(
            turns: isOpen ? .5 : 0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.expand_more),
          ),
        ],
      ),
      onTap: () => setState(() => isOpen ? _opened.remove(pack) : _opened.add(pack)),
    );
  }

  static const _gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 3,
    crossAxisSpacing: 8,
    mainAxisSpacing: 8,
  );

  Widget _buildSticker(Sticker sticker) {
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
          widget.callback(sticker);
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
