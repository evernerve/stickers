import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/fonts_api/fonts_registry.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/crop_page.dart';
import 'package:stickers/src/pages/edit_page.dart';
import 'package:stickers/src/settings/settings.dart';

/// Editing a sticker that is already in a pack.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;

  setUpAll(() async {
    final fonts = Directory.systemTemp.createTempSync("editor_test_fonts");
    addTearDown(() => fonts.deleteSync(recursive: true));
    dataDir = fonts.path;
    await FontsRegistry.init();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.load();
    root = Directory.systemTemp.createTempSync("editor_test").absolute;
    dataDir = root.path.replaceAll("\\", "/");
    packsDir = previewsDir = mediaCacheDir = cacheDir = dataDir;
  });

  tearDown(() => root.deleteSync(recursive: true));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final path = "$packsDir/sticker.png";
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(Colors.green, ui.BlendMode.src);
      final image = await recorder.endRecording().toImage(512, 512);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(data!.buffer.asUint8List());
    });
    final pack = StickerPack("a", "a", "a", [
      Sticker(path, ["❤"], null),
    ], "1", false);
    packs = [pack];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        onGenerateRoute: (routeSettings) => MaterialPageRoute(
          settings: routeSettings,
          builder: (_) => routeSettings.name == EditPage.routeName
              ? EditPage(pack, 0, StickerMediaType.picture, mediaPath: path)
              : const Scaffold(),
        ),
      ),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed(EditPage.routeName);
    await settle(tester);
  }

  testWidgets("text can be added", (tester) async {
    await openEditor(tester);
    await tester.tap(find.byIcon(Icons.format_size).first);
    await settle(tester);
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(EditableText), "Hello");
    await settle(tester);
    await tester.tap(find.text("Done").last);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(EditableText), findsNothing);
    // The outline and the text itself.
    expect(find.text("Hello"), findsNWidgets(2));
  });

  testWidgets("the background can be removed and restored", (tester) async {
    messenger.setMockMethodCallHandler(const MethodChannel("de.loicezt.stickers/methods"), (call) async {
      if (call.method != "removeBackground") return null;
      final args = call.arguments as Map;
      File(args["source"] as String).copySync(args["target"] as String);
      return null;
    });
    await openEditor(tester);
    await tester.tap(find.byIcon(Icons.auto_fix_high));
    await settle(tester);
    expect(find.text("Restore background"), findsOneWidget);
    await tester.tap(find.text("Restore background"));
    await settle(tester);
    expect(find.text("Remove background"), findsOneWidget);
  });

  testWidgets("the crop page is opened", (tester) async {
    await openEditor(tester);
    await tester.tap(find.text("Crop"));
    await settle(tester);
    expect(find.byType(CropPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
