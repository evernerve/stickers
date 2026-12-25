import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart';
import 'package:stickers/src/data/sticker_pack.dart';

/// Where users get a key for the Gemini API.
const geminiKeyUrl = "https://aistudio.google.com/apikey";

/// Google keeps this one up to date.
const _model = "gemini-flash-latest";
final _apiUrl = Uri.parse("https://generativelanguage.googleapis.com/v1beta/models/$_model:generateContent");

/// Enough to see what a sticker is about.
const _imageSize = 384;

/// What the model thinks of a sticker.
class StickerSuggestion {
  const StickerSuggestion(this.pack, this.emojis);

  /// The pack it fits in best, or null if there is none.
  final StickerPack? pack;

  /// Those it should be tagged with, which may be empty.
  final List<String> emojis;
}

class StickerSorterException implements Exception {
  const StickerSorterException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Finds the pack for stickers with Gemini, a model of Google, using an API key of the user.
///
/// It's sent the images, and the titles of packs along with the emojis of their stickers.
class StickerSorter {
  StickerSorter(this._apiKey, {Client? client, this.retryDelays = _defaultRetryDelays}) : _client = client ?? Client();

  static const _defaultRetryDelays = [Duration(seconds: 5), Duration(seconds: 20), Duration(seconds: 40)];

  final String _apiKey;
  final Client _client;

  /// How long to wait before trying again when there were too many requests.
  final List<Duration> retryDelays;

  void close() => _client.close();

  /// Suggests one of [candidates] for the image at [path].
  Future<StickerSuggestion> suggest(String path, List<StickerPack> candidates) async {
    final image = await _encodeImage(path);
    final body = jsonEncode({
      "contents": [
        {
          "parts": [
            {
              "inlineData": {"mimeType": "image/png", "data": base64Encode(image)},
            },
            {"text": _prompt(candidates)},
          ],
        },
      ],
      "generationConfig": {
        "responseFormat": {
          "text": {
            "mimeType": "application/json",
            "schema": {
              "type": "object",
              "properties": {
                "pack": {"type": "integer", "description": "The number of the pack, or -1 if none fits"},
                "emojis": {
                  "type": "array",
                  "items": {"type": "string"},
                  "description": "One to three emojis",
                },
              },
              "required": ["pack", "emojis"],
            },
          },
        },
      },
    });
    for (var attempt = 0; ; attempt++) {
      final response = await _client
          .post(_apiUrl, headers: {"x-goog-api-key": _apiKey, "Content-Type": "application/json"}, body: body)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode == 200) return _parse(utf8.decode(response.bodyBytes), candidates);
      final isTemporary = response.statusCode == 429 || response.statusCode == 503;
      if (!isTemporary || attempt >= retryDelays.length) throw StickerSorterException(_errorMessage(response));
      await Future<void>.delayed(retryDelays[attempt]);
    }
  }

  static String _prompt(List<StickerPack> candidates) {
    final list = [
      for (final (i, pack) in candidates.indexed)
        "$i: ${jsonEncode(pack.title)} ${_commonEmojis(pack).join(" ")}".trimRight(),
    ].join("\n");
    return "This is a sticker for a messenger. The packs below have a number, a title, and the emojis their stickers "
        "are tagged with most. Choose the pack it fits in best, by what someone would express when sending it: its "
        "mood or intent matters more than who or what is shown, and any text in it matters most. Answer -1 if no pack "
        "fits. Also choose one to three emojis that express the same, starting with the best one.\n\n$list";
  }

  static List<String> _commonEmojis(StickerPack pack) {
    final counts = <String, int>{};
    for (final emoji in pack.stickers.expand((sticker) => sticker.emojis)) {
      counts[emoji] = (counts[emoji] ?? 0) + 1;
    }
    final sorted = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return sorted.take(4).toList();
  }

  static StickerSuggestion _parse(String body, List<StickerPack> candidates) {
    try {
      final parts = jsonDecode(body)["candidates"][0]["content"]["parts"] as List;
      final text = parts.where((part) => part["thought"] != true).map((part) => part["text"] ?? "").join();
      final answer = jsonDecode(text) as Map<String, dynamic>;
      final index = (answer["pack"] as num).toInt();
      final emojis = [
        for (final emoji in answer["emojis"] as List)
          // The model may answer with text, or several emojis at once.
          ...(emoji as String).characters.where((c) => c.runes.first > 0x2000),
      ];
      return StickerSuggestion(
        index >= 0 && index < candidates.length ? candidates[index] : null,
        emojis.toSet().take(3).toList(),
      );
    } catch (e) {
      debugPrint("Unexpected answer: $body");
      // For example when the image was blocked.
      throw const StickerSorterException("Gemini didn't give a usable answer");
    }
  }

  static String _errorMessage(Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes))["error"]["message"] as String;
    } catch (_) {
      return "HTTP ${response.statusCode}";
    }
  }

  /// The image, or its first frame, as a small PNG.
  static Future<Uint8List> _encodeImage(String path) async {
    if (!await File(path).exists()) throw FileSystemException("Missing image", path);
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final scale = min(1.0, _imageSize / max(width, height));
        return ui.TargetImageSize(
          width: max(1, (width * scale).round()),
          height: max(1, (height * scale).round()),
        );
      },
    );
    final ui.Image image;
    try {
      image = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}
