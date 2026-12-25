import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/pack_order.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/sticker_packs_page.dart';
import 'package:stickers/src/settings/settings.dart';
import 'package:stickers/src/widgets/pack_mosaic.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
    root = Directory.systemTemp.createTempSync("stickers_test").absolute;
    dataDir = packsDir = previewsDir = root.path.replaceAll("\\", "/");
    packs = [];
  });

  tearDown(() => root.deleteSync(recursive: true));

  StickerPack pack(String title, int stickers, int created, int modified) => StickerPack(
    title,
    "a",
    title,
    [for (var i = 0; i < stickers; i++) Sticker("$packsDir/$title/$i.webp", ["❤"], null)],
    "1",
    false,
    created: DateTime(created),
    modified: DateTime(modified),
  );

  test("packs are sorted", () {
    final packs = [pack("b", 1, 2020, 2025), pack("A", 3, 2022, 2023), pack("c", 1, 2021, 2024)];
    String sorted(PackOrder order, {bool reversed = false}) =>
        sortPacks(packs, order, reversed: reversed).map((pack) => pack.title).join();
    expect(sorted(PackOrder.manual), "bAc");
    expect(sorted(PackOrder.title), "Abc");
    expect(sorted(PackOrder.title, reversed: true), "cbA");
    expect(sorted(PackOrder.created), "Acb");
    expect(sorted(PackOrder.modified), "bcA");
    expect(sorted(PackOrder.count), "Abc");
  });

  test("the dates are stored, or taken from the files of older packs", () {
    final original = pack("a", 0, 2020, 2021);
    final stored = StickerPack.fromJson(jsonDecode(jsonEncode(original.toJson())));
    expect([stored.created, stored.modified], [original.created, original.modified]);

    final older = StickerPack("old", "a", "old", [
      for (final year in [2012, 2010, 2011])
        Sticker("$packsDir/$year.webp", ["❤"], null),
    ], "1", false);
    for (final year in [2012, 2010, 2011]) {
      File("$packsDir/$year.webp")
        ..writeAsStringSync("x")
        ..setLastModifiedSync(DateTime(year));
    }
    expect([older.created.year, older.modified.year], [2010, 2012]);
  });

  testWidgets("the order and view can be changed, and all packs removed from WhatsApp", (tester) async {
    final removed = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel("whatsapp_stickers_plus"), (
      call,
    ) async {
      if (call.method == "removeStickerPack") removed.add(call.arguments["identifier"] as String);
      return true;
    });
    packs = [pack("Beta", 1, 2020, 2020), pack("Alpha", 1, 2020, 2020)];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const StickerPacksPage(),
      ),
    );
    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    // Next to each other.
    double left(String title) => tester.getTopLeft(find.text(title)).dx;
    expect(top("Beta"), top("Alpha"));
    expect(left("Beta"), lessThan(left("Alpha")));

    await tester.tap(find.byIcon(Icons.view_agenda_outlined));
    await tester.pumpAndSettle();
    expect(top("Beta"), lessThan(top("Alpha")));

    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Name"));
    await tester.pumpAndSettle();
    expect(top("Alpha"), lessThan(top("Beta")));
    // The order of the user is kept.
    expect(packs.first.title, "Beta");

    await tester.tap(find.byIcon(Icons.grid_view));
    await tester.pumpAndSettle();
    expect(left("Alpha"), lessThan(left("Beta")));

    await tester.longPress(find.text("Alpha"));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.select_all));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Remove from WhatsApp"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Confirm"));
    await tester.pumpAndSettle();
    expect(removed, unorderedEquals(["Alpha", "Beta"]));

    await tester.longPress(find.text("Alpha"));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Change author"));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), "me");
    await tester.tap(find.text("Confirm"));
    await tester.pumpAndSettle();
    expect({for (final pack in packs) pack.title: pack.author}, {"Alpha": "me", "Beta": "a"});
  });

  test("a mosaic shows 16 stickers, which don't change", () {
    final large = pack("a", 30, 2020, 2020);
    expect(PackMosaic.choose(large).toSet(), hasLength(16));
    expect(PackMosaic.choose(large), PackMosaic.choose(large));
    expect(PackMosaic.choose(pack("b", 3, 2020, 2020)), hasLength(3));
  });
}
