import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/data/sticker_search.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/sticker_search_page.dart';
import 'package:stickers/src/settings/settings.dart';
import 'package:stickers/src/widgets/sticker_thumbnail.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
    root = Directory.systemTemp.createTempSync("stickers_test").absolute;
    dataDir = root.path.replaceAll("\\", "/");
    packsDir = "$dataDir/packs";
    previewsDir = "$dataDir/previews";
    Directory(packsDir).createSync();
    packs = [];
  });

  tearDown(() => root.deleteSync(recursive: true));

  Widget app(Widget home) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );

  StickerPack pack(String title, List<List<String>> emojis) => StickerPack(
    title,
    "a",
    title,
    [for (final (i, e) in emojis.indexed) Sticker("$packsDir/$title/$i.webp", e, null)],
    "1",
    false,
  );

  List<(String, int)> search(String query, {Mood? mood}) => [
    for (final match in searchStickers(
      packs,
      query,
      mood: mood,
      moodLabels: {Mood.sad: "Sad", Mood.sleepy: "Good night"},
    ))
      (match.pack.title, match.index),
  ];

  test("stickers are found by emoji, mood and pack", () {
    packs = [
      pack("Cats", [
        ["❤️", "😢"],
        ["😢"],
        ["👍🏽"],
      ]),
      pack("Dogs", [
        ["😭"],
        ["🌙"],
      ]),
    ];
    expect(search(""), hasLength(5));
    expect(search("dog"), [("Dogs", 0), ("Dogs", 1)]);
    // Those it describes best come first.
    expect(search("😢"), [("Cats", 1), ("Cats", 0)]);
    // Variants of an emoji are the same.
    expect(search("👍"), [("Cats", 2)]);
    expect(search("❤"), [("Cats", 0)]);
    expect(search("sad"), [("Cats", 1), ("Dogs", 0), ("Cats", 0)]);
    expect(search("night"), [("Dogs", 1)]);
    expect(search("cats sad"), [("Cats", 1), ("Cats", 0)]);
    expect(search("", mood: Mood.sad), [("Cats", 1), ("Dogs", 0), ("Cats", 0)]);
    expect(search("dogs", mood: Mood.love), isEmpty);
  });

  test("no emoji stands for two moods", () {
    final all = [for (final mood in Mood.values) ...mood.emojis];
    expect(all.length, all.toSet().length);
  });

  testWidgets("the results can be filtered by mood", (tester) async {
    packs = [
      pack("Cats", [
        ["❤"],
        ["😢"],
      ]),
    ];
    await tester.pumpWidget(app(const StickerSearchPage()));
    await tester.pump();
    expect(find.byType(StickerThumbnail), findsNWidgets(2));
    await tester.tap(find.textContaining("Love"));
    await tester.pump();
    expect(find.byType(StickerThumbnail), findsOneWidget);
    await tester.enterText(find.byType(TextField), "dogs");
    await tester.pump();
    expect(find.text("No stickers found"), findsOneWidget);
  });
}
