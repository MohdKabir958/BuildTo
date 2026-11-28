import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _splashBackground = Color(0xFFE5EFFB);

/// The native launch artwork remains underneath until Flutter paints this image.
class SplyzoStartup extends StatefulWidget {
  const SplyzoStartup(
      {super.key, required this.child, this.waitForReady = false});
  final Widget child;
  final bool waitForReady;
  @override
  State<SplyzoStartup> createState() => _SplyzoStartupState();
}

class _SplyzoStartupState extends State<SplyzoStartup> {
  Timer? _minimum;
  bool _showSplash = true;
  bool _waitingForArtwork = true;
  bool _minimumElapsed = false;
  late bool _ready;

  @override
  void initState() {
    super.initState();
    _ready = !widget.waitForReady;
    WidgetsBinding.instance.deferFirstFrame();
    unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  }

  void _releaseFirstFrame() {
    if (!_waitingForArtwork) return;
    _waitingForArtwork = false;
    WidgetsBinding.instance.allowFirstFrame();
  }

  void _finishIfReady() {
    if (!mounted || !_showSplash || !_minimumElapsed || !_ready) return;
    setState(() => _showSplash = false);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }

  void _onImageReady() {
    if (!mounted || !_waitingForArtwork) return;
    _releaseFirstFrame();
    _minimum = Timer(const Duration(milliseconds: 450), () {
      _minimumElapsed = true;
      _finishIfReady();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _minimum?.cancel();
    _releaseFirstFrame();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Stack(alignment: Alignment.center, fit: StackFit.expand, children: [
        ExcludeSemantics(
            excluding: _showSplash,
            child: IgnorePointer(ignoring: _showSplash, child: widget.child)),
        if (_showSplash) SplyzoSplashScreen(onImageReady: _onImageReady),
      ]);
}

/// Signals when the first destination has completed its initial session check.
class SplyzoStartupBoundary extends StatefulWidget {
  const SplyzoStartupBoundary(
      {super.key, required this.ready, required this.child});
  final bool ready;
  final Widget child;
  @override
  State<SplyzoStartupBoundary> createState() => _SplyzoStartupBoundaryState();
}

class _SplyzoStartupBoundaryState extends State<SplyzoStartupBoundary> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _report();
  }

  @override
  void didUpdateWidget(SplyzoStartupBoundary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ready != widget.ready) _report();
  }

  void _report() {
    final startup = context.findAncestorStateOfType<_SplyzoStartupState>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || startup == null || !startup.mounted) return;
      startup._ready = widget.ready;
      startup._finishIfReady();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class SplyzoSplashScreen extends StatelessWidget {
  const SplyzoSplashScreen({super.key, this.onImageReady});
  final VoidCallback? onImageReady;

  void _afterPaint() {
    WidgetsBinding.instance.addPostFrameCallback((_) => onImageReady?.call());
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: _splashBackground,
          child: Image.asset(
            'assets/brand/startup-splash.png',
            package: 'kraveo_ui',
            excludeFromSemantics: true,
            fit: BoxFit.cover,
            frameBuilder: (context, child, frame, synchronous) {
              if (frame == null) return const SizedBox.expand();
              _afterPaint();
              if (child is! RawImage) return child;
              final image = child.image;
              if (image == null) return child;
              return Semantics(
                image: true,
                label: 'Splyzo. Your Building Needs, Just Nearby.',
                child: CustomPaint(
                    painter: _StartupArtwork(image), size: Size.infinite),
              );
            },
            errorBuilder: (context, error, trace) {
              _afterPaint();
              return const SizedBox.expand();
            },
          ),
        ),
      );
}

/// Extend only an empty sky strip on tall phones. All artwork and lettering
/// keep their original proportions and remain visible without letterboxing.
/// Android uses the same three source regions in SplyzoStartupDrawable.
class _StartupArtwork extends CustomPainter {
  const _StartupArtwork(this.image);
  final ui.Image image;
  @override
  void paint(Canvas canvas, Size size) {
    final width = image.width.toDouble();
    final height = image.height.toDouble();
    final scale = size.width / width;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (size.height >= height * scale) {
      final skyTop = height * 0.20;
      final skyBottom = height * 0.205;
      final topHeight = skyTop * scale;
      final bottomTop = size.height - (height - skyBottom) * scale;
      canvas.drawImageRect(image, Rect.fromLTRB(0, 0, width, skyTop),
          Rect.fromLTRB(0, 0, size.width, topHeight), paint);
      canvas.drawImageRect(image, Rect.fromLTRB(0, skyTop, width, skyBottom),
          Rect.fromLTRB(0, topHeight, size.width, bottomTop), paint);
      canvas.drawImageRect(image, Rect.fromLTRB(0, skyBottom, width, height),
          Rect.fromLTRB(0, bottomTop, size.width, size.height), paint);
    } else {
      // Extend the outermost edge pixels on wide windows, keeping the complete
      // foreground artwork proportional and visible.
      final imageWidth = width * size.height / height;
      final left = (size.width - imageWidth) / 2;
      canvas.drawImageRect(image, Rect.fromLTRB(0, 0, 1, height),
          Rect.fromLTRB(0, 0, left, size.height), paint);
      canvas.drawImageRect(image, Rect.fromLTWH(0, 0, width, height),
          Rect.fromLTWH(left, 0, imageWidth, size.height), paint);
      canvas.drawImageRect(image, Rect.fromLTRB(width - 1, 0, width, height),
          Rect.fromLTRB(left + imageWidth, 0, size.width, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_StartupArtwork oldDelegate) => oldDelegate.image != image;
}
