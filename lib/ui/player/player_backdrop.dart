import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/offline_media.dart';
import '../../theme/artwork_mesh.dart';

/// The ways the page behind the player can look. The choice is a Setting.
abstract final class PlayerLook {
  /// A soft field of colours taken from the cover (the default).
  static const String mesh = 'mesh';

  /// The cover itself, blurred.
  static const String simple = 'simple';

  /// Two colours from the cover, top to bottom.
  static const String gradient = 'gradient';

  /// The cover as a banner across the top of the page, fading into the same
  /// field of colours as [mesh] below it. The banner and the layout under it are
  /// the player page's; the backdrop is the mesh.
  static const String cover = 'cover';

  static const List<String> all = [mesh, simple, gradient, cover];

  static String normalise(String? look) => all.contains(look) ? look! : mesh;
}

/// A texture made from one cover, ready to paint.
class MeshTexture {
  MeshTexture(this.image);
  final ui.Image image;
}

class _MeshJob {
  const _MeshJob(this.rgba, this.width, this.height, this.seed);
  final Uint8List rgba;
  final int width;
  final int height;
  final int seed;
}

Uint8List _buildTexture(_MeshJob job) =>
    ArtworkMesh.build(job.rgba, job.width, job.height, job.seed);

/// Reads covers into mesh textures, remembers the last few, and never reads one
/// twice at the same time. The reading is off the UI thread except for the
/// image decode itself.
abstract final class ArtworkMeshService {
  static const int _limit = 64;
  static final LinkedHashMap<String, MeshTexture> _cache = LinkedHashMap();
  static final Map<String, Future<MeshTexture?>> _loading = {};

  // The Simple look: the cover itself, already blurred once at a small size, so
  // the page only scales a tiny picture instead of blurring a screen every frame.
  static final LinkedHashMap<String, MeshTexture> _softCache = LinkedHashMap();
  static final Map<String, Future<MeshTexture?>> _softLoading = {};

  /// Width in pixels of a blurred cover, and the blur it is given.
  static const int softSide = 96;
  static const double softSigma = 7;

  /// How many tries a cover gets, and the wait between them.
  /// Tests turn the waiting off with [attempts] = 1, so no timer is left running.
  @visibleForTesting
  static int attempts = 3;
  static const Duration retryAfter = Duration(milliseconds: 1500);

  /// The texture for [url] if it is already known; no waiting.
  static MeshTexture? peek(String url) {
    final known = _cache.remove(url);
    if (known != null) _cache[url] = known;
    return known;
  }

  /// Reads [url]. Null when there is no cover or it cannot be read.
  static Future<MeshTexture?> load(String url) {
    if (url.isEmpty) return Future.value();
    final known = peek(url);
    if (known != null) return Future.value(known);
    // A block, not an arrow: removing returns this very future, and whenComplete
    // would wait for it to finish, which it never could.
    return _loading[url] ??= _read(url).whenComplete(() {
      _loading.remove(url);
    });
  }

  /// The blurred cover for [url] if it is already known; no waiting.
  static MeshTexture? peekSoft(String url) {
    final known = _softCache.remove(url);
    if (known != null) _softCache[url] = known;
    return known;
  }

  /// Reads [url] into a blurred cover. Null when there is no cover or it cannot
  /// be read.
  static Future<MeshTexture?> loadSoft(String url) {
    if (url.isEmpty) return Future.value();
    final known = peekSoft(url);
    if (known != null) return Future.value(known);
    return _softLoading[url] ??= _readSoft(url).whenComplete(() {
      _softLoading.remove(url);
    });
  }

  static Future<MeshTexture?> _readSoft(String url) async {
    for (var attempt = 0; attempt < attempts; attempt++) {
      try {
        final cover = await _resolve(url, softSide);
        final side = softSide.toDouble();
        final height = (cover.height * side / cover.width).roundToDouble();
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, side, height));
        canvas.saveLayer(
          Rect.fromLTWH(0, 0, side, height),
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: softSigma,
              sigmaY: softSigma,
              tileMode: TileMode.mirror,
            ),
        );
        canvas.drawImageRect(
          cover,
          Rect.fromLTWH(0, 0, cover.width.toDouble(), cover.height.toDouble()),
          Rect.fromLTWH(0, 0, side, height),
          Paint()..filterQuality = FilterQuality.medium,
        );
        canvas.restore();
        final image = await recorder.endRecording().toImage(
          softSide,
          height.toInt(),
        );
        cover.dispose();
        final texture = MeshTexture(image);
        _softCache[url] = texture;
        while (_softCache.length > _limit) {
          _softCache.remove(_softCache.keys.first);
        }
        return texture;
      } catch (_) {
        // Try again below; a cover that never reads leaves the plain fallback.
      }
      if (attempt < attempts - 1) await Future<void>.delayed(retryAfter);
    }
    return null;
  }

  /// For tests: stands in for reading a cover over the network.
  @visibleForTesting
  static Future<MeshTexture?> Function(String url)? readOverride;

  static Future<MeshTexture?> _read(String url) async {
    final stand = readOverride;
    if (stand != null) return stand(url);
    for (var attempt = 0; attempt < attempts; attempt++) {
      try {
        final sample = await _sample(url);
        if (sample != null) {
          final bytes = await compute(
            _buildTexture,
            _MeshJob(
              sample.rgba,
              sample.width,
              sample.height,
              ArtworkMesh.seedFor(url),
            ),
          );
          final texture = MeshTexture(await _toImage(bytes));
          _cache[url] = texture;
          while (_cache.length > _limit) {
            _cache.remove(_cache.keys.first);
          }
          return texture;
        }
      } catch (_) {
        // Try again below; a cover that never reads leaves the plain fallback.
      }
      if (attempt < attempts - 1) await Future<void>.delayed(retryAfter);
    }
    return null;
  }

  static Future<({Uint8List rgba, int width, int height})?> _sample(
    String url,
  ) async {
    final image = await _resolve(url, ArtworkMesh.sampleSide);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width;
    final height = image.height;
    image.dispose();
    if (data == null) return null;
    return (rgba: data.buffer.asUint8List(), width: width, height: height);
  }

  /// The cover at [width] pixels across; the caller disposes the image.
  static Future<ui.Image> _resolve(String url, int width) async {
    final saved = OfflineMedia.shared.coverFor(url);
    final ImageProvider source = saved != null
        ? FileImage(File(saved))
        : CachedNetworkImageProvider(url);
    final provider = ResizeImage(source, width: width);
    final done = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!done.isCompleted) done.complete(info.image.clone());
        stream.removeListener(listener);
      },
      onError: (error, stackTrace) {
        if (!done.isCompleted) done.completeError(error, stackTrace);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return done.future.timeout(const Duration(seconds: 12));
  }

  static Future<ui.Image> _toImage(Uint8List rgba) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      ArtworkMesh.texture,
      ArtworkMesh.texture,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  /// For tests: forget everything.
  @visibleForTesting
  static void reset() {
    _cache.clear();
    _loading.clear();
    _softCache.clear();
    _softLoading.clear();
    readOverride = null;
  }

  /// For tests: put a texture in as if it had been read.
  @visibleForTesting
  static void remember(String url, MeshTexture texture, {bool soft = false}) =>
      (soft ? _softCache : _cache)[url] = texture;
}

/// What is painted behind the player page: by the chosen look, a mesh from the
/// cover, the cover blurred, or a two-colour gradient. [seam] is how far down
/// the page the cover's lower edge is; the mesh starts there.
class PlayerBackdrop extends StatelessWidget {
  const PlayerBackdrop({
    super.key,
    required this.look,
    required this.url,
    required this.seam,
    required this.gradient,
  });

  final String look;
  final String url;
  final ValueListenable<double> seam;
  final List<Color> gradient;

  @override
  Widget build(BuildContext context) {
    return switch (look) {
      PlayerLook.simple => _CoverBackdrop(url: url),
      PlayerLook.gradient => AnimatedContainer(
        duration: const Duration(milliseconds: 600),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: gradient,
          ),
        ),
      ),
      _ => _MeshBackdrop(url: url, seam: seam),
    };
  }
}

/// A dark veil that keeps white text readable over any cover.
class _Veil extends StatelessWidget {
  const _Veil({required this.stops, required this.alphas});

  final List<double> stops;
  final List<double> alphas;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: stops,
            colors: [for (final a in alphas) Colors.black.withOpacity(a)],
          ),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MeshBackdrop extends StatefulWidget {
  const _MeshBackdrop({required this.url, required this.seam});

  final String url;
  final ValueListenable<double> seam;

  @override
  State<_MeshBackdrop> createState() => _MeshBackdropState();
}

class _MeshBackdropState extends State<_MeshBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  MeshTexture? _older;
  MeshTexture? _current;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _current = ArtworkMeshService.peek(widget.url);
    _fade.value = 1;
    if (_current == null) _read(widget.url);
    _fade.addStatusListener((status) {
      if (status == AnimationStatus.completed && _older != null && !_disposed) {
        setState(() => _older = null);
      }
    });
  }

  @override
  void didUpdateWidget(_MeshBackdrop old) {
    super.didUpdateWidget(old);
    if (old.url == widget.url) return;
    _older = _current ?? _older;
    _current = ArtworkMeshService.peek(widget.url);
    if (_current != null) {
      _show();
    } else {
      _read(widget.url);
    }
  }

  void _show() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _older = null;
      _fade.value = 1;
    } else {
      _fade.forward(from: 0);
    }
  }

  Timer? _retry;

  /// Reads the colours of [url]. A cover that could not be read is asked for
  /// again a little later, so a slow network on one song does not leave the old
  /// song's colours until the page is opened again.
  Future<void> _read(String url, [int tries = 0]) async {
    _retry?.cancel();
    final texture = await ArtworkMeshService.load(url);
    if (_disposed || !mounted || widget.url != url) return;
    if (texture == null) {
      if (url.isNotEmpty && tries < _retries) {
        _retry = Timer(_retryAfter, () => _read(url, tries + 1));
      }
      return;
    }
    setState(() => _current = texture);
    _show();
  }

  static const int _retries = 4;
  static const Duration _retryAfter = Duration(seconds: 3);

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: ArtworkMesh.fallback),
          if (_older != null)
            CustomPaint(painter: _MeshPainter(_older!, widget.seam)),
          if (_current != null)
            FadeTransition(
              opacity: CurvedAnimation(
                parent: _fade,
                curve: Curves.fastOutSlowIn,
              ),
              child: CustomPaint(painter: _MeshPainter(_current!, widget.seam)),
            ),
          const _Veil(stops: [0, 1], alphas: [0.06, 0.30]),
        ],
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter(this.texture, this.seam) : super(repaint: seam);

  final MeshTexture texture;
  final ValueListenable<double> seam;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..filterQuality = FilterQuality.high;
    final image = texture.image;
    final seamY = seam.value.clamp(0.0, size.height);
    final side = ArtworkMesh.texture.toDouble();
    // Above the seam the first row is held; from the seam down the field spreads.
    if (seamY > 0) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, side, 1),
        Rect.fromLTWH(0, 0, size.width, seamY + 1),
        paint,
      );
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, side, side),
      Rect.fromLTWH(0, seamY, size.width, size.height - seamY),
      paint,
    );
  }

  @override
  bool shouldRepaint(_MeshPainter old) =>
      old.texture != texture || old.seam != seam;
}

/// The Simple look: the cover, blurred once at a small size, scaled over the
/// page. Changing song cross-fades one picture into the next.
class _CoverBackdrop extends StatefulWidget {
  const _CoverBackdrop({required this.url});

  final String url;

  @override
  State<_CoverBackdrop> createState() => _CoverBackdropState();
}

class _CoverBackdropState extends State<_CoverBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  MeshTexture? _older;
  MeshTexture? _current;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _current = ArtworkMeshService.peekSoft(widget.url);
    _fade.value = 1;
    if (_current == null) _read(widget.url);
    _fade.addStatusListener((status) {
      if (status == AnimationStatus.completed && _older != null && !_disposed) {
        setState(() => _older = null);
      }
    });
  }

  @override
  void didUpdateWidget(_CoverBackdrop old) {
    super.didUpdateWidget(old);
    if (old.url == widget.url) return;
    _older = _current ?? _older;
    _current = ArtworkMeshService.peekSoft(widget.url);
    if (_current != null) {
      _show();
    } else {
      _read(widget.url);
    }
  }

  void _show() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _older = null;
      _fade.value = 1;
    } else {
      _fade.forward(from: 0);
    }
  }

  Future<void> _read(String url) async {
    final texture = await ArtworkMeshService.loadSoft(url);
    if (_disposed || !mounted || widget.url != url || texture == null) return;
    setState(() => _current = texture);
    _show();
  }

  @override
  void dispose() {
    _disposed = true;
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: ArtworkMesh.fallback),
          if (_older != null) CustomPaint(painter: _CoverPainter(_older!)),
          if (_current != null)
            FadeTransition(
              opacity: CurvedAnimation(
                parent: _fade,
                curve: Curves.fastOutSlowIn,
              ),
              child: CustomPaint(painter: _CoverPainter(_current!)),
            ),
          const _Veil(stops: [0, 0.55, 1], alphas: [0.34, 0.48, 0.64]),
        ],
      ),
    );
  }
}

/// Paints a blurred cover so it fills the page, cropping the sides.
class _CoverPainter extends CustomPainter {
  _CoverPainter(this.texture);

  final MeshTexture texture;

  @override
  void paint(Canvas canvas, Size size) {
    final image = texture.image;
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, source, size);
    final from = Alignment.center.inscribe(fitted.source, Offset.zero & source);
    canvas.drawImageRect(
      image,
      from,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.texture != texture;
}
