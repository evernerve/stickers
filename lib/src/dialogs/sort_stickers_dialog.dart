import 'dart:io';

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_sorter.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';

/// Shows where stickers would be moved to, and returns those the user agrees to.
class SortStickersDialog extends StatefulWidget {
  const SortStickersDialog(this.suggestions, {super.key});

  /// All of them have a pack.
  final Map<Sticker, StickerSuggestion> suggestions;

  @override
  State<SortStickersDialog> createState() => _SortStickersDialogState();
}

class _SortStickersDialogState extends State<SortStickersDialog> {
  late final _accepted = widget.suggestions.keys.toSet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final entries = widget.suggestions.entries.toList();
    return AlertDialog(
      title: Text(l10n.autoSort),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final MapEntry(key: sticker, value: suggestion) = entries[index];
            return CheckboxListTile(
              value: _accepted.contains(sticker),
              onChanged: (isAccepted) => setState(() {
                if (isAccepted!) {
                  _accepted.add(sticker);
                } else {
                  _accepted.remove(sticker);
                }
              }),
              secondary: SizedBox.square(
                dimension: 56,
                child: StickerThumbnail(file: File(sticker.source), targetSize: 56),
              ),
              title: Text(suggestion.pack!.title),
              subtitle: suggestion.emojis.isEmpty ? null : Text(suggestion.emojis.join(" ")),
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        ElevatedButton(
          onPressed: _accepted.isEmpty
              ? null
              : () => Navigator.of(context).pop({
                  for (final MapEntry(key: sticker, value: suggestion) in entries)
                    if (_accepted.contains(sticker)) sticker: suggestion,
                }),
          child: Text(l10n.move),
        ),
      ],
    );
  }
}
