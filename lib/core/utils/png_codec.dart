import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Decodifica bytes PNG a una imagen de Flutter.
Future<ui.Image> decodePngBytes(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  return frame.image;
}

/// Convierte píxeles RGBA (no premultiplicados) en PNG codificado.
Future<Uint8List> encodeRgbaToPng(Uint8List rgba, int width, int height) async {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, completer.complete);
  final image = await completer.future;
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('No se pudo codificar el PNG');
    return data.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

Future<String> encodeRgbaToPngBase64(Uint8List rgba, int width, int height) async {
  final bytes = await encodeRgbaToPng(rgba, width, height);
  return base64Encode(bytes);
}

/// Reduce una imagen PNG en base64 para que el proyecto no crezca demasiado.
/// Si la imagen ya cabe en [maxSide] devuelve el original.
Future<String> downscalePngBase64(String pngBase64, {int maxSide = 128}) async {
  try {
    final bytes = base64Decode(pngBase64);
    final image = await decodePngBytes(bytes);
    try {
      final longest = math.max(image.width, image.height);
      if (longest <= maxSide) return pngBase64;
      final ratio = maxSide / longest;
      final w = math.max(1, (image.width * ratio).round());
      final h = math.max(1, (image.height * ratio).round());
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final src = ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
      final dst = ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      canvas.drawImageRect(image, src, dst, ui.Paint()..filterQuality = ui.FilterQuality.medium);
      final picture = recorder.endRecording();
      final resized = await picture.toImage(w, h);
      picture.dispose();
      try {
        final data = await resized.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) return pngBase64;
        return base64Encode(data.buffer.asUint8List());
      } finally {
        resized.dispose();
      }
    } finally {
      image.dispose();
    }
  } catch (_) {
    return pngBase64;
  }
}
