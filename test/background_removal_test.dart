import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stickers/src/data/background_removal.dart';
import 'package:stickers/src/globals.dart';

void main() {
  const channel = MethodChannel("de.loicezt.stickers/methods");
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync("stickers_test").absolute;
    mediaCacheDir = root.path.replaceAll("\\", "/");
  });

  tearDown(() => root.deleteSync(recursive: true));

  Future<String> createImage(int width, int height) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF00FF00), ui.BlendMode.src);
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File("$mediaCacheDir/image.png")..writeAsBytesSync(data!.buffer.asUint8List());
    return file.path;
  }

  testWidgets("large images are scaled down before removing the background", (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      File(args["source"] as String).copySync(args["target"] as String);
      return null;
    });
    await tester.runAsync(() async {
      final cutout = await removeBackground(await createImage(4096, 1024));
      expect(cutout.size, const ui.Size(2048, 512));
      expect(cutout.file.existsSync(), isTrue);
      // The image and the cutout, but not what was sent to the model.
      expect(root.listSync(), hasLength(2));
    });
  });

  testWidgets("failures are told apart", (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: "MODEL_UNAVAILABLE"),
    );
    await tester.runAsync(() async {
      Object? error;
      try {
        await removeBackground(await createImage(10, 10));
      } catch (e) {
        error = e;
      }
      expect(BackgroundRemovalError.of(error!), BackgroundRemovalError.notReady);
    });
    expect(BackgroundRemovalError.of(PlatformException(code: "NO_SUBJECT")), BackgroundRemovalError.noSubject);
    expect(BackgroundRemovalError.of(const FormatException()), BackgroundRemovalError.other);
  });
}
