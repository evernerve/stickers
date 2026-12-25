import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/dialogs/select_sticker_dialog.dart';
import 'package:stickers/src/fonts_api/fonts_registry.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/crop_page.dart';
import 'package:stickers/src/pages/cut_out_page.dart';
import 'package:stickers/src/pages/edit_page.dart';
import 'package:stickers/src/pages/sticker_packs_page.dart';
import 'package:stickers/src/settings/settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets("shots", (tester) async {
    debugDisableShadows = false;
    final flutter = Platform.environment["FLUTTER_ROOT"]!;
    await tester.runAsync(() async {
      for (final (family, file) in [("Roboto", "Roboto-Regular.ttf"), ("MaterialIcons", "MaterialIcons-Regular.otf")]) {
        final bytes = File("$flutter/bin/cache/artifacts/material_fonts/$file").readAsBytesSync();
        await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
    final root = Directory.systemTemp.createTempSync("ui").path;
    dataDir = packsDir = previewsDir = mediaCacheDir = cacheDir = root;
    await tester.runAsync(FontsRegistry.init);
    final random = Random(1);
    packs = [];
    await tester.runAsync(() async {
      for (final (p, (title, count)) in [("love stuff", 30), ("mad", 7), ("a rather long pack name", 16), ("cats", 3), ("bye", 12), ("dancing", 20), ("no", 1), ("uni", 9)].indexed) {
        final stickers = <Sticker>[];
        Directory("$root/$p").createSync();
        for (var i = 0; i < count; i++) {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          final color = Colors.primaries[random.nextInt(Colors.primaries.length)];
          canvas.drawCircle(const Offset(256, 256), 230, Paint()..color = color);
          canvas.drawCircle(const Offset(180, 200), 30, Paint());
          canvas.drawCircle(const Offset(332, 200), 30, Paint());
          canvas.drawRect(const Rect.fromLTWH(160, 330, 190, 24), Paint());
          final image = await recorder.endRecording().toImage(512, 512);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          File("$root/$p/$i.png").writeAsBytesSync(data!.buffer.asUint8List());
          stickers.add(Sticker("$root/$p/$i.png", ["❤"], null));
        }
        packs.add(StickerPack(title, "me", "$p", stickers, "1", p.isOdd));
      }
    });
    tester.view.physicalSize = const Size(360 * 1.5, 800 * 1.5);
    tester.view.devicePixelRatio = 1.5;
    tester.platformDispatcher.textScaleFactorTestValue = 1.15;
    final key = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      await settle();
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final text = base64Encode(data!.buffer.asUint8List());
        for (var i = 0; i < text.length; i += 4000) {
          // ignore: avoid_print
          print("SHOT $name ${text.substring(i, min(i + 4000, text.length))}");
        }
      });
      final error = tester.takeException();
      // ignore: avoid_print
      if (error != null) print("SHOTERROR $name $error");
    }

    Future<void> show(Widget page) => tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: "Roboto", colorSchemeSeed: Colors.lightBlue, brightness: Brightness.dark),
          locale: const Locale("de"),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: page,
        ),
      ),
    );

    await show(const StickerPacksPage());
    await shot("grid");
    await show(Scaffold(body: SelectStickerDialog(firstPack: packs[1], callback: (_) {})));
    await shot("picker");
    final path = packs[0].stickers.first.source;
    await show(EditPage(packs[0], 0, StickerMediaType.picture, mediaPath: path));
    await shot("editor");
    await show(CropPage(pack: packs[0], index: 0, imagePath: path));
    await settle();
    await tester.tap(find.byIcon(Icons.interests_outlined));
    await settle();
    await tester.tap(find.byIcon(Icons.favorite_border));
    await shot("crop");
    CutOutPage.open(tester.element(find.byType(CropPage)), original: path, current: path);
    await settle();
    final center = tester.getCenter(find.byKey(const ValueKey("canvas")));
    final first = await tester.startGesture(center - const Offset(80, 60));
    await first.moveBy(const Offset(100, 90));
    await first.up();
    await tester.pump();
    final gesture = await tester.startGesture(center + const Offset(60, -80));
    await gesture.moveBy(const Offset(-20, 40));
    await gesture.moveBy(const Offset(-20, 60));
    await shot("cutout");
    await gesture.up();
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
    debugDisableShadows = true;
  });
}
