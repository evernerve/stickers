import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/dialogs/select_sticker_dialog.dart';
import 'package:stickers/src/globals.dart';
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

  StickerPack pack(String title, int count) => StickerPack(
    title,
    "a",
    title,
    [
      for (var i = 0; i < count; i++) Sticker("$packsDir/$title/$i.webp", ["❤"], null),
    ],
    "1",
    false,
  );

  testWidgets("stickers are grouped by pack, starting with the given one", (tester) async {
    packs = [pack("First", 1), pack("Empty", 0), pack("Second", 2)];
    Sticker? chosen;
    await tester.pumpWidget(
      app(Scaffold(body: SelectStickerDialog(firstPack: packs.last, callback: (sticker) => chosen = sticker))),
    );
    expect(find.text("Empty"), findsNothing);
    expect(tester.getTopLeft(find.text("Second")).dy, lessThan(tester.getTopLeft(find.text("First")).dy));
    // Two icons, and the stickers of the first pack.
    expect(find.byType(StickerThumbnail), findsNWidgets(4));

    await tester.tap(find.text("Second"));
    await tester.pumpAndSettle();
    expect(find.byType(StickerThumbnail), findsNWidgets(2));

    await tester.tap(find.text("First"));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(StickerThumbnail).last);
    expect(chosen, packs.first.stickers.single);
  });
}
