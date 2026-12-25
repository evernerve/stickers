import 'package:characters/characters.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker_pack.dart';

/// Groups the emojis of stickers by what they are used to express.
///
/// Mostly follows the categories of WhatsApp, see https://github.com/WhatsApp/stickers/wiki/Tag-your-stickers-with-Emojis
enum Mood {
  love("❤", "😍😘💕😻💑💏🧡💛💚💙💜🖤❣💞💓💗💖💘💝💟♥💌💋🥰😚😙👄🌹😽💐🤗🫂"),
  funny("😂", "🤣😆😹😝😜🤪🤡😛"),
  happy("😊", "😀😃😄😁🙂😺😸☺😌😉😇🤩"),
  cool("😎", "😏😈🔥💅👑💪"),
  sad("😢", "☹😣😖😫😩😭😞😔😟😥😿😓💔🙁🥺🤕💀🪦"),
  angry("😡", "😤😠😾🤬👿💢👺😒🙄🖕👊🔪🔫"),
  shocked("😱", "😯😦😧😮😲🙀🤯😳❗❕😨😰😬"),
  confused("🤔", "❓❔🤨🤷😕👀🧐😅"),
  yes("👍", "👌✅🤝🙏👏💯🫡"),
  no("👎", "🚫❌🙅🛑⛔✋"),
  party("🎉", "🎊🎁🎈👯💃🕺⭐✨💫🎇🎆🍻🥂🍾🎂🍰🥳🎶"),
  greeting("👋", "✌🚪🏃"),
  sleepy("😴", "🌙🥱💤☀🛌🌛☕");

  const Mood(this.emoji, this._others);

  /// Stands for the mood.
  final String emoji;
  final String _others;

  Set<String> get emojis => {emoji, ..._others.characters.map(normalizeEmoji)};

  String label(AppLocalizations l10n) => switch (this) {
    Mood.love => l10n.moodLove,
    Mood.funny => l10n.moodFunny,
    Mood.happy => l10n.moodHappy,
    Mood.cool => l10n.moodCool,
    Mood.sad => l10n.moodSad,
    Mood.angry => l10n.moodAngry,
    Mood.shocked => l10n.moodShocked,
    Mood.confused => l10n.moodConfused,
    Mood.yes => l10n.moodYes,
    Mood.no => l10n.moodNo,
    Mood.party => l10n.moodParty,
    Mood.greeting => l10n.moodGreeting,
    Mood.sleepy => l10n.moodSleepy,
  };
}

/// [emoji] without skin tone and variation selectors, so that all its variants are found.
String normalizeEmoji(String emoji) => String.fromCharCodes(
  emoji.runes.where((rune) => rune != 0xFE0F && rune != 0xFE0E && (rune < 0x1F3FB || rune > 0x1F3FF)),
);

typedef StickerMatch = ({StickerPack pack, int index});

/// Finds the stickers in [packs] that match all words of [query] and, if given, [mood].
///
/// Words match the title of a pack, the emojis of a sticker, or the [moodLabels] its emojis belong to. Stickers come
/// first if their first emoji is one that was searched for, as it describes them best.
List<StickerMatch> searchStickers(
  List<StickerPack> packs,
  String query, {
  Mood? mood,
  Map<Mood, String> moodLabels = const {},
}) {
  final words = query.toLowerCase().split(RegExp(r"\s+")).where((word) => word.isNotEmpty).toList();
  // The emojis that each word stands for.
  final wordEmojis = [
    for (final word in words)
      {
        ...word.characters.where((c) => c.runes.first > 0x2000).map(normalizeEmoji),
        for (final MapEntry(key: mood, value: label) in moodLabels.entries)
          // Short words would match almost everything.
          if (word.length > 1 && label.toLowerCase().split(" ").any((part) => part.startsWith(word))) ...mood.emojis,
      },
  ];
  final moodEmojis = mood?.emojis;
  final searched = {...?moodEmojis, for (final emojis in wordEmojis) ...emojis};

  final best = <StickerMatch>[];
  final others = <StickerMatch>[];
  for (final pack in packs) {
    final title = pack.title.toLowerCase();
    for (final (index, sticker) in pack.stickers.indexed) {
      final emojis = sticker.emojis.map(normalizeEmoji).toList();
      if (moodEmojis != null && !emojis.any(moodEmojis.contains)) continue;
      final matchesAll = words.indexed.every(
        (word) => title.contains(word.$2) || emojis.any(wordEmojis[word.$1].contains),
      );
      if (!matchesAll) continue;
      (emojis.isNotEmpty && searched.contains(emojis.first) ? best : others).add((pack: pack, index: index));
    }
  }
  return [...best, ...others];
}
