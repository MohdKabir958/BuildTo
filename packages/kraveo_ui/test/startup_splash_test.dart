import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kraveo_ui/kraveo_ui.dart';

class _UnavailableArtwork extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw StateError('Asset unavailable');
  }
}

class _ArtworkBundle extends CachingAssetBundle {
  _ArtworkBundle(this.artwork);
  final ByteData artwork;
  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      return const StandardMessageCodec().encodeMessage(<String, Object?>{})!;
    }
    return artwork;
  }
}

Future<ByteData> artworkFixture() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFF00FF00), BlendMode.src);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 900, 320),
      Paint()..color = const Color(0xFFFF0000));
  canvas.drawRect(const Rect.fromLTWH(0, 320, 900, 8),
      Paint()..color = const Color(0xFFFFFFFF));
  canvas.drawRect(const Rect.fromLTWH(0, 1590, 900, 10),
      Paint()..color = const Color(0xFF0000FF));
  final picture = recorder.endRecording();
  final image = await picture.toImage(900, 1600);
  final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  picture.dispose();
  return data;
}

void main() {
  testWidgets('an unavailable splash releases Flutter and reveals the app', (
    tester,
  ) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _UnavailableArtwork(),
        child: const SplyzoStartup(child: SizedBox.expand()),
      ),
    );
    expect(find.byType(SplyzoSplashScreen), findsOneWidget);

    // Drive the error frame and then the frame permitted by the splash.
    await tester.pump();
    await tester.pump();
    expect(tester.binding.sendFramesToEngine, isTrue);
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.byType(SplyzoSplashScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('startup keeps artwork visible until the destination is ready',
      (tester) async {
    Widget app(bool ready) => DefaultAssetBundle(
        bundle: _UnavailableArtwork(),
        child: SplyzoStartup(
            waitForReady: true,
            child: SplyzoStartupBoundary(
                ready: ready, child: const SizedBox.expand())));
    await tester.pumpWidget(app(false));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(SplyzoSplashScreen), findsOneWidget);
    await tester.pumpWidget(app(true));
    await tester.pump();
    expect(find.byType(SplyzoSplashScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(360, 800), const Size(800, 400)]) {
    testWidgets('artwork fills the screen at $size without cropping the source',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final data = await tester.runAsync(artworkFixture);
      final key = GlobalKey();
      final bundle = _ArtworkBundle(data!);
      await tester.pumpWidget(DefaultAssetBundle(
          bundle: bundle,
          child: RepaintBoundary(key: key, child: const SplyzoSplashScreen())));
      await tester.runAsync(() async {
        await precacheImage(
            const AssetImage('assets/brand/startup-splash.png',
                package: 'kraveo_ui'),
            tester.element(find.byType(SplyzoSplashScreen)));
      });
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final pixels =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        int pixel(int x, int y) => pixels.getUint32((y * image.width + x) * 4);
        expect(pixel(image.width ~/ 2, 1), 0xFF0000FF,
            reason: 'The image must reach the top edge');
        expect(pixel(image.width ~/ 2, image.height - 2), 0x0000FFFF,
            reason: 'The image must reach the bottom edge');
        expect(pixel(image.width ~/ 2, image.height ~/ 2), 0x00FF00FF);
        image.dispose();
      });
      expect(tester.takeException(), isNull);
    });
  }
}
