import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';

/// Square photo crop screen (KharchaBook v2.20 pattern, no extra
/// packages): drag to move, pinch or use the slider to zoom, the
/// round guide shows exactly what the avatar will look like.
/// Returns cropped 512x512 PNG bytes, or null if cancelled.
class PhotoCropScreen extends StatefulWidget {
  const PhotoCropScreen({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  @override
  State<PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<PhotoCropScreen> {
  ui.Image? _image;
  double _scale = 1; // relative to "cover the square" base scale
  Offset _offset = Offset.zero; // image centre shift, in screen px
  double _gestureStartScale = 1;
  Offset _gestureStartOffset = Offset.zero;
  Offset _gestureStartFocal = Offset.zero;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      if (mounted) setState(() => _image = frame.image);
    } catch (_) {
      if (mounted) {
        AppToast.error(context, 'That image could not be opened.');
        Navigator.of(context).pop();
      }
    }
  }

  /// Base scale that makes the image cover a square of [side].
  double _baseScale(double side) {
    final image = _image!;
    return side / math.min(image.width, image.height);
  }

  Offset _clampOffset(Offset offset, double side) {
    final image = _image!;
    final scale = _baseScale(side) * _scale;
    final maxX = math.max(0.0, (image.width * scale - side) / 2);
    final maxY = math.max(0.0, (image.height * scale - side) / 2);
    return Offset(
      offset.dx.clamp(-maxX, maxX),
      offset.dy.clamp(-maxY, maxY),
    );
  }

  Future<void> _save(double side) async {
    final image = _image;
    if (image == null || _saving) return;
    setState(() => _saving = true);
    try {
      const out = 512.0;
      final scale = _baseScale(side) * _scale;
      // Source rectangle that is visible inside the square.
      final srcSide = side / scale;
      final srcLeft = image.width / 2 - _offset.dx / scale - srcSide / 2;
      final srcTop = image.height / 2 - _offset.dy / scale - srcSide / 2;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(srcLeft, srcTop, srcSide, srcSide),
        const Rect.fromLTWH(0, 0, out, out),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(out.toInt(), out.toInt());
      final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('encode failed');
      if (mounted) Navigator.of(context).pop(data.buffer.asUint8List());
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        AppToast.error(context, 'Could not save that photo. Try another.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Crop photo')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = math
                .min(
                  constraints.maxWidth - 32,
                  constraints.maxHeight - 230,
                )
                .clamp(200.0, 420.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text(
                    'Drag to move the photo. Pinch or use the slider '
                    'to zoom. The circle shows your profile photo.',
                    textAlign: TextAlign.center,
                    softWrap: true,
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: SizedBox(
                      width: side,
                      height: side,
                      child: _image == null
                          ? const Center(child: CircularProgressIndicator())
                          : GestureDetector(
                              onScaleStart: (details) {
                                _gestureStartScale = _scale;
                                _gestureStartOffset = _offset;
                                _gestureStartFocal = details.focalPoint;
                              },
                              onScaleUpdate: (details) {
                                setState(() {
                                  _scale = (_gestureStartScale * details.scale)
                                      .clamp(1.0, 4.0);
                                  _offset = _clampOffset(
                                    _gestureStartOffset +
                                        (details.focalPoint -
                                            _gestureStartFocal),
                                    side,
                                  );
                                });
                              },
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    CustomPaint(
                                      painter: _CropPainter(
                                        image: _image!,
                                        scale: _baseScale(side) * _scale,
                                        offset: _offset,
                                      ),
                                    ),
                                    IgnorePointer(
                                      child: CustomPaint(
                                        painter: _GuidePainter(
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Icon(Icons.zoom_out),
                      Expanded(
                        child: Slider(
                          value: _scale,
                          min: 1,
                          max: 4,
                          onChanged: _image == null
                              ? null
                              : (v) => setState(() {
                                    _scale = v;
                                    _offset = _clampOffset(_offset, side);
                                  }),
                        ),
                      ),
                      const Icon(Icons.zoom_in),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: const Text('Cancel', softWrap: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: (_image == null || _saving)
                              ? null
                              : () => _save(side),
                          child: _saving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Use this photo', softWrap: true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter(
      {required this.image, required this.scale, required this.offset});

  final ui.Image image;
  final double scale;
  final Offset offset;

  @override
  void paint(Canvas canvas, Size size) {
    final dstW = image.width * scale;
    final dstH = image.height * scale;
    final dst = Rect.fromLTWH(
      (size.width - dstW) / 2 + offset.dx,
      (size.height - dstH) / 2 + offset.dy,
      dstW,
      dstH,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image || old.scale != scale || old.offset != offset;
}

class _GuidePainter extends CustomPainter {
  _GuidePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;
    // Dim everything outside the circle.
    final dim = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(dim, Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.color != color;
}
