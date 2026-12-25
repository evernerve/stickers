import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/emojis.dart';
import 'package:stickers/src/globals.dart';

/// Shows the emojis of a sticker, and lets the user choose them from a list when it's tapped.
class EmojiField extends StatelessWidget {
  const EmojiField({super.key, required this.controller, this.isEnabled = true});

  final TextEditingController controller;
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: AppLocalizations.of(context)!.associatedEmojis,
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isEnabled ? () => _choose(context) : null,
          child: SizedBox(
            width: 116,
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 36, child: Icon(Icons.add_reaction_outlined, size: 20)),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: controller,
                    builder: (context, value, _) => Text(
                      value.text,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _choose(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => EmojiSheet(controller: controller),
    );
  }
}

/// A list of all emojis. Those that are tapped are added to [controller] or removed from it right away.
class EmojiSheet extends StatelessWidget {
  EmojiSheet({super.key, required this.controller});

  final TextEditingController controller;

  /// Those that the stickers of the user have most often.
  late final List<String> _common = _findCommon();

  static List<String> _findCommon() {
    final counts = <String, int>{};
    for (final sticker in packs.expand((pack) => pack.stickers)) {
      for (final emoji in sticker.emojis) {
        counts[emoji] = (counts[emoji] ?? 0) + 1;
      }
    }
    final sorted = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return sorted.take(48).toList();
  }

  void _toggle(String emoji) {
    final emojis = controller.text.characters.toList();
    if (!emojis.remove(emoji)) emojis.add(emoji);
    controller.text = _limit(emojis);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groups = [
      if (_common.isNotEmpty) _common,
      for (final group in emojiGroups) group.split(" "),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: 420,
        child: DefaultTabController(
          length: groups.length,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        inputFormatters: const [_EmojiFormatter()],
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: l10n.associatedEmojis,
                          hintStyle: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.done)),
                  ],
                ),
              ),
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.center,
                tabs: [
                  if (_common.isNotEmpty) const Tab(icon: Icon(Icons.history)),
                  for (final group in emojiGroups)
                    Tab(child: Text(group.characters.first, style: const TextStyle(fontSize: 22))),
                ],
              ),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: controller,
                  builder: (context, value, _) {
                    final selected = value.text.characters.toSet();
                    return TabBarView(
                      children: [for (final group in groups) _buildGrid(context, group, selected)],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(BuildContext context, List<String> emojis, Set<String> selected) {
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 52),
      itemCount: emojis.length,
      itemBuilder: (context, index) {
        final emoji = emojis[index];
        return Material(
          color: selected.contains(emoji) ? Theme.of(context).colorScheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _toggle(emoji),
            child: Center(child: Text(emoji, style: const TextStyle(fontSize: 26))),
          ),
        );
      },
    );
  }
}

/// How many emojis WhatsApp allows for a sticker.
const _maxCount = 3;

/// Leaves out the first ones if there are too many.
String _limit(List<String> emojis) =>
    emojis.skip(emojis.length > _maxCount ? emojis.length - _maxCount : 0).join();

/// Removes everything but emojis, and the first ones if there are more than WhatsApp allows.
class _EmojiFormatter extends TextInputFormatter {
  const _EmojiFormatter();

  static final _emoji = RegExp(
    r"(©|®|[ -㌀]|\ud83c[퀀-\udfff]|\ud83d[퀀-\udfff]|\ud83e[퀀-\udfff])",
  );

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final emojis = newValue.text.characters.where(_emoji.hasMatch).toList();
    final text = _limit(emojis);
    if (text == newValue.text) return newValue;
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
