import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:stillwork/media.dart';
import 'package:video_player/video_player.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native exporter plays 60 numbered portrait frames at 25 fps', (
    _,
  ) async {
    final cache = await getTemporaryDirectory();
    final sources = await cache.createTemp('stillwork-export-');
    addTearDown(() async {
      await sources.delete(recursive: true);
    });
    final support = await getApplicationSupportDirectory();
    final output = File('${support.path}/stillwork-verification.mp4');
    if (await output.exists()) await output.delete();

    final paths = <String>[];
    for (var index = 0; index < 60; index++) {
      final image = await _numberedFrame(index);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final path = '${sources.path}/$index.png';
        await File(path).writeAsBytes(bytes!.buffer.asUint8List());
        paths.add(path);
      } finally {
        image.dispose();
      }
    }

    const media = NativeMedia();
    await media.export(paths, output.path);
    final player = VideoPlayerController.file(output);
    try {
      await player.initialize().timeout(const Duration(seconds: 15));
      expect(player.value.size, const Size(480, 640));
      expect(player.value.duration.inMilliseconds, closeTo(2400, 40));
    } finally {
      await player.dispose();
    }

    final single = File('${sources.path}/single.mp4');
    await media.export([paths.first], single.path);
    final singlePlayer = VideoPlayerController.file(single);
    try {
      await singlePlayer.initialize().timeout(const Duration(seconds: 15));
      expect(singlePlayer.value.size, const Size(480, 640));
      expect(singlePlayer.value.duration.inMilliseconds, closeTo(80, 20));
    } finally {
      await singlePlayer.dispose();
    }
  });
}

Future<ui.Image> _numberedFrame(int index) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()..color = const Color(0xFF184B57);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 480, 640), paint);

  // The top row encodes the sequence number for the ffmpeg verifier.
  for (var bit = 0; bit < 6; bit++) {
    paint.color = (index & (1 << bit)) == 0
        ? const Color(0xFF171717)
        : const Color(0xFFFFFFFF);
    canvas.drawRect(Rect.fromLTWH(30 + bit * 72.0, 80, 48, 64), paint);
  }

  final label = TextPainter(
    text: TextSpan(
      text: index.toString().padLeft(2, '0'),
      style: const TextStyle(
        fontSize: 160,
        color: Color(0xFFFFFFFF),
        fontWeight: FontWeight.bold,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  label.paint(canvas, Offset((480 - label.width) / 2, 300));
  label.dispose();
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(480, 640);
  } finally {
    picture.dispose();
  }
}
