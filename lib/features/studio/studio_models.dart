import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../core/utils/png_codec.dart';

/// Herramientas de dibujo del Estudio.
enum StudioTool { pencil, eraser, bucket, eyedropper }

/// Capa de píxeles. Cada píxel es un entero ARGB (0 = transparente).
class StudioLayer {
  StudioLayer({required this.name, required List<int> pixels, this.visible = true})
      : pixels = pixels;

  String name;
  bool visible;
  List<int> pixels;

  StudioLayer copy() => StudioLayer(name: name, pixels: List<int>.from(pixels), visible: visible);
}

/// Fotograma de animación: una pila de capas (índice 0 = inferior).
class StudioFrame {
  StudioFrame({required List<StudioLayer> layers}) : layers = layers;

  List<StudioLayer> layers;
}

/// Documento del Estudio: lienzo pixel art con capas, fotogramas, simetría y
/// herramientas. Notifica a la UI con [ChangeNotifier].
class StudioDoc extends ChangeNotifier {
  StudioDoc._({
    required this.width,
    required this.height,
    required this.frames,
  });

  factory StudioDoc.blank(int width, int height) {
    final doc = StudioDoc._(
      width: width,
      height: height,
      frames: <StudioFrame>[],
    );
    doc.frames.add(StudioFrame(layers: [StudioLayer(name: 'Capa 1', pixels: List<int>.filled(width * height, 0))]));
    return doc;
  }

  final int width;
  final int height;
  final List<StudioFrame> frames;

  int frameIndex = 0;
  int layerIndex = 0;

  /// Color principal en formato ARGB (alfa 255).
  int primary = 0xFF4C97FF;

  /// Color secundario (reservado para atajos / fondo rápido).
  int secondary = 0xFF0B1220;

  bool mirrorX = false;
  StudioTool tool = StudioTool.pencil;

  StudioFrame get frame => frames[frameIndex.clamp(0, frames.length - 1).toInt()];

  StudioLayer get layer => frame.layers[layerIndex.clamp(0, frame.layers.length - 1).toInt()];

  bool get canUndoLayer => frame.layers.length > 1;

  // ───────────────────────── Selección ─────────────────────────

  void selectTool(StudioTool t) {
    if (tool == t) return;
    tool = t;
    notifyListeners();
  }

  void setPrimary(int argb) {
    primary = argb;
    notifyListeners();
  }

  void toggleMirror() {
    mirrorX = !mirrorX;
    notifyListeners();
  }

  void selectFrame(int i) {
    if (i < 0 || i >= frames.length || i == frameIndex) return;
    frameIndex = i;
    _clampLayer();
    notifyListeners();
  }

  void selectLayer(int i) {
    if (i < 0 || i >= frame.layers.length || i == layerIndex) return;
    layerIndex = i;
    notifyListeners();
  }

  void _clampLayer() {
    if (layerIndex >= frame.layers.length) layerIndex = frame.layers.length - 1;
    if (layerIndex < 0) layerIndex = 0;
  }

  // ───────────────────────── Fotogramas ─────────────────────────

  void addFrame({bool duplicate = false}) {
    final List<StudioLayer> layers;
    if (duplicate) {
      layers = frame.layers.map((l) => l.copy()).toList();
    } else {
      layers = [StudioLayer(name: 'Capa 1', pixels: List<int>.filled(width * height, 0))];
    }
    final at = frameIndex + 1;
    frames.insert(at, StudioFrame(layers: layers));
    frameIndex = at;
    layerIndex = 0;
    notifyListeners();
  }

  void removeFrame(int index) {
    if (frames.length <= 1 || index < 0 || index >= frames.length) return;
    frames.removeAt(index);
    if (frameIndex >= frames.length) frameIndex = frames.length - 1;
    if (frameIndex > index) frameIndex--;
    _clampLayer();
    notifyListeners();
  }

  // ───────────────────────── Capas ─────────────────────────

  void addLayer() {
    final base = frame.layers.length + 1;
    var name = 'Capa $base';
    var i = base;
    while (frame.layers.any((l) => l.name == name)) {
      i++;
      name = 'Capa $i';
    }
    frame.layers.add(StudioLayer(name: name, pixels: List<int>.filled(width * height, 0)));
    layerIndex = frame.layers.length - 1;
    notifyListeners();
  }

  void duplicateLayer(int index) {
    if (index < 0 || index >= frame.layers.length) return;
    final copy = frame.layers[index].copy()..name = '${frame.layers[index].name} copia';
    frame.layers.insert(index + 1, copy);
    layerIndex = index + 1;
    notifyListeners();
  }

  void removeLayer(int index) {
    if (frame.layers.length <= 1 || index < 0 || index >= frame.layers.length) return;
    frame.layers.removeAt(index);
    _clampLayer();
    notifyListeners();
  }

  void toggleLayerVisible(int index) {
    if (index < 0 || index >= frame.layers.length) return;
    frame.layers[index].visible = !frame.layers[index].visible;
    notifyListeners();
  }

  void moveLayer(int index, int delta) {
    final target = index + delta;
    if (index < 0 || index >= frame.layers.length) return;
    if (target < 0 || target >= frame.layers.length) return;
    final l = frame.layers.removeAt(index);
    frame.layers.insert(target, l);
    if (layerIndex == index) {
      layerIndex = target;
    } else if (layerIndex == target) {
      layerIndex = index;
    }
    notifyListeners();
  }

  void clearLayer() {
    final l = layer;
    l.pixels.fillRange(0, l.pixels.length, 0);
    notifyListeners();
  }

  // ───────────────────────── Pintura ─────────────────────────

  bool inBounds(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;

  int _idx(int x, int y) => y * width + x;

  int _drawColor() => tool == StudioTool.eraser ? 0 : (primary | 0xFF000000);

  void _put(StudioLayer l, int x, int y, int color) {
    if (!inBounds(x, y)) return;
    l.pixels[_idx(x, y)] = color;
    if (mirrorX) {
      final mx = width - 1 - x;
      if (mx != x) l.pixels[_idx(mx, y)] = color;
    }
  }

  /// Aplica la herramienta activa en una celda (toque / inicio de trazo).
  void applyAt(int x, int y) {
    if (!inBounds(x, y)) return;
    final l = layer;
    switch (tool) {
      case StudioTool.pencil:
      case StudioTool.eraser:
        if (!l.visible) return;
        _put(l, x, y, _drawColor());
      case StudioTool.bucket:
        if (!l.visible) return;
        final color = primary | 0xFF000000;
        _floodFillRaw(l, x, y, color);
        if (mirrorX) _floodFillRaw(l, width - 1 - x, y, color);
      case StudioTool.eyedropper:
        primary = compositeColorAt(x, y);
    }
    notifyListeners();
  }

  /// Trazo de lápiz/borrador entre dos celdas (Bresenham).
  void stroke(int x0, int y0, int x1, int y1) {
    if (tool != StudioTool.pencil && tool != StudioTool.eraser) return;
    final l = layer;
    if (!l.visible) return;
    final color = _drawColor();
    var x = x0;
    var y = y0;
    final dx = (x1 - x0).abs();
    final dy = (y1 - y0).abs();
    final sx = x0 < x1 ? 1 : -1;
    final sy = y0 < y1 ? 1 : -1;
    var err = dx - dy;
    while (true) {
      _put(l, x, y, color);
      if (x == x1 && y == y1) break;
      final e2 = 2 * err;
      if (e2 > -dy) {
        err -= dy;
        x += sx;
      }
      if (e2 < dx) {
        err += dx;
        y += sy;
      }
    }
    notifyListeners();
  }

  void _floodFillRaw(StudioLayer l, int sx, int sy, int newColor) {
    if (!inBounds(sx, sy)) return;
    final target = l.pixels[_idx(sx, sy)];
    if (target == newColor) return;
    final queue = <int>[sy * width + sx];
    var head = 0;
    l.pixels[sy * width + sx] = newColor;
    while (head < queue.length) {
      final p = queue[head++];
      final px = p % width;
      final py = p ~/ width;
      void tryPush(int nx, int ny) {
        if (nx < 0 || ny < 0 || nx >= width || ny >= height) return;
        final ni = ny * width + nx;
        if (l.pixels[ni] == target) {
          l.pixels[ni] = newColor;
          queue.add(ni);
        }
      }

      tryPush(px + 1, py);
      tryPush(px - 1, py);
      tryPush(px, py + 1);
      tryPush(px, py - 1);
    }
  }

  /// Color compuesto visible en (x, y) mirando todas las capas visibles.
  int compositeColorAt(int x, int y) {
    if (!inBounds(x, y)) return 0;
    final i = _idx(x, y);
    var out = 0;
    for (final l in frame.layers) {
      if (!l.visible) continue;
      out = _blend(out, l.pixels[i]);
    }
    return out;
  }

  static int _blend(int dst, int src) {
    final sa = (src >> 24) & 0xFF;
    if (sa == 0) return dst;
    if (sa == 255) return src;
    final da = (dst >> 24) & 0xFF;
    if (da == 0) return src;
    final sr = (src >> 16) & 0xFF, sg = (src >> 8) & 0xFF, sb = src & 0xFF;
    final dr = (dst >> 16) & 0xFF, dg = (dst >> 8) & 0xFF, db = dst & 0xFF;
    final outA = sa + da * (255 - sa) ~/ 255;
    int mix(int s, int d) => (s * sa + d * da * (255 - sa) ~/ 255) ~/ outA;
    return (outA << 24) | (mix(sr, dr) << 16) | (mix(sg, dg) << 8) | mix(sb, db);
  }

  /// Compone todas las capas visibles de un fotograma en píxeles ARGB.
  List<int> composite({int? frameIdx}) {
    final f = frames[(frameIdx ?? frameIndex).clamp(0, frames.length - 1).toInt()];
    final out = List<int>.filled(width * height, 0);
    for (final l in f.layers) {
      if (!l.visible) continue;
      for (var i = 0; i < out.length; i++) {
        final src = l.pixels[i];
        if (src == 0) continue;
        final sa = (src >> 24) & 0xFF;
        out[i] = sa == 255 ? src : _blend(out[i], src);
      }
    }
    return out;
  }

  /// Exporta el fotograma activo compuesto a PNG base64 (RGBA sin premultiplicar).
  Future<String> exportActiveFramePngBase64() async {
    final argb = composite();
    final rgba = Uint8List(width * height * 4);
    for (var i = 0; i < argb.length; i++) {
      final c = argb[i];
      final a = (c >> 24) & 0xFF;
      rgba[i * 4] = (c >> 16) & 0xFF;
      rgba[i * 4 + 1] = (c >> 8) & 0xFF;
      rgba[i * 4 + 2] = c & 0xFF;
      rgba[i * 4 + 3] = a;
    }
    return encodeRgbaToPngBase64(rgba, width, height);
  }
}

/// Paleta de colores del Estudio (ARGB).
const List<int> kStudioPalette = <int>[
  0xFF000000, 0xFF1F2937, 0xFF4B5563, 0xFF9CA3AF,
  0xFFFFFFFF, 0xFF7C2D12, 0xFFB45309, 0xFFF59E0B,
  0xFFFDE047, 0xFF84CC16, 0xFF22C55E, 0xFF0D9488,
  0xFF22D3EE, 0xFF3B82F6, 0xFF4C97FF, 0xFF6366F1,
  0xFF8B5CF6, 0xFFA855F7, 0xFFD946EF, 0xFFEC4899,
  0xFFF43F5E, 0xFFEF4444, 0xFFFB923C, 0xFFFBBF24,
  0xFFA16207, 0xFF065F46, 0xFF1E3A8A, 0xFF7F1D1D,
  0xFFE8EEF9, 0xFF94A3B8, 0xFF475569, 0xFF0B1220,
];
