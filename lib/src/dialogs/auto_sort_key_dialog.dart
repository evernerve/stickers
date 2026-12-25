import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker_sorter.dart';
import 'package:stickers/src/dialogs/app_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:url_launcher/url_launcher.dart';

/// Explains automatic sorting, and lets the user turn it on by entering an API key, or off by clearing it.
class AutoSortKeyDialog extends StatefulWidget {
  const AutoSortKeyDialog({super.key});

  @override
  State<AutoSortKeyDialog> createState() => _AutoSortKeyDialogState();
}

class _AutoSortKeyDialogState extends State<AutoSortKeyDialog> {
  final _key = TextEditingController(text: settings.geminiApiKey.value);

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppDialog(
      title: Text(l10n.autoSort),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.autoSortPrivacy),
          const SizedBox(height: 8),
          TextField(
            controller: _key,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: l10n.geminiApiKey),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => launchUrl(Uri.parse(geminiKeyUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new),
            label: Text(l10n.getApiKey),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        ElevatedButton(
          onPressed: () {
            settings.geminiApiKey.value = _key.text.trim();
            Navigator.of(context).pop();
          },
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}
