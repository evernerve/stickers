import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/checker_painter.dart';
import 'package:stickers/src/data/crop_shape.dart';
import 'package:stickers/src/data/sticker_render.dart';
import 'package:stickers/src/dialogs/error_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/util.dart';
import 'package:stickers/src/widgets/back_gesture_exclusion.dart';
import 'package:stickers/src/widgets/hold_to_compare_button.dart';

/// An image that was cut out, which the receiver must delete.
///
/// If only the inside of a lasso was kept, [kept] is the part of the image it's in, as fractions.
typedef CutOutResult = ({File file, Size size, Rect? kept});

/// Lets the user cut out an image with a brush or lasso, and bring back what was removed.
class CutOutPage extends StatefulWidget {
  const CutOutPage._({required this.original, required this.current, this.isAnimated = false});

  /// Path of the image without any changes. It's scaled to the size of [current].
  final String original;

  /// Path of the image as it is now, which can be the same.
  final String current;

  final bool isAnimated;

  /// Returns null if nothing was changed.
  static Future<CutOutResult?> open(BuildContext context, {required String original, required String current}) =>
      Navigator.of(context).push<CutOutResult>(
        MaterialPageRoute(builder: (_) => CutOutPage._(original: original, current: current)),
      );

  /// Returns the opacity of each pixel of an animated sticker, or null if nothing was changed.
  static Future<Uint8List?> openMask(BuildContext context, String sticker) => Navigator.of(context).push<Uint8List>(
    MaterialPageRoute(builder: (_) => CutOutPage._(original: sticker, current: sticker, isAnimated: true)),
  );

  @override
  State<CutOutPage> createState() => _CutOutPageState();
}

enum _Tool { brush, lasso }

enum _Action { erase, restore, keep }

/// Its [width] and [points] are in pixels of the image. The points of a lasso are the outline of an area.
class _Stroke {
  _Stroke({required this.tool, required this.action, required this.width, required Offset start}) : points = [start];

  final _Tool tool;
  final _Action action;
  final double width;
  final List<Offset> points;

  Path get area => Path()..addPolygon(points, true);
}

class _CutOutPageState extends State<CutOutPage> {
  /// More isn't needed for stickers.
  static const _maxSize = 2048;

  ui.Image? _original;
  ui.Image? _currentImage;

  final _strokes = <_Stroke>[];
  final _undone = <_Stroke>[];
  _Stroke? _stroke;

  _Tool _tool = _Tool.brush;
  _Action _action = _Action.erase;

  /// On the screen, so that zooming in allows finer changes.
  double _brushSize = 32;
  bool _isSaving = false;
  bool _isComparing = false;

  /// What is shown where the image is transparent, or null for a checkerboard.
  Color? _backdrop;

  /// Notifies when only the canvas has to be painted again.
  final _repaint = ValueNotifier(0);

  Size _viewSize = Size.zero;
  double _zoom = 1;

  /// Where the top left corner of the image is in the view, while zoomed in.
  Offset _offset = Offset.zero;

  /// The fingers on the canvas.
  final _pointers = <int, Offset>{};

  /// Set once there were two fingers, until all are lifted.
  bool _isZooming = false;
  double _startZoom = 1;
  double _startDistance = 1;
  Offset _startFocus = Offset.zero;
  Offset _startOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _original?.dispose();
    _currentImage?.dispose();
    _repaint.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final current = await _decode(widget.current);
      final original = await _decode(widget.original, size: (current.width, current.height));
      if (!mounted) {
        current.dispose();
        original.dispose();
        return;
      }
      setState(() {
        _currentImage = current;
        _original = original;
      });
    } catch (e) {
      debugPrint("Couldn't load the image to cut out: $e");
      if (mounted) Navigator.of(context).pop();
    }
  }

  /// The first frame, not larger than needed or of the given [size].
  static Future<ui.Image> _decode(String path, {(int, int)? size}) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        if (size != null) return ui.TargetImageSize(width: size.$1, height: size.$2);
        final scale = min(1.0, _maxSize / max(width, height));
        return ui.TargetImageSize(
          width: max(1, (width * scale).round()),
          height: max(1, (height * scale).round()),
        );
      },
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Size get _imageSize => Size(_currentImage!.width.toDouble(), _currentImage!.height.toDouble());

  /// Logical pixels on the screen per pixel of the image.
  double get _scale => min(_viewSize.width / _imageSize.width, _viewSize.height / _imageSize.height) * _zoom;

  Offset get _origin =>
      _zoom == 1 ? (_viewSize.center(Offset.zero) - _imageSize.center(Offset.zero) * _scale) : _offset;

  Offset _toImage(Offset position) => (position - _origin) / _scale;

  Offset get _focus => _pointers.values.reduce((a, b) => a + b) / _pointers.length.toDouble();

  double get _distance => max(1, (_pointers.values.first - _pointers.values.last).distance);

  void _onPointerDown(PointerDownEvent event) {
    if (_isSaving || _pointers.length == 2) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 1) {
      _isZooming = false;
      _stroke = _Stroke(
        tool: _tool,
        action: _action,
        width: _brushSize / _scale,
        start: _toImage(event.localPosition),
      );
    } else {
      // The first finger wasn't meant to draw.
      _stroke = null;
      _isZooming = true;
      _startZoom = _zoom;
      _startDistance = _distance;
      _startFocus = _focus;
      _startOffset = _origin;
    }
    _repaint.value++;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    if (_isZooming) {
      if (_pointers.length != 2) return;
      final zoom = (_startZoom * _distance / _startDistance).clamp(1.0, 8.0);
      // Keeps what is between the fingers there.
      _offset = _focus - (_startFocus - _startOffset) * (zoom / _startZoom);
      _zoom = zoom;
    } else {
      _stroke?.points.add(_toImage(event.localPosition));
    }
    _repaint.value++;
  }

  void _onPointerUp(PointerEvent event) {
    if (_pointers.remove(event.pointer) == null || _pointers.isNotEmpty) return;
    final stroke = _stroke;
    _stroke = null;
    _repaint.value++;
    if (stroke == null) return;
    if (stroke.tool == _Tool.lasso) {
      // Such a small area was a tap by mistake, which must not remove everything.
      final bounds = stroke.area.getBounds();
      if (max(bounds.width, bounds.height) * _scale < 16) return;
    }
    setState(() {
      _strokes.add(stroke);
      _undone.clear();
    });
  }

  void _undo() => setState(() {
    _undone.add(_strokes.removeLast());
    _repaint.value++;
  });

  void _redo() => setState(() {
    _strokes.add(_undone.removeLast());
    _repaint.value++;
  });

  void _compare(bool isComparing) {
    _isComparing = isComparing;
    _repaint.value++;
  }

  void _setTool(_Tool tool) => setState(() {
    _tool = tool;
    // The usual reason to use the lasso.
    if (tool == _Tool.lasso && _strokes.isEmpty) _action = _Action.keep;
    if (tool == _Tool.brush && _action == _Action.keep) _action = _Action.erase;
    _repaint.value++;
  });

  Future<void> _onDone() async {
    if (_strokes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _isSaving = true);
    try {
      final Object result = widget.isAnimated ? await _createMask() : await _createImage();
      if (mounted) {
        Navigator.of(context).pop(result);
      } else if (result is CutOutResult) {
        await result.file.delete();
      }
    } catch (e) {
      debugPrint("Couldn't save what was cut out: $e");
      if (!mounted) return;
      setState(() => _isSaving = false);
      showDialog(
        context: context,
        builder: (context) => ErrorDialog(title: AppLocalizations.of(context)!.error, message: "$e"),
      );
    }
  }

  Future<ui.Image> _render(int width, int height, void Function(Canvas canvas) paint) async {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder));
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  Future<CutOutResult> _createImage() async {
    final current = _currentImage!;
    final image = await _render(
      current.width,
      current.height,
      (canvas) => _paintStrokes(canvas, _imageSize, current, _original!, _strokes),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File("$mediaCacheDir/cut_out_${uid()}.png");
    await file.writeAsBytes(data!.buffer.asUint8List());

    // The outline of what was kept last, as the rest is empty.
    final lasso = _strokes.where((stroke) => stroke.action == _Action.keep).lastOrNull;
    final area = lasso?.area.getBounds().intersect(Offset.zero & _imageSize);
    final kept = area == null || area.isEmpty
        ? null
        : Rect.fromLTRB(
            area.left / _imageSize.width,
            area.top / _imageSize.height,
            area.right / _imageSize.width,
            area.bottom / _imageSize.height,
          );
    return (file: file, size: _imageSize, kept: kept);
  }

  Future<Uint8List> _createMask() async {
    // As if the sticker was opaque, so only what was cut out is transparent.
    final white = await _render(
      _currentImage!.width,
      _currentImage!.height,
      (canvas) => canvas.drawColor(Colors.white, BlendMode.src),
    );
    final mask = await _render(stickerSize, stickerSize, (canvas) {
      canvas.scale(stickerSize / _imageSize.width, stickerSize / _imageSize.height);
      _paintStrokes(canvas, _imageSize, white, white, _strokes);
    });
    white.dispose();
    return opacityOf(mask);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.cutOut),
        actions: [
          IconButton(
            tooltip: l10n.changeBackdrop,
            onPressed: () => setState(() {
              const backdrops = [null, Colors.black, Colors.white, Color(0xFFFF00FF)];
              _backdrop = backdrops[(backdrops.indexOf(_backdrop) + 1) % backdrops.length];
            }),
            icon: const Icon(Icons.contrast),
          ),
          HoldToCompareButton(onChanged: _currentImage == null ? null : _compare),
          IconButton(
            tooltip: l10n.undo,
            onPressed: _strokes.isEmpty || _isSaving ? null : _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: l10n.redo,
            onPressed: _undone.isEmpty || _isSaving ? null : _redo,
            icon: const Icon(Icons.redo),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _currentImage == null
                  ? const Center(child: CircularProgressIndicator())
                  : BackGestureExclusion(child: _buildCanvas()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.isAnimated ? l10n.cutOutAnimatedHint : l10n.cutOutHint,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final (tool, icon, label) in [
                        (_Tool.brush, Icons.brush, l10n.toolBrush),
                        (_Tool.lasso, Icons.gesture, l10n.toolLasso),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: IconButton(
                            tooltip: label,
                            isSelected: _tool == tool,
                            style: IconButton.styleFrom(
                              backgroundColor: _tool == tool
                                  ? Theme.of(context).colorScheme.secondaryContainer
                                  : null,
                            ),
                            onPressed: () => _setTool(tool),
                            icon: Icon(icon),
                          ),
                        ),
                      // As high for both tools.
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: _tool == _Tool.lasso
                              ? null
                              : Slider(
                                  min: 4,
                                  max: 120,
                                  value: _brushSize,
                                  onChanged: (value) => setState(() => _brushSize = value),
                                ),
                        ),
                      ),
                      SizedBox.square(
                        dimension: 40,
                        child: _tool == _Tool.lasso
                            ? null
                            : Center(child: Icon(Icons.circle, size: min(_brushSize, 40))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      for (final (action, label) in [
                        if (_tool == _Tool.lasso) (_Action.keep, l10n.actionKeep),
                        (_Action.erase, l10n.actionErase),
                        (_Action.restore, l10n.actionRestore),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: _action == action,
                          onSelected: (_) {
                            setState(() => _action = action);
                            _repaint.value++;
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _currentImage == null || _isSaving ? null : _onDone,
                    child: Text(l10n.done),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCanvas() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size != _viewSize) {
          _viewSize = size;
          _zoom = 1;
        }
        return Listener(
          key: const ValueKey("canvas"),
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerUp,
          child: ClipRect(
            child: CustomPaint(
              size: size,
              painter: _backdrop == null ? CheckerPainter(context) : null,
              foregroundPainter: _CanvasPainter(this, Theme.of(context).colorScheme.primary),
              child: _backdrop == null ? const SizedBox.expand() : ColoredBox(color: _backdrop!),
            ),
          ),
        );
      },
    );
  }
}

/// Paints [current] with the changes of [strokes], at its [size] in pixels.
void _paintStrokes(Canvas canvas, Size size, ui.Image current, ui.Image original, Iterable<_Stroke> strokes) {
  final rect = Offset.zero & size;
  // Erasing must only affect this layer.
  canvas.saveLayer(rect, Paint());
  canvas.drawImage(current, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
  final shader = ImageShader(
    original,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.medium,
  );
  for (final stroke in strokes) {
    final paint = Paint();
    if (stroke.action == _Action.restore) {
      paint.shader = shader;
    } else {
      paint.blendMode = BlendMode.clear;
    }
    switch (stroke.tool) {
      case _Tool.brush:
        paint
          ..strokeWidth = stroke.width
          ..strokeCap = StrokeCap.round;
        // A single point is a tap.
        final mode = stroke.points.length == 1 ? ui.PointMode.points : ui.PointMode.polygon;
        canvas.drawPoints(mode, stroke.points, paint);
      case _Tool.lasso when stroke.action == _Action.keep:
        final outside = Path.combine(PathOperation.difference, Path()..addRect(rect.inflate(1)), stroke.area);
        canvas.drawPath(outside, paint);
      case _Tool.lasso:
        canvas.drawPath(stroke.area, paint);
    }
  }
  canvas.restore();
  shader.dispose();
}

class _CanvasPainter extends CustomPainter {
  _CanvasPainter(this.state, this.color) : super(repaint: state._repaint);

  final _CutOutPageState state;
  final Color color;

  static const _loupeRadius = 56.0;

  @override
  void paint(Canvas canvas, Size size) {
    _paintImage(canvas);
    final stroke = state._stroke;
    if (stroke == null) return;
    _paintStroke(canvas, stroke);

    // The finger hides what is below it, so it's also shown in the corner.
    final finger = stroke.points.last * state._scale + state._origin;
    final isLeft = finger.dx < size.width / 2 && finger.dy < _loupeRadius * 2 + 48;
    const margin = _loupeRadius + 12;
    final center = Offset(isLeft ? size.width - margin : margin, margin);
    final circle = Rect.fromCircle(center: center, radius: _loupeRadius);
    canvas.save();
    canvas.clipPath(Path()..addOval(circle));
    canvas.drawColor(state._backdrop ?? const Color(0xFF808080), BlendMode.src);
    canvas.translate(center.dx, center.dy);
    canvas.scale(2);
    canvas.translate(-finger.dx, -finger.dy);
    _paintImage(canvas);
    _paintStroke(canvas, stroke);
    canvas.restore();
    canvas.drawCircle(
      center,
      _loupeRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = color,
    );
  }

  void _paintImage(Canvas canvas) {
    final original = state._original!;
    canvas.save();
    canvas.translate(state._origin.dx, state._origin.dy);
    canvas.scale(state._scale);
    canvas.clipRect(Offset.zero & state._imageSize);
    if (state._isComparing) {
      canvas.drawImage(original, Offset.zero, Paint());
    } else {
      // Shows what can be brought back.
      if (state._action == _Action.restore) {
        canvas.drawImage(original, Offset.zero, Paint()..color = const Color(0x50000000));
      }
      final stroke = state._stroke;
      _paintStrokes(canvas, state._imageSize, state._currentImage!, original, [
        ...state._strokes,
        // The area of a lasso changes too much meanwhile.
        if (stroke != null && stroke.tool == _Tool.brush) stroke,
      ]);
    }
    canvas.restore();
  }

  void _paintStroke(Canvas canvas, _Stroke stroke) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    Offset toScreen(Offset point) => point * state._scale + state._origin;
    if (stroke.tool == _Tool.brush) {
      canvas.drawCircle(toScreen(stroke.points.last), stroke.width * state._scale / 2, paint);
      return;
    }
    canvas.drawPath(Path()..addPolygon(stroke.points.map(toScreen).toList(), false), paint);
    // How it will be closed.
    paint.color = color.withAlpha(120);
    canvas.drawLine(toScreen(stroke.points.last), toScreen(stroke.points.first), paint);
  }

  @override
  bool shouldRepaint(_CanvasPainter oldDelegate) => true;
}
