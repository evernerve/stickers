import 'package:stickers/src/data/sticker_pack.dart';

/// What the list of packs is sorted by.
enum PackOrder {
  /// How the user arranged them, which is the order they are stored in.
  manual,
  title,
  created,
  modified,
  count,
}

/// A sorted copy of [packs]. The latest or largest ones come first, unless it's [reversed].
List<StickerPack> sortPacks(List<StickerPack> packs, PackOrder order, {bool reversed = false}) {
  // Only once for each, as finding them can take a while.
  final Map<StickerPack, Comparable<Object>> keys = switch (order) {
    PackOrder.manual => {for (final (i, pack) in packs.indexed) pack: i},
    PackOrder.title => {for (final pack in packs) pack: pack.title.toLowerCase()},
    PackOrder.created => {for (final pack in packs) pack: -pack.created.millisecondsSinceEpoch},
    PackOrder.modified => {for (final pack in packs) pack: -pack.modified.millisecondsSinceEpoch},
    PackOrder.count => {for (final pack in packs) pack: -pack.stickers.length},
  };
  final sorted = packs.indexed.toList()
    ..sort((a, b) {
      final result = Comparable.compare(keys[a.$2]!, keys[b.$2]!);
      // Those that are equal keep their order, which sorting doesn't guarantee.
      return result == 0 ? a.$1.compareTo(b.$1) : result;
    });
  final result = [for (final (_, pack) in sorted) pack];
  return reversed ? result.reversed.toList() : result;
}
