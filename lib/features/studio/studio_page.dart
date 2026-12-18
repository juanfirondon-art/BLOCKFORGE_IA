import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/editor_scope.dart';
import '../../app/snack.dart';
import '../../app/theme.dart';
import '../../data/models/project.dart';
import '../editor/editor_controller.dart';
import 'studio_models.dart';

/// Estudio de dibujo pixel art: lápiz, borrador, balde, gotero, paleta,
/// capas, fotogramas de animación y simetría espejo. Al guardar, el fotograma
/// activo se exporta como PNG base64 y se añade/actualiza en el proyecto.
class StudioPage extends StatefulWidget {
  const StudioPage({super.key});

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  StudioDoc _doc = StudioDoc.blank(16, 16);
  final TextEditingController _nameCtrl = TextEditingController(text: 'Mi sprite');
  final TextEditingController _hexCtrl = TextEditingController(text: '4C97FF');
  final FocusNode _hexFocus = FocusNode();

  bool _saving = false;
  bool _drawing = false;
  int _lastX = 0;
  int _lastY = 0;

  @override
  void initState() {
    super.initState();
    _doc.addListener(_syncHex);
  }

  @override
  void dispose() {
    _doc.removeListener(_syncHex);
    _nameCtrl.dispose();
    _hexCtrl.dispose();
    _hexFocus.dispose();
    _doc.dispose();
    super.dispose();
  }

  void _syncHex() {
    final hex = (_doc.primary & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    if (!_hexFocus.hasFocus && _hexCtrl.text.toUpperCase() != hex) {
      _hexCtrl.text = hex;
    }
  }

  void _replaceDoc(StudioDoc next) {
    final old = _doc;
    old.removeListener(_syncHex);
    next.addListener(_syncHex);
    _drawing = false;
    setState(() => _doc = next);
    _syncHex();
    // El documento anterior ya no lo usa ningún widget tras el setState.
    old.dispose();
  }

  // ───────────────────────── Interacción del lienzo ─────────────────────────

  int _clampX(double dx, double cell) => (dx / cell).floor().clamp(0, _doc.width - 1).toInt();
  int _clampY(double dy, double cell) => (dy / cell).floor().clamp(0, _doc.height - 1).toInt();

  void _onDown(Offset local, double cell) {
    final d = _doc;
    final x = _clampX(local.dx, cell);
    final y = _clampY(local.dy, cell);
    if (!d.layer.visible && d.tool != StudioTool.eyedropper) {
      showAppSnack(context, 'La capa actual está oculta. Actívala en Capas para dibujar.');
      return;
    }
    final tool = d.tool;
    d.applyAt(x, y);
    _drawing = tool == StudioTool.pencil || tool == StudioTool.eraser;
    _lastX = x;
    _lastY = y;
  }

  void _onMove(Offset local, double cell) {
    if (!_drawing) return;
    final x = _clampX(local.dx, cell);
    final y = _clampY(local.dy, cell);
    if (x == _lastX && y == _lastY) return;
    _doc.stroke(_lastX, _lastY, x, y);
    _lastX = x;
    _lastY = y;
  }

  void _onUp() {
    _drawing = false;
  }

  // ───────────────────────── Acciones ─────────────────────────

  Future<void> _saveSprite(EditorController c) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final name = _nameCtrl.text.trim().isEmpty ? 'Sprite' : _nameCtrl.text.trim();
      final existing = c.project?.sprites.where((s) => s.name.toLowerCase() == name.toLowerCase()).toList() ?? const <SpriteAsset>[];
      final pngBase64 = await _doc.exportActiveFramePngBase64();
      final sprite = c.addOrUpdateSprite(
        id: existing.isEmpty ? null : existing.first.id,
        name: name,
        width: _doc.width,
        height: _doc.height,
        pngBase64: pngBase64,
      );
      if (!mounted || sprite == null) return;
      showAppSnack(
        context,
        existing.isEmpty
            ? 'Sprite "${sprite.name}" guardado en el proyecto (${sprite.width}×${sprite.height} px).'
            : 'Sprite "${sprite.name}" actualizado con el fotograma ${_doc.frameIndex + 1}.',
      );
    } catch (e) {
      if (mounted) showAppSnack(context, 'No se pudo guardar el sprite: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _newCanvasDialog() async {
    var size = _doc.width;
    final sizes = <int>[12, 16, 24, 32];
    if (!sizes.contains(size)) size = 16;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Nuevo lienzo'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Elige el tamaño en píxeles. Se descartará el dibujo actual del estudio (los sprites ya guardados en el proyecto no se tocan).',
                  style: TextStyle(color: AppColors.textDim, fontSize: 12.5, height: 1.35),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in sizes)
                      ChoiceChip(
                        label: Text('$s × $s'),
                        selected: size == s,
                        showCheckmark: false,
                        selectedColor: AppColors.accent,
                        labelStyle: TextStyle(color: size == s ? Colors.white : AppColors.textDim, fontWeight: FontWeight.w700),
                        onSelected: (_) => setLocal(() => size = s),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton.icon(
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Crear lienzo'),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    _nameCtrl.text = 'Nuevo sprite';
    _replaceDoc(StudioDoc.blank(size, size));
  }

  // ───────────────────────── Build ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = EditorScope.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 940;
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 236, child: _toolsPanel()),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(c),
                    const Divider(height: 1),
                    Expanded(child: _canvasArea()),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              SizedBox(width: 268, child: _layersFramesPanel()),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(c),
            const Divider(height: 1),
            Expanded(child: _canvasArea()),
            const Divider(height: 1),
            SizedBox(
              height: 212,
              child: DefaultTabController(
                length: 2,
                child: Column(
                  children: [
                    Material(
                      color: AppColors.surface,
                      child: TabBar(
                        labelColor: AppColors.text,
                        unselectedLabelColor: AppColors.textDim,
                        indicatorColor: AppColors.accent,
                        labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                        tabs: const [
                          Tab(height: 40, text: 'Herramientas y color'),
                          Tab(height: 40, text: 'Capas y fotogramas'),
                        ],
                      ),
                    ),
                    Expanded(child: TabBarView(children: [_toolsPanel(), _layersFramesPanel()])),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _header(EditorController c) {
    final sprites = c.project?.sprites ?? const <SpriteAsset>[];
    final name = _nameCtrl.text.trim();
    SpriteAsset? existing;
    for (final s in sprites) {
      if (s.name.toLowerCase() == name.toLowerCase()) {
        existing = s;
        break;
      }
    }
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.brush_outlined, size: 18, color: AppColors.accent),
              SizedBox(width: 6),
              Text('Estudio pixel art', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
            ],
          ),
          SizedBox(
            width: 190,
            child: TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Nombre del sprite', isDense: true),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (sprites.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Usar el nombre de un sprite existente (se actualizará al guardar)',
              color: const Color(0xFF1B2740),
              onSelected: (v) {
                _nameCtrl.text = v;
                setState(() {});
              },
              itemBuilder: (_) => [
                for (final s in sprites)
                  PopupMenuItem<String>(
                    value: s.name,
                    height: 38,
                    child: Text('${s.name}  ·  ${s.width}×${s.height}', style: const TextStyle(fontSize: 13)),
                  ),
              ],
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.folder_open_outlined, size: 17, color: AppColors.textDim),
                    SizedBox(width: 6),
                    Text('Sprite existente', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.textDim)),
                    Icon(Icons.arrow_drop_down, size: 18, color: AppColors.textDim),
                  ],
                ),
              ),
            ),
          OutlinedButton.icon(
            onPressed: _newCanvasDialog,
            icon: const Icon(Icons.note_add_outlined, size: 17),
            label: const Text('Nuevo'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              side: const BorderSide(color: AppColors.border),
              foregroundColor: AppColors.text,
            ),
          ),
          FilledButton.icon(
            onPressed: _saving ? null : () => _saveSprite(c),
            icon: _saving
                ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_outlined, size: 17),
            label: Text(existing == null ? 'Guardar sprite' : 'Actualizar sprite', style: const TextStyle(fontWeight: FontWeight.w700)),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
          ),
          if (existing != null)
            Text('Se actualizará "${existing.name}"', style: const TextStyle(color: AppColors.textDim, fontSize: 11.5)),
        ],
      ),
    );
  }

  Widget _canvasArea() {
    return Container(
      color: const Color(0xFF070D18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availW = math.max(48.0, constraints.maxWidth - 24);
          final availH = math.max(48.0, constraints.maxHeight - 24);
          final rawCell = math.min(availW / _doc.width, availH / _doc.height);
          final cell = rawCell.floorToDouble().clamp(4.0, 56.0).toDouble();
          return Center(
            child: AnimatedBuilder(
              animation: _doc,
              builder: (context, _) => _StudioCanvas(
                doc: _doc,
                cell: cell,
                onDown: (local) => _onDown(local, cell),
                onMove: (local) => _onMove(local, cell),
                onUp: _onUp,
              ),
            ),
          );
        },
      ),
    );
  }

  // ───────────────────────── Panel de herramientas ─────────────────────────

  Widget _toolsPanel() {
    return AnimatedBuilder(
      animation: _doc,
      builder: (context, _) {
        final d = _doc;
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
          children: [
            _sectionTitle('Herramientas'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in StudioTool.values) _toolButton(d, t),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
              child: Row(
                children: [
                  const Icon(Icons.flip, size: 17, color: AppColors.textDim),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Simetría espejo X', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        Text('Duplica cada trazo en el eje central', style: TextStyle(fontSize: 10.5, color: AppColors.textDim)),
                      ],
                    ),
                  ),
                  Switch(value: d.mirrorX, onChanged: (_) => d.toggleMirror()),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _sectionTitle('Color'),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Color(d.primary | 0xFF000000),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Colors.white.withAlpha(150), width: 1.5),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _hexCtrl,
                    focusNode: _hexFocus,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F#]'))],
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1),
                    decoration: const InputDecoration(
                      labelText: 'Hex',
                      prefixText: '# ',
                      counterText: '',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 11),
                    ),
                    onChanged: (raw) {
                      final cleaned = raw.trim().replaceAll('#', '');
                      if (cleaned.length == 6) {
                        final v = int.tryParse(cleaned, radix: 16);
                        if (v != null) _doc.setPrimary(0xFF000000 | v);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final color in kStudioPalette) _swatch(d, color),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              _toolHint(d.tool),
              style: const TextStyle(color: AppColors.textDim, fontSize: 11.5, height: 1.35),
            ),
            const SizedBox(height: 6),
            Text(
              'Lienzo ${d.width} × ${d.height} px · ${d.frames.length} ${d.frames.length == 1 ? 'fotograma' : 'fotogramas'}',
              style: const TextStyle(color: AppColors.textDim, fontSize: 11.5),
            ),
          ],
        );
      },
    );
  }

  String _toolHint(StudioTool t) {
    switch (t) {
      case StudioTool.pencil:
        return 'Lápiz: mantén pulsado y arrastra para dibujar píxeles con el color actual.';
      case StudioTool.eraser:
        return 'Borrador: arrastra para dejar píxeles transparentes en la capa activa.';
      case StudioTool.bucket:
        return 'Balde: toca una zona para rellenar toda el área conectada del mismo color.';
      case StudioTool.eyedropper:
        return 'Gotero: toca el lienzo para tomar el color visible (con todas las capas).';
    }
  }

  Widget _toolButton(StudioDoc d, StudioTool t) {
    final selected = d.tool == t;
    final (IconData icon, String label) = switch (t) {
      StudioTool.pencil => (Icons.edit_outlined, 'Lápiz'),
      StudioTool.eraser => (Icons.auto_fix_normal_outlined, 'Borrador'),
      StudioTool.bucket => (Icons.format_color_fill_outlined, 'Balde'),
      StudioTool.eyedropper => (Icons.colorize_outlined, 'Gotero'),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () => d.selectTool(t),
      child: Container(
        width: 99,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: selected ? AppColors.accent : AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: selected ? Colors.white : AppColors.textDim),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _swatch(StudioDoc d, int color) {
    final selected = (d.primary & 0xFFFFFF) == (color & 0xFFFFFF);
    return Tooltip(
      message: '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => d.setPrimary(color),
        child: Container(
          width: 27,
          height: 27,
          decoration: BoxDecoration(
            color: Color(color),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected ? Colors.white : Colors.white.withAlpha(36),
              width: selected ? 2.5 : 1,
            ),
            boxShadow: selected ? [BoxShadow(color: AppColors.accent.withAlpha(180), blurRadius: 5)] : null,
          ),
        ),
      ),
    );
  }

  // ───────────────────────── Panel de capas y fotogramas ─────────────────────────

  Widget _layersFramesPanel() {
    return AnimatedBuilder(
      animation: _doc,
      builder: (context, _) {
        final d = _doc;
        final layers = d.frame.layers;
        return ListView(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
          children: [
            Row(
              children: [
                Expanded(child: _sectionTitle('Capas (${layers.length})')),
                IconButton(
                  tooltip: 'Nueva capa',
                  icon: const Icon(Icons.add, size: 19),
                  visualDensity: VisualDensity.compact,
                  onPressed: d.addLayer,
                ),
                IconButton(
                  tooltip: 'Duplicar capa activa',
                  icon: const Icon(Icons.copy_all_outlined, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => d.duplicateLayer(d.layerIndex),
                ),
              ],
            ),
            const Text('La de arriba se dibuja encima. Toca una capa para activarla.', style: TextStyle(color: AppColors.textDim, fontSize: 10.5, height: 1.3)),
            const SizedBox(height: 6),
            for (var i = layers.length - 1; i >= 0; i--) _layerTile(d, i),
            const Divider(height: 22),
            Row(
              children: [
                Expanded(child: _sectionTitle('Fotogramas (${d.frames.length})')),
                IconButton(
                  tooltip: 'Nuevo fotograma vacío',
                  icon: const Icon(Icons.add, size: 19),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => d.addFrame(),
                ),
                IconButton(
                  tooltip: 'Duplicar fotograma actual',
                  icon: const Icon(Icons.auto_awesome_motion_outlined, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => d.addFrame(duplicate: true),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < d.frames.length; i++)
                  _frameChip(d, i),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'El fotograma activo (resaltado) es el que se exporta al pulsar Guardar sprite. Duplica un fotograma para animar variaciones.',
              style: TextStyle(color: AppColors.textDim, fontSize: 10.5, height: 1.35),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: d.clearLayer,
              icon: const Icon(Icons.delete_sweep_outlined, size: 17),
              label: const Text('Limpiar capa activa'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.text,
                side: const BorderSide(color: AppColors.border),
                minimumSize: const Size(0, 36),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _layerTile(StudioDoc d, int i) {
    final l = d.frame.layers[i];
    final selected = i == d.layerIndex;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Container(
        decoration: BoxDecoration(
          color: selected ? AppColors.accent.withAlpha(40) : AppColors.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: selected ? AppColors.accent : AppColors.border),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: l.visible ? 'Ocultar capa' : 'Mostrar capa',
              icon: Icon(l.visible ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
              color: l.visible ? AppColors.text : AppColors.textDim,
              visualDensity: VisualDensity.compact,
              onPressed: () => d.toggleLayerVisible(i),
            ),
            Expanded(
              child: InkWell(
                onTap: () => d.selectLayer(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Text(
                    l.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: l.visible ? AppColors.text : AppColors.textDim,
                    ),
                  ),
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Acciones de capa',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.more_vert, size: 17, color: AppColors.textDim),
              color: const Color(0xFF1B2740),
              onSelected: (v) {
                switch (v) {
                  case 'dup':
                    d.duplicateLayer(i);
                  case 'up':
                    d.moveLayer(i, 1);
                  case 'down':
                    d.moveLayer(i, -1);
                  case 'del':
                    d.removeLayer(i);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'dup', height: 36, child: Text('Duplicar', style: TextStyle(fontSize: 12.5))),
                PopupMenuItem(value: 'up', height: 36, enabled: i < d.frame.layers.length - 1, child: const Text('Subir', style: TextStyle(fontSize: 12.5))),
                PopupMenuItem(value: 'down', height: 36, enabled: i > 0, child: const Text('Bajar', style: TextStyle(fontSize: 12.5))),
                PopupMenuItem(
                  value: 'del',
                  height: 36,
                  enabled: d.frame.layers.length > 1,
                  child: const Text('Eliminar', style: TextStyle(fontSize: 12.5, color: AppColors.danger)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _frameChip(StudioDoc d, int i) {
    final selected = i == d.frameIndex;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => d.selectFrame(i),
      child: Container(
        height: 34,
        padding: EdgeInsets.only(left: 11, right: selected && d.frames.length > 1 ? 2 : 11),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? AppColors.accent : AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${i + 1}',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: selected ? Colors.white : AppColors.text),
            ),
            if (selected && d.frames.length > 1)
              InkWell(
                onTap: () => d.removeFrame(i),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppColors.text),
      );
}

// ───────────────────────── Lienzo ─────────────────────────

class _StudioCanvas extends StatelessWidget {
  const _StudioCanvas({
    required this.doc,
    required this.cell,
    required this.onDown,
    required this.onMove,
    required this.onUp,
  });

  final StudioDoc doc;
  final double cell;
  final ValueChanged<Offset> onDown;
  final ValueChanged<Offset> onMove;
  final VoidCallback onUp;

  @override
  Widget build(BuildContext context) {
    final w = doc.width * cell;
    final h = doc.height * cell;
    return Container(
      decoration: BoxDecoration(
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(130), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => onDown(e.localPosition),
        onPointerMove: (e) => onMove(e.localPosition),
        onPointerUp: (_) => onUp(),
        onPointerCancel: (_) => onUp(),
        child: CustomPaint(
          size: Size(w, h),
          painter: _StudioPainter(doc),
        ),
      ),
    );
  }
}

class _StudioPainter extends CustomPainter {
  _StudioPainter(this.doc);

  final StudioDoc doc;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / doc.width;
    final pixels = doc.composite();

    // Fondo a cuadros (transparencia)
    final dark = Paint()..color = const Color(0xFF121A29);
    final light = Paint()..color = const Color(0xFF1C2739);
    canvas.drawRect(Offset.zero & size, dark);
    for (var y = 0; y < doc.height; y++) {
      for (var x = 0; x < doc.width; x++) {
        if ((x + y).isEven) {
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), light);
        }
      }
    }

    // Píxeles compuestos
    final px = Paint()..isAntiAlias = false;
    for (var y = 0; y < doc.height; y++) {
      for (var x = 0; x < doc.width; x++) {
        final c = pixels[y * doc.width + x];
        final a = (c >> 24) & 0xFF;
        if (a == 0) continue;
        px.color = Color(c);
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), px);
      }
    }

    // Rejilla
    if (cell >= 7) {
      final grid = Paint()
        ..color = Colors.white.withAlpha(20)
        ..strokeWidth = 1;
      for (var x = 1; x < doc.width; x++) {
        final dx = x * cell;
        canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), grid);
      }
      for (var y = 1; y < doc.height; y++) {
        final dy = y * cell;
        canvas.drawLine(Offset(0, dy), Offset(size.width, dy), grid);
      }
    }

    // Eje de simetría
    if (doc.mirrorX) {
      final mid = size.width / 2;
      final axis = Paint()
        ..color = const Color(0xFF22D3EE).withAlpha(190)
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(mid, 0), Offset(mid, size.height), axis);
    }

    // Marco
    canvas.drawRect(
      Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = AppColors.border,
    );
  }

  @override
  bool shouldRepaint(covariant _StudioPainter oldDelegate) => true;
}
