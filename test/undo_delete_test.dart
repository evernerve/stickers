import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/load_store.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/settings/settings.dart';
import 'package:stickers/src/util.dart';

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

  StickerPack pack(String id, int count) {
    final stickers = [
      for (var i = 0; i < count; i++) Sticker("$packsDir/$id/$i.webp", ["😀"], null),
    ];
    for (final sticker in stickers) {
      File(sticker.source)
        ..createSync(recursive: true)
        ..writeAsStringSync("x");
    }
    return StickerPack(id, "a", id, stickers, "1", false);
  }

  List<String> savedTitles() => [
    for (final pack in jsonDecode(File("$packsDir/packs.json").readAsStringSync()) as List) pack["title"],
  ];

  test("deleted packs are restored where they were", () async {
    packs = [for (final id in ["a", "b", "c", "d"]) pack(id, 1)];
    final trashed = await trashPacks([packs[2], packs[0]]);
    expect(packs.map((pack) => pack.title), ["b", "d"]);
    expect(savedTitles(), ["b", "d"]);
    expect(Directory("$packsDir/a").existsSync(), isFalse);

    for (final pack in trashed) {
      await pack.restore();
    }
    expect(packs.map((pack) => pack.title), ["a", "b", "c", "d"]);
    expect(savedTitles(), ["a", "b", "c", "d"]);
    expect(packs.every((pack) => File(pack.stickers.single.source).existsSync()), isTrue);
  });

  test("the files of packs that aren't restored are deleted", () async {
    packs = [pack("a", 1), pack("b", 1)];
    await deletePack(packs.first);
    expect(Directory(packsDir).listSync().whereType<Directory>(), hasLength(1));
  });

  test("deleted stickers are restored where they were", () async {
    final p = pack("a", 5);
    packs = [p];
    final stickers = p.stickers.toList();
    p.trayIcon = stickers[3].source;
    final trashed = await trashStickers(p, [3, 0]);
    expect(p.stickers, [stickers[1], stickers[2], stickers[4]]);
    expect(p.trayIcon, isNull);
    expect(File(stickers[0].source).existsSync(), isTrue);

    await trashed.restore();
    expect(p.stickers, stickers);
    expect(p.trayIcon, stickers[3].source);

    await (await trashStickers(p, [1])).delete();
    expect(File(stickers[1].source).existsSync(), isFalse);
  });

  testWidgets("deleting packs can be undone", (tester) async {
    packs = [pack("a", 1)];
    late BuildContext context;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    deletePacksWithUndo(context, packs.toList());
    expect(packs, isEmpty);
    // Files need real time.
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    await tester.tap(find.text("Undo"));
    await settle();
    expect(packs.single.title, "a");
    expect(File(packs.single.stickers.single.source).existsSync(), isTrue);
  });
}
