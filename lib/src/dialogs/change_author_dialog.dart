import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/dialogs/app_dialog.dart';
import 'package:stickers/src/util.dart';

/// Asks for the author of several packs, and returns it.
class ChangeAuthorDialog extends StatefulWidget {
  const ChangeAuthorDialog(this.author, {super.key});

  /// What is entered at first.
  final String author;

  @override
  State<ChangeAuthorDialog> createState() => _ChangeAuthorDialogState();
}

class _ChangeAuthorDialogState extends State<ChangeAuthorDialog> {
  late final _author = TextEditingController(text: widget.author);
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _author.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppDialog(
      title: Text(l10n.changeAuthor),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.changeAuthorDescription),
          const SizedBox(height: 8),
          Form(
            key: _formKey,
            child: TextFormField(
              controller: _author,
              autofocus: true,
              validator: (value) => authorValidator(value, context),
              decoration: InputDecoration(labelText: l10n.author),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        ElevatedButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) Navigator.of(context).pop(_author.text);
          },
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}
