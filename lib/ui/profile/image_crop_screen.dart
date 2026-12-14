import 'dart:io';
import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';

import '../../theme/kuro_colors.dart';
import '../widgets/kuro_loader.dart';
import '../widgets/liquid_glass_toast.dart';

/// Opens the crop page for the picture at [path] and returns the cropped
/// picture, or null when the listener backed out.
///
/// Takes the [navigator] rather than a context, so it can be started before an
/// await and still be used after one.
Future<Uint8List?> cropPhoto(
  NavigatorState navigator,
  String path, {
  required double aspectRatio,
  bool circle = false,
  String title = 'Crop photo',
}) => navigator.push<Uint8List>(
  MaterialPageRoute<Uint8List>(
    fullscreenDialog: true,
    builder: (_) => ImageCropScreen(
      imagePath: path,
      aspectRatio: aspectRatio,
      circle: circle,
      title: title,
    ),
  ),
);

/// A full page to place a picture in a frame before it is kept: drag to move
/// it, pinch to zoom, then Save. The frame has one fixed shape ([aspectRatio],
/// width over height); with [circle] it is drawn round, though the picture
/// kept is the square around it (the round photo is clipped when shown).
class ImageCropScreen extends StatefulWidget {
  const ImageCropScreen({
    super.key,
    required this.imagePath,
    required this.aspectRatio,
    this.circle = false,
    this.title = 'Crop photo',
  });

  final String imagePath;
  final double aspectRatio;
  final bool circle;
  final String title;

  @override
  State<ImageCropScreen> createState() => _ImageCropScreenState();
}

class _ImageCropScreenState extends State<ImageCropScreen> {
  final CropController _controller = CropController();
  Uint8List? _bytes;
  bool _failedToOpen = false;
  bool _ready = false;
  bool _cropping = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      if (!mounted) return;
      setState(() => _bytes = bytes);
    } catch (_) {
      if (mounted) setState(() => _failedToOpen = true);
    }
  }

  void _save() {
    if (!_ready || _cropping) return;
    setState(() => _cropping = true);
    _controller.crop();
  }

  void _cropped(CropResult result) {
    if (!mounted) return;
    switch (result) {
      case CropSuccess(:final croppedImage):
        Navigator.of(context).pop(croppedImage);
      case CropFailure():
        setState(() => _cropping = false);
        LiquidGlassToast.show(
          context,
          message: 'Could not crop that photo',
          subtitle: 'Try another one',
          icon: Icons.crop_rounded,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final bytes = _bytes;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Cancel',
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _ready && !_cropping ? _save : null,
                    style: TextButton.styleFrom(
                      foregroundColor: kuro.accent,
                      disabledForegroundColor: Colors.white30,
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: const Text('Save'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _failedToOpen
                  ? const Center(
                      child: Text(
                        'This photo could not be opened',
                        style: TextStyle(color: Colors.white70),
                      ),
                    )
                  : bytes == null
                  ? const Center(child: KuroLoader(size: 32))
                  : Crop(
                      image: bytes,
                      controller: _controller,
                      aspectRatio: widget.aspectRatio,
                      initialRectBuilder: InitialRectBuilder.withSizeAndRatio(
                        size: 0.9,
                        aspectRatio: widget.aspectRatio,
                      ),
                      withCircleUi: widget.circle,
                      interactive: true,
                      fixCropRect: true,
                      baseColor: Colors.black,
                      maskColor: Colors.black.withOpacity(0.62),
                      cornerDotBuilder: (size, edge) => const SizedBox.shrink(),
                      progressIndicator: const Center(
                        child: KuroLoader(size: 32),
                      ),
                      onStatusChanged: (status) {
                        if (status == CropStatus.ready && !_ready) {
                          setState(() => _ready = true);
                        }
                      },
                      onCropped: _cropped,
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Text(
                _cropping ? 'Saving…' : 'Drag to move, pinch to zoom',
                style: const TextStyle(color: Colors.white54, fontSize: 13.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
