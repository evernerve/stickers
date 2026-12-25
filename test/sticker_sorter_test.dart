import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:stickers/src/data/sticker.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/data/sticker_sorter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String image;

  final packs = [
    for (final (title, emoji) in [("Love", "❤"), ("Sad", "😢")])
      StickerPack(title, "a", title, [
        Sticker("/$title.webp", [emoji], null),
      ], "1", false),
  ];

  setUp(() async {
    root = Directory.systemTemp.createTempSync("stickers_test").absolute;
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF00FF00), ui.BlendMode.src);
    final picture = await recorder.endRecording().toImage(8, 8);
    final data = await picture.toByteData(format: ui.ImageByteFormat.png);
    image = "${root.path}/image.png";
    File(image).writeAsBytesSync(data!.buffer.asUint8List());
  });

  tearDown(() => root.deleteSync(recursive: true));

  Response answer(String text) => Response.bytes(
    utf8.encode(
      jsonEncode({
        "candidates": [
          {
            "content": {
              "parts": [
                {"text": text},
              ],
            },
          },
        ],
      }),
    ),
    200,
  );

  StickerSorter sorter(Future<Response> Function(Request) handler) =>
      StickerSorter("key", client: MockClient(handler), retryDelays: const [Duration.zero]);

  test("the pack and emojis are taken from the answer", () async {
    final suggestion = await sorter((request) async {
      expect(request.headers["x-goog-api-key"], "key");
      expect(request.url.toString(), isNot(contains("key")));
      expect(request.body, contains("Sad"));
      return answer('{"pack": 1, "emojis": ["😢😭", "sad"]}');
    }).suggest(image, packs);
    expect(suggestion.pack, packs[1]);
    expect(suggestion.emojis, ["😢", "😭"]);
  });

  test("no pack may fit", () async {
    for (final index in [-1, 2]) {
      final suggestion = await sorter((_) async => answer('{"pack": $index, "emojis": []}')).suggest(image, packs);
      expect(suggestion.pack, isNull);
    }
  });

  test("it tries again after too many requests", () async {
    var requests = 0;
    final suggestion = await sorter((_) async {
      return ++requests == 1 ? Response("", 429) : answer('{"pack": 0, "emojis": []}');
    }).suggest(image, packs);
    expect(suggestion.pack, packs[0]);
  });

  test("errors of the API are shown", () async {
    await expectLater(
      sorter((_) async => Response('{"error": {"message": "API key not valid"}}', 400)).suggest(image, packs),
      throwsA(isA<StickerSorterException>().having((e) => e.message, "message", "API key not valid")),
    );
    await expectLater(
      sorter((_) async => answer("no JSON")).suggest(image, packs),
      throwsA(isA<StickerSorterException>()),
    );
  });
}
