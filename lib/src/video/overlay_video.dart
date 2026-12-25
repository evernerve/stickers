import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:stickers/src/data/sticker_render.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/util.dart';
import 'package:stickers/src/video/common.dart';
import 'package:stickers/src/video/overlay_encode.dart';

/// Creates an animated sticker from the video at [path], with [overlay] drawn over it.
///
/// If [maxBytes] is 0 it has a high quality, to be edited again.
Future<Uint8List> videoToSticker(
  String path, {
  ui.Image? overlay,
  int maxBytes = 0,
  void Function(double progress)? onProgress,
}) async {
  final overlayFile = File("$mediaCacheDir/overlay_${uid()}.webp");
  final output = File("$mediaCacheDir/exported_${uid()}.webp");
  final service = OverlayAndEncodeService();
  final image = overlay ?? await _transparent();
  try {
    await overlayFile.writeAsBytes(await encodeWebp(image, const WebPConfig(lossless: true)));
    await service.start(
      videoFile: path,
      overlayFile: overlayFile.path,
      outputFile: output.path,
      maxBytes: maxBytes,
    );
    await for (final update in service.progressStream) {
      if (update.status == Status.SUCCESS) break;
      if (update.status == Status.RUNNING) onProgress?.call(update.progress);
      if (update.status == Status.FAILED || update.status == Status.CANCELLED) {
        throw Exception("Couldn't encode the video");
      }
    }
    return await output.readAsBytes();
  } finally {
    if (overlay == null) image.dispose();
    service.dispose();
    for (final file in [overlayFile, output]) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }
}

Future<ui.Image> _transparent() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(stickerSize, stickerSize);
  } finally {
    picture.dispose();
  }
}
