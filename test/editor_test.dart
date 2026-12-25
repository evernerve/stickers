import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_editor_common/image_editor_common.dart';
import 'package:image_editor_platform_interface/image_editor_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/fonts_api/fonts_registry.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/cut_out_page.dart';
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

  /// Files are copied instead of being changed by Android.
  void mockAndroid() {
    ImageEditorPlatform.instance = ImageEditorCommon();
    messenger.setMockMethodCallHandler(const MethodChannel("de.loicezt.stickers/methods"), (call) async {
      if (call.method == "encodeWebp") return Uint8List.fromList([1, 2, 3]);
      if (call.method != "removeBackground") return null;
      final args = call.arguments as Map;
      File(args["source"] as String).copySync(args["target"] as String);
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel("com.fluttercandies/image_editor"), (call) async {
      return File("$packsDir/sticker.png").readAsBytesSync();
    });
  }

  /// The color in the middle of the image in [file].
  Future<Color> centerOf(WidgetTester tester, File file) async => (await tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    final data = (await image.toByteData())!;
    final offset = (image.height ~/ 2 * image.width + image.width ~/ 2) * 4;
    return Color.fromARGB(
      data.getUint8(offset + 3),
      data.getUint8(offset),
      data.getUint8(offset + 1),
      data.getUint8(offset + 2),
    );
  }))!;

  testWidgets("the background can be removed and restored", (tester) async {
    mockAndroid();
    await openEditor(tester);
    await tester.tap(find.byIcon(Icons.auto_fix_high));
    await settle(tester);
    // Opens on its own, to correct it.
    expect(find.byType(CutOutPage), findsOneWidget);
    await tester.tap(find.text("Done").last);
    await settle(tester);
    expect(find.byType(CutOutPage), findsNothing);
    expect(find.text("Restore background"), findsOneWidget);

    await tester.tap(find.byIcon(Icons.undo).last);
    await settle(tester);
    expect(find.text("Remove background"), findsOneWidget);
    await tester.tap(find.byIcon(Icons.redo).last);
    await settle(tester);
    expect(find.text("Restore background"), findsOneWidget);
  });

  testWidgets("images can be cut out with a brush and a lasso", (tester) async {
    await openEditor(tester);
    final path = "$packsDir/sticker.png";
    CutOutResult? result;
    Future<void> open() async {
      result = null;
      CutOutPage.open(
        tester.element(find.byType(EditPage)),
        original: path,
        current: path,
      ).then((value) => result = value);
      await settle(tester);
    }

    Future<void> done() async {
      await tester.tap(find.text("Done").last);
      await settle(tester);
    }

    Future<void> drawAround(Offset center, double radius) async {
      final gesture = await tester.startGesture(center + Offset(-radius, -radius));
      for (final corner in [Offset(radius, -radius), Offset(radius, radius), Offset(-radius, radius)]) {
        await gesture.moveTo(center + corner);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
    }

    final canvas = find.byKey(const ValueKey("canvas"));
    await open();
    await tester.tapAt(tester.getCenter(canvas));
    await tester.pump();
    await done();
    expect((await centerOf(tester, result!.file)).a, 0);
    expect(result!.kept, isNull);

    await open();
    await tester.tapAt(tester.getCenter(canvas));
    await tester.pump();
    await tester.tap(find.text("Restore"));
    await tester.pump();
    await tester.tapAt(tester.getCenter(canvas));
    await tester.pump();
    await done();
    expect((await centerOf(tester, result!.file)).a, 1);

    await open();
    await tester.tap(find.byIcon(Icons.gesture));
    await tester.pump();
    expect(find.text("Keep only this"), findsOneWidget);
    await drawAround(tester.getCenter(canvas), 50);
    await done();
    expect((await centerOf(tester, result!.file)).a, 1);
    expect(result!.kept!.center.dx, closeTo(.5, .05));
    expect(result!.kept!.width, lessThan(.5));

    // Two fingers zoom instead of drawing.
    await open();
    final center = tester.getCenter(canvas);
    final first = await tester.startGesture(center - const Offset(20, 0));
    final second = await tester.startGesture(center + const Offset(20, 0), pointer: 9);
    await second.moveBy(const Offset(60, 0));
    await first.up();
    await second.up();
    await tester.pump();
    await done();
    expect(result, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets("leaving without changes doesn't ask", (tester) async {
    await openEditor(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(EditPage), findsNothing);
  });

  testWidgets("saving a cropped sticker replaces it", (tester) async {
    mockAndroid();
    await openEditor(tester);
    final previous = packs.single.stickers.single.source;
    await tester.tap(find.text("Crop"));
    await settle(tester);
    expect(find.byType(CropPage), findsOneWidget);
    await tester.tap(find.text("Done").last);
    await settle(tester);
    expect(find.byType(CropPage), findsNothing);
    await tester.tap(find.text("Save"));
    // Each access to a file takes a turn.
    for (var i = 0; i < 20 && find.byType(EditPage).evaluate().isNotEmpty; i++) {
      await settle(tester);
    }
    expect(tester.takeException(), isNull);
    final texts = [for (final text in tester.widgetList<Text>(find.byType(Text))) text.data];
    expect(find.byType(EditPage), findsNothing, reason: "$texts");
    final sticker = packs.single.stickers.single;
    expect(sticker.source, isNot(previous));
    expect(File(sticker.source).readAsBytesSync(), [1, 2, 3]);
    expect(find.byType(EditPage), findsNothing);
  });
}
