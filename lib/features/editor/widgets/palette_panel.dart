import 'package:flutter/material.dart';

import '../../../app/snack.dart';
import '../../../app/theme.dart';
import '../../../data/models/block.dart';
import '../../../data/models/custom_block.dart';
import '../../../data/models/project.dart';
import '../../../engine/blocks/block_definitions.dart';
import '../../../engine/blocks/block_factory.dart';
import '../block_drag_data.dart';
import '../block_text.dart';
import '../editor_controller.dart';

/// Paleta de bloques por categorías. En escritorio se muestra en vertical; en
/// móvil en modo [horizontal] (categorías arriba y bloques en fila deslizable).
class PalettePanel extends StatefulWidget {
  const PalettePanel({super.key, required this.controller, this.horizontal = false});

  final EditorController controller;
  final bool horizontal;

  @override
  State<PalettePanel> createState() => _PalettePanelState();
}

class _PalettePanelState extends State<PalettePanel> {
  BlockCategory _category = BlockCategory.motion;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.project;
    if (p == null) return const SizedBox.shrink();

    final tiles = <Widget>[];
    if (_category == BlockCategory.custom) {
      for (final cb in p.customBlocks) {
        final def = BlockCatalog.customCallDef(cb);
        final preview = BlockFactory.create(p, 'custom_call', customId: cb.id);
        tiles.add(_tile(c, p, def, preview: preview, customId: cb.id, customLabel: cb.name, onDeleteCustom: () => _confirmDeleteCustom(cb)));
      }
      if (tiles.isEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.horizontal)
              SizedBox(height: 42, child: _categoryStrip())
            else
              Padding(padding: const EdgeInsets.fromLTRB(10, 10, 10, 0), child: Wrap(spacing: 6, runSpacing: 6, children: _chips())),
            Expanded(child: _emptyCustom()),
          ],
        );
      }
    } else {
      for (final def in BlockCatalog.forCategory(_category)) {
        final preview = BlockFactory.create(p, def.type);
        tiles.add(_tile(c, p, def, preview: preview));
      }
    }

    if (widget.horizontal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 42, child: _categoryStrip()),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              children: [
                for (final t in tiles) Padding(padding: const EdgeInsets.only(right: 8), child: SizedBox(width: 158, child: t)),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              const Icon(Icons.widgets_outlined, size: 16, color: AppColors.textDim),
              const SizedBox(width: 6),
              const Text('Bloques', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const Spacer(),
              if (c.runtime.running) const Text('en pausa', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 11)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Wrap(spacing: 6, runSpacing: 6, children: _chips()),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 16),
            itemCount: tiles.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) => tiles[i],
          ),
        ),
      ],
    );
  }

  Widget _categoryStrip() {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      itemCount: BlockCategory.values.length,
      separatorBuilder: (_, __) => const SizedBox(width: 6),
      itemBuilder: (_, i) => _chip(BlockCategory.values[i]),
    );
  }

  List<Widget> _chips() => [for (final cat in BlockCategory.values) _chip(cat)];

  Widget _chip(BlockCategory cat) {
    final selected = _category == cat;
    final color = Color(cat.colorValue);
    final fg = cat.usesLightText ? Colors.white : const Color(0xFF3A2A00);
    return ChoiceChip(
      label: Text(cat.label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => setState(() => _category = cat),
      selectedColor: color,
      backgroundColor: AppColors.surfaceHigh,
      side: BorderSide(color: selected ? color : AppColors.border),
      labelStyle: TextStyle(color: selected ? fg : AppColors.textDim, fontSize: 12, fontWeight: FontWeight.w700),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 2),
    );
  }

  Widget _emptyCustom() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.auto_awesome_outlined, size: 34, color: AppColors.textDim),
            SizedBox(height: 8),
            Text('Aún no hay bloques personalizados', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            SizedBox(height: 4),
            Text(
              'Ve a la pestaña IA, describe un comportamiento y la IA creará un bloque arrastrable aquí.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textDim, fontSize: 11.5, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    EditorController c,
    Project project,
    BlockDef def, {
    required BlockInstance preview,
    String? customId,
    String? customLabel,
    VoidCallback? onDeleteCustom,
  }) {
    final color = Color(def.category.colorValue);
    final fg = def.category.usesLightText ? Colors.white : const Color(0xFF3A2A00);
    final shape = def.shape;
    final label = customLabel ?? blockText(project, preview);
    final radius = shape == BlockShape.cBlock
        ? const BorderRadius.only(topLeft: Radius.circular(10), topRight: Radius.circular(10), bottomLeft: Radius.circular(18), bottomRight: Radius.circular(10))
        : BorderRadius.circular(shape.isReporter ? 18 : 8);

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: radius,
        border: shape == BlockShape.boolean ? Border.all(color: Colors.black.withAlpha(50), width: 1.5) : null,
        boxShadow: [BoxShadow(color: Colors.black.withAlpha(46), blurRadius: 2, offset: const Offset(0, 1))],
      ),
      child: Row(
        children: [
          Icon(_iconFor(shape), size: 14, color: fg.withAlpha(220)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label.isEmpty ? def.type : label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.15),
            ),
          ),
        ],
      ),
    );

    final feedback = Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(shape.isReporter ? 18 : 8),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(90), blurRadius: 10, offset: const Offset(0, 4))],
        ),
        child: Text(label.isEmpty ? def.type : label, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w700)),
      ),
    );

    return Row(
      children: [
        Expanded(
          child: Draggable<PaletteDragData>(
            data: PaletteDragData(def.type, customId: customId),
            maxSimultaneousDrags: c.runtime.running ? 0 : 1,
            feedback: feedback,
            childWhenDragging: Opacity(opacity: 0.35, child: chip),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (def.type == 'custom_call') {
                  final msg = c.addBlockFromPalette('custom_call', customId: customId);
                  if (msg != null) showAppSnack(context, msg);
                } else if (shape.isReporter) {
                  showAppSnack(context, 'Los bloques redondos van dentro de una entrada: arrástralos hasta un hueco del script.');
                } else {
                  final msg = c.addBlockFromPalette(def.type);
                  if (msg != null) showAppSnack(context, msg);
                }
              },
              child: chip,
            ),
          ),
        ),
        if (onDeleteCustom != null)
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.textDim),
            tooltip: 'Eliminar bloque personalizado',
            onPressed: c.runtime.running ? null : onDeleteCustom,
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }

  IconData _iconFor(BlockShape shape) {
    switch (shape) {
      case BlockShape.hat:
        return Icons.play_arrow_rounded;
      case BlockShape.cBlock:
        return Icons.repeat_rounded;
      case BlockShape.reporter:
        return Icons.radio_button_unchecked;
      case BlockShape.boolean:
        return Icons.help_outline_rounded;
      case BlockShape.stack:
        return Icons.drag_handle_rounded;
    }
  }

  Future<void> _confirmDeleteCustom(CustomBlockDef cb) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('¿Eliminar "${cb.name}"?'),
        content: const Text('Se quitará el bloque de la paleta y de todos los scripts que lo usen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true) widget.controller.removeCustomBlock(cb.id);
  }
}
