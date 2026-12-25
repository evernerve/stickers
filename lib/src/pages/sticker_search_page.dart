import 'dart:io';

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker_search.dart';
import 'package:stickers/src/dialogs/sticker_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/util.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';

/// Finds stickers in all packs by emoji, mood or the title of their pack.
class StickerSearchPage extends StatefulWidget {
  const StickerSearchPage({super.key});

  static const routeName = "/search";

  @override
  State<StickerSearchPage> createState() => _StickerSearchPageState();
}

class _StickerSearchPageState extends State<StickerSearchPage> {
  final _query = TextEditingController();
  Mood? _mood;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final matches = searchStickers(
      packs,
      _query.text,
      mood: _mood,
      moodLabels: {for (final mood in Mood.values) mood: mood.label(l10n)},
    );
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(border: InputBorder.none, hintText: l10n.searchStickersHint),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          if (_query.text.isNotEmpty)
            IconButton(
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              icon: const Icon(Icons.clear),
              onPressed: () => setState(_query.clear),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: Mood.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final mood = Mood.values[index];
                  return Center(
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Text("${mood.emoji} ${mood.label(l10n)}"),
                      selected: _mood == mood,
                      onSelected: (isSelected) => setState(() => _mood = isSelected ? mood : null),
                    ),
                  );
                },
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? Center(child: Text(l10n.noStickersFound))
                  : GridView.builder(
                      padding: const EdgeInsets.all(8),
                      itemCount: matches.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: colCount(MediaQuery.sizeOf(context).width),
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemBuilder: (context, index) => _buildSticker(matches[index]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSticker(StickerMatch match) {
    final sticker = match.pack.stickers[match.index];
    return Tooltip(
      message: match.pack.title,
      child: Material(
        key: ValueKey(sticker.source),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showDialog(
            context: context,
            builder: (_) => StickerDialog(
              match.pack,
              match.index,
              onRestored: () {
                if (mounted) setState(() {});
              },
            ),
          ).then((_) {
            // The sticker may have been deleted.
            if (mounted) setState(() {});
          }),
          child: StickerThumbnail(file: File(sticker.source)),
        ),
      ),
    );
  }
}
