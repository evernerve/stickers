import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:stickers/generated/intl/app_localizations.dart';
import 'package:stickers/src/checker_painter.dart';
import 'package:stickers/src/dialogs/error_dialog.dart';
import 'package:stickers/src/globals.dart';
import 'package:stickers/src/util.dart';
import 'package:stickers/src/widgets/back_gesture_exclusion.dart';

/// Lets the user erase parts of an image whose background was removed, or bring back parts of the original.
///
/// Returns a new file, which the caller must delete, or null if nothing was changed.
class AdjustCutoutPage extends StatefulWidget {
  const AdjustCutoutPage({super.key, required this.original, required this.cutout});

  /// The image with its background. It's scaled to the size of [cutout].
  final String original;
  final String cutout;

  static Future<File?> open(BuildContext context, {required String original, required String cutout}) =>
      Navigator.of(context).push<File>(
        MaterialPageRoute(builder: (_) => AdjustCutoutPage(original: original, cutout: cutout)),
      );

  @override
  State<AdjustCutoutPage> createState() => _AdjustCutoutPageState();
}

/// Its [width] and [points] are in pixels of the image.
class _Stroke {
  _Stroke({required this.isErasing, required this.width, required Offset start}) : points = [start];

  final bool isErasing;
  final double width;
  final List<Offset> points;
}

class _AdjustCutoutPageState extends State<AdjustCutoutPage> {
  ui.Image? _original;
  ui.Image? _cutout;

  final _strokes = <_Stroke>[];
  final _undone = <_Stroke>[];
  _Stroke? _current;

  bool _isErasing = true;

  /// On the screen, so that zooming in allows finer changes.
  double _brushSize = 32;
  bool _isSaving = false;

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
    _cutout?.dispose();
    _repaint.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cutout = await _decode(widget.cutout);
      final original = await _decode(widget.original, width: cutout.width, height: cutout.height);
      if (!mounted) {
        cutout.dispose();
        original.dispose();
        return;
      }
      setState(() {
        _cutout = cutout;
        _original = original;
      });
    } catch (e) {
      debugPrint("Couldn't load the cutout: $e");
      if (mounted) Navigator.of(context).pop();
    }
  }

  static Future<ui.Image> _decode(String path, {int? width, int? height}) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (_, _) => ui.TargetImageSize(width: width, height: height),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Size get _imageSize => Size(_cutout!.width.toDouble(), _cutout!.height.toDouble());

  /// Logical pixels on the screen per pixel of the image.
  double get _scale => min(_viewSize.width / _imageSize.width, _viewSize.height / _imageSize.height) * _zoom;

  Offset get _origin =>
      _zoom == 1 ? (_viewSize.center(Offset.zero) - _imageSize.center(Offset.zero) * _scale) : _offset;

  Offset _toImage(Offset position) => (position - _origin) / _scale;

  Offset get _focus => _pointers.values.reduce((a, b) => a + b) / _pointers.length.toDouble();

  double get _distance => max(1, (_pointers.values.first - _pointers.values.last).distance);

  void _onPointerDown(PointerDownEvent event) {
    if (_isSaving) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 1) {
      _isZooming = false;
      _current = _Stroke(
        isErasing: _isErasing,
        width: _brushSize / _scale,
        start: _toImage(event.localPosition),
      );
    } else if (_pointers.length == 2) {
      // The first finger wasn't meant to draw.
      _current = null;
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
      _current?.points.add(_toImage(event.localPosition));
    }
    _repaint.value++;
  }

  void _onPointerUp(PointerEvent event) {
    if (_pointers.remove(event.pointer) == null || _pointers.isNotEmpty) return;
    final stroke = _current;
    _current = null;
    if (stroke == null) return;
    setState(() {
      _strokes.add(stroke);
      _undone.clear();
    });
    _repaint.value++;
  }

  Future<void> _onDone() async {
    if (_strokes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _isSaving = true);
    try {
      final recorder = ui.PictureRecorder();
      _paintCutout(Canvas(recorder), _cutout!, _original!, _strokes);
      final picture = recorder.endRecording();
      final image = await picture.toImage(_cutout!.width, _cutout!.height);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final file = File("$mediaCacheDir/adjusted_${uid()}.png");
      await file.writeAsBytes(data!.buffer.asUint8List());
      if (mounted) {
        Navigator.of(context).pop(file);
      } else {
        await file.delete();
      }
    } catch (e) {
      debugPrint("Couldn't save the cutout: $e");
      if (!mounted) return;
      setState(() => _isSaving = false);
      showDialog(
        context: context,
        builder: (context) => ErrorDialog(title: AppLocalizations.of(context)!.error, message: "$e"),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adjustCutout),
        actions: [
          IconButton(
            tooltip: l10n.undo,
            onPressed: _strokes.isEmpty || _isSaving
                ? null
                : () => setState(() {
                    _undone.add(_strokes.removeLast());
                    _repaint.value++;
                  }),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: l10n.redo,
            onPressed: _undone.isEmpty || _isSaving
                ? null
                : () => setState(() {
                    _strokes.add(_undone.removeLast());
                    _repaint.value++;
                  }),
            icon: const Icon(Icons.redo),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _cutout == null
                  ? const Center(child: CircularProgressIndicator())
                  : BackGestureExclusion(child: _buildCanvas()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.brushHint, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: true,
                        icon: const Icon(Icons.auto_fix_normal),
                        label: Text(l10n.brushErase),
                      ),
                      ButtonSegment(value: false, icon: const Icon(Icons.brush), label: Text(l10n.brushRestore)),
                    ],
                    selected: {_isErasing},
                    onSelectionChanged: (value) {
                      setState(() => _isErasing = value.first);
                      _repaint.value++;
                    },
                  ),
                  Row(
                    children: [
                      const Icon(Icons.circle, size: 8),
                      Expanded(
                        child: Slider(
                          min: 4,
                          max: 120,
                          value: _brushSize,
                          onChanged: (value) => setState(() => _brushSize = value),
                        ),
                      ),
                      const Icon(Icons.circle, size: 24),
                    ],
                  ),
                  FilledButton(
                    onPressed: _cutout == null || _isSaving ? null : _onDone,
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
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerUp,
          child: ClipRect(
            child: CustomPaint(
              size: size,
              painter: CheckerPainter(context),
              foregroundPainter: _CanvasPainter(this, Theme.of(context).colorScheme.primary),
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    );
  }
}

/// Paints [cutout] with the changes of [strokes], at its size in pixels.
void _paintCutout(Canvas canvas, ui.Image cutout, ui.Image original, Iterable<_Stroke> strokes) {
  // Erasing must only affect this layer.
  canvas.saveLayer(Offset.zero & Size(cutout.width.toDouble(), cutout.height.toDouble()), Paint());
  canvas.drawImage(cutout, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
  final shader = ImageShader(
    original,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.medium,
  );
  for (final stroke in strokes) {
    final paint = Paint()
      ..strokeWidth = stroke.width
      ..strokeCap = StrokeCap.round;
    if (stroke.isErasing) {
      paint.blendMode = BlendMode.clear;
    } else {
      paint.shader = shader;
    }
    // A single point is a tap.
    canvas.drawPoints(stroke.points.length == 1 ? ui.PointMode.points : ui.PointMode.polygon, stroke.points, paint);
  }
  canvas.restore();
  shader.dispose();
}

class _CanvasPainter extends CustomPainter {
  _CanvasPainter(this.state, this.color) : super(repaint: state._repaint);

  final _AdjustCutoutPageState state;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final original = state._original!;
    final cutout = state._cutout!;
    final scale = state._scale;
    canvas.save();
    canvas.translate(state._origin.dx, state._origin.dy);
    canvas.scale(scale);
    canvas.clipRect(Offset.zero & state._imageSize);
    // Shows what the brush can bring back.
    if (!state._isErasing) {
      canvas.drawImage(original, Offset.zero, Paint()..color = const Color(0x50000000));
    }
    _paintCutout(canvas, cutout, original, [...state._strokes, ?state._current]);
    canvas.restore();

    final current = state._current;
    if (current == null) return;
    canvas.drawCircle(
      current.points.last * scale + state._origin,
      current.width * scale / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_CanvasPainter oldDelegate) => true;
}
