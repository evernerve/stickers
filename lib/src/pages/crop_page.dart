import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/data/background_removal.dart';
import 'package:stickers/src/data/crop_shape.dart';
import 'package:stickers/src/data/load_store.dart';
import 'package:stickers/src/data/sticker_pack.dart';
import 'package:stickers/src/dialogs/error_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/pages/cut_out_page.dart';
import 'package:stickers/src/pages/default_page.dart';
import 'package:stickers/src/util.dart';
import 'package:stickers/src/widgets/crop_aspect_ratio_selector.dart';
import 'package:stickers/src/widgets/crop_shape_button.dart';
import 'package:stickers/src/widgets/crop_view.dart';

class CropPage extends StatefulWidget {
  final StickerPack pack;
  final int index;
  final String imagePath;
  final bool returnCrop;

  /// Whether to return a [CropResult], whose files the caller must delete, instead of opening the editor.
  final bool returnFile;

  /// The image before its background was removed, if it was. Cropped in the same way for [returnFile].
  final String? backgroundPath;

  const CropPage({
    required this.pack,
    required this.index,
    required this.imagePath,
    this.returnCrop = false,
    this.returnFile = false,
    this.backgroundPath,
    super.key,
  });

  static const routeName = "/crop";

  @override
  State<CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<CropPage> {
  late final _image = FileImage(File(widget.imagePath));
  late final _imageListener = ImageStreamListener(_onImage, onError: _onImageError);
  ImageStream? _imageStream;

  /// Size of the image in pixels, once it's loaded.
  Size? _imageSize;

  /// Clockwise, and not limited to a full turn.
  int _quarterTurns = 0;

  /// As fractions of the rotated image.
  Rect _crop = const Rect.fromLTRB(0, 0, 1, 1);
  CropShape _shape = CropShape.rectangle;

  /// The part that was kept when it was cut out, as fractions of the image.
  Rect? _suggestedCrop;

  bool _saving = false;

  /// The image without its background, once it was removed.
  Cutout? _cutout;
  bool _useCutout = false;
  bool _removingBackground = false;
  late final bool _isSupported = isSupportedImage(widget.imagePath);

  @override
  void initState() {
    super.initState();
    if (_isSupported) {
      _imageStream = _image.resolve(ImageConfiguration.empty)..addListener(_imageListener);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showUnsupported());
    }
  }

  Future<void> _showUnsupported() async {
    if (!mounted) return;
    await showUnsupportedFormatDialog(context);
    if (mounted) Navigator.of(context).pop();
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    final size = Size(info.image.width.toDouble(), info.image.height.toDouble());
    info.dispose();
    // Animated images call this for each frame.
    if (size == _imageSize) return;
    _imageSize = size;
    if (!synchronousCall) setState(() {});
  }

  void _onImageError(Object error, StackTrace? stackTrace) {
    debugPrint("Couldn't load ${widget.imagePath}: $error");
    if (_imageSize == null) _showUnsupported();
  }

  @override
  void dispose() {
    _imageStream?.removeListener(_imageListener);
    _cutout?.file.delete().ignore();
    super.dispose();
  }

  Future<void> _toggleBackground() async {
    if (_cutout != null) {
      setState(() => _useCutout = !_useCutout);
      return;
    }
    setState(() => _removingBackground = true);
    try {
      final cutout = await removeBackground(widget.imagePath);
      if (!mounted) {
        await cutout.file.delete();
        return;
      }
      _cutout = cutout;
      _useCutout = true;
      await _cutOut();
    } catch (error) {
      debugPrint("Couldn't remove the background: $error");
      if (!mounted) return;
      showBackgroundRemovalError(context, error);
    } finally {
      if (mounted) setState(() => _removingBackground = false);
    }
  }

  Future<void> _cutOut() async {
    final previous = _useCutout ? _cutout : null;
    final result = await CutOutPage.open(
      context,
      original: widget.imagePath,
      current: previous?.file.path ?? widget.imagePath,
    );
    if (result == null) return;
    if (!mounted) {
      result.file.delete().ignore();
      return;
    }
    final replaced = _cutout;
    setState(() {
      _cutout = (file: result.file, size: result.size);
      _useCutout = true;
      // Most of the image is empty now.
      _suggestedCrop = result.kept ?? _suggestedCrop;
    });
    replaced?.file.delete().ignore();
  }

  void _rotate(int quarterTurns) {
    setState(() {
      _quarterTurns += quarterTurns;
      if (_aspectRatio != null) _aspectRatio = 1 / _aspectRatio!;
    });
  }

  double? _aspectRatio = settings.defaultAspectRatio.value;
  bool _stretch = settings.defaultStretch.value;

  @override
  Widget build(BuildContext context) {
    if (!_isSupported) {
      return const Scaffold(body: SizedBox.expand());
    }
    return DefaultActivity(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.cropYourSticker),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                // The clip and empty BoxDecoration is intentional, sometimes the done button doesn't appear otherwise
                // See: https://github.com/lolocomotive/stickers/issues/1
                clipBehavior: Clip.antiAlias,
                decoration: const BoxDecoration(),
                child: _imageSize == null
                    ? const Center(child: CircularProgressIndicator())
                    : CropView(
                        contentSize: _imageSize!,
                        quarterTurns: _quarterTurns,
                        aspectRatio: _aspectRatio,
                        showChecker: true,
                        shape: _shape,
                        suggestedCrop: _suggestedCrop,
                        onCropChanged: (crop) => _crop = crop,
                        child: Image(
                          image: _useCutout ? FileImage(_cutout!.file) : _image,
                          gaplessPlayback: true,
                          fit: BoxFit.fill,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: AppLocalizations.of(context)!.rotateLeft,
                      onPressed: () => _rotate(-1),
                      icon: Icon(Icons.rotate_left),
                    ),
                    IconButton(
                      tooltip: AppLocalizations.of(context)!.rotateRight,
                      onPressed: () => _rotate(1),
                      icon: Icon(Icons.rotate_right),
                    ),
                    CropShapeButton(
                      shape: _shape,
                      onChanged: _saving ? null : (shape) => setState(() => _shape = shape),
                    ),
                    IconButton(
                      tooltip: AppLocalizations.of(context)!.removeBackground,
                      isSelected: _useCutout,
                      onPressed: _removingBackground || _saving || _imageSize == null ? null : _toggleBackground,
                      icon: _removingBackground
                          ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
                          : const Icon(Icons.auto_fix_high),
                    ),
                    IconButton(
                      tooltip: AppLocalizations.of(context)!.cutOut,
                      onPressed: _removingBackground || _saving || _imageSize == null ? null : _cutOut,
                      icon: const Icon(Icons.content_cut),
                    ),
                  ],
                ),
                SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CropAspectRatioSelector(
                        aspectRatio: _aspectRatio,
                        onChanged: (v) {
                          setState(() {
                            _aspectRatio = v;
                          });
                        },
                      ),
                      SizedBox(
                        height: 4,
                      ),
                      SegmentedButton<bool>(
                        multiSelectionEnabled: false,
                        emptySelectionAllowed: false,
                        showSelectedIcon: false,
                        onSelectionChanged: (value) {
                          setState(() {
                            _stretch = value.first;
                          });
                        },
                        segments: [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.fit_screen),
                            label: Text(AppLocalizations.of(context)!.fit),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.fullscreen),
                            label: Text(AppLocalizations.of(context)!.stretch),
                          ),
                        ],
                        selected: {_stretch},
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: FilledButton(
                        onPressed: _saving || _removingBackground || _imageSize == null ? null : _onDone,
                        child: Text(
                          widget.returnCrop
                              ? AppLocalizations.of(context)!.saveCrop
                              : AppLocalizations.of(context)!.done,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onDone() async {
    if (_saving) return;
    final cutout = _useCutout ? _cutout : null;
    final imageSize = cutout?.size ?? _imageSize!;
    final size = _quarterTurns.isEven ? imageSize : imageSize.flipped;
    // Whole pixels, so that rounding can't put the crop outside of the image.
    final crop = Rect.fromLTRB(
      (_crop.left * size.width).roundToDouble(),
      (_crop.top * size.height).roundToDouble(),
      (_crop.right * size.width).roundToDouble(),
      (_crop.bottom * size.height).roundToDouble(),
    );
    setState(() => _saving = true);
    try {
      Future<Uint8List> cropFile(String path) async => applyShape(
        await cropStickerFile(crop, path, _quarterTurns % 4 * 90.0, stretch: _stretch, lossless: true),
        _shape,
        aspectRatio: crop.width / crop.height,
        stretch: _stretch,
      );
      final cropped = await cropFile(cutout?.file.path ?? widget.imagePath);
      if (!mounted) return;
      final output = await saveTemp(cropped, "png");
      if (widget.returnFile) {
        final backgroundPath = cutout == null ? widget.backgroundPath : widget.imagePath;
        File? background;
        if (backgroundPath != null) {
          background = await saveTemp(await cropFile(backgroundPath), "png");
        }
        if (mounted) {
          Navigator.of(context).pop<CropResult>((image: output, background: background));
        } else {
          await output.delete();
          await background?.delete();
        }
        return;
      }
      final Object? result;
      try {
        if (!mounted) return;
        result = await Navigator.of(context).pushNamed(
          "/edit",
          arguments: EditArguments(
            pack: widget.pack,
            index: widget.index,
            mediaPath: output.path,
            returnResult: widget.returnCrop,
          ),
        );
      } finally {
        // The editor copies what it keeps.
        await output.delete();
      }
      if (widget.returnCrop && mounted && result != null) {
        Navigator.of(context).pop(result);
      }
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) =>
            ErrorDialog(title: AppLocalizations.of(context)!.couldntExportSticker, message: error.toString()),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

/// A cropped image, and the same with its background if that was removed.
typedef CropResult = ({File image, File? background});

/// Explains why [removeBackground] threw [error].
void showBackgroundRemovalError(BuildContext context, Object error) {
  final l10n = AppLocalizations.of(context)!;
  final message = switch (BackgroundRemovalError.of(error)) {
    BackgroundRemovalError.notReady => l10n.backgroundRemovalNotReady,
    BackgroundRemovalError.noSubject => l10n.noSubjectFound,
    BackgroundRemovalError.other => l10n.couldntRemoveBackground,
  };
  ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

enum StickerMediaType {
  video,
  picture,
}

class EditArguments {
  StickerPack pack;

  // trayIndex is the tray icon
  int index;
  String? mediaPath;
  StickerMediaType type;
  String? editorData;
  bool returnResult;

  /// The sound of a new sticker.
  String? sound;

  EditArguments({
    required this.pack,
    required this.index,
    this.mediaPath,
    this.editorData,
    this.type = StickerMediaType.picture,
    this.returnResult = false,
    this.sound,
  });
}
