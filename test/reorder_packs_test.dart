import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/sticker_packs_page.dart';
import 'package:stickers/src/settings/settings.dart';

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

  testWidgets("packs can be reordered, which is saved", (tester) async {
    packs = [
      for (final title in ["First", "Second", "Third"]) StickerPack(title, "a", title, [], "1", false),
    ];
    await tester.pumpWidget(app(const StickerPacksPage()));
    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.swap_vert));
    await tester.pumpAndSettle();

    final rowHeight = tester.getCenter(find.text("Second")).dy - tester.getCenter(find.text("First")).dy;
    final gesture = await tester.startGesture(tester.getCenter(find.byIcon(Icons.drag_handle).first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(Offset(0, rowHeight * .25));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(packs.map((pack) => pack.title), ["Second", "First", "Third"]);

    // Files are only written outside of the fake time.
    final file = File("$packsDir/packs.json");
    for (var i = 0; i < 100 && !file.existsSync(); i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    final saved = jsonDecode(file.readAsStringSync()) as List;
    expect(saved.map((pack) => pack["title"]), ["Second", "First", "Third"]);

    await tester.tap(find.byIcon(Icons.check));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNothing);
  });
}
