import 'dart:typed_data';

import 'png_codec.dart';

/// Convierte arte ASCII (una fila por string, un carácter por píxel) en un PNG
/// en base64 usando [palette] (char -> color ARGB, p. ej. 0xFF3B82F6).
/// Los caracteres no presentes en la paleta se consideran transparentes.
Future<String> pixelArtToPngBase64(List<String> rows, Map<String, int> palette) async {
  if (rows.isEmpty) return '';
  final h = rows.length;
  final w = rows.first.length;
  final rgba = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    final row = rows[y];
    for (var x = 0; x < w && x < row.length; x++) {
      final color = palette[row[x]];
      if (color == null) continue;
      final a = (color >> 24) & 0xFF;
      final r = (color >> 16) & 0xFF;
      final g = (color >> 8) & 0xFF;
      final b = color & 0xFF;
      final i = (y * w + x) * 4;
      rgba[i] = (r * a / 255).round();
      rgba[i + 1] = (g * a / 255).round();
      rgba[i + 2] = (b * a / 255).round();
      rgba[i + 3] = a;
    }
  }
  return encodeRgbaToPngBase64(rgba, w, h);
}
