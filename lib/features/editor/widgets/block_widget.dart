import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/block.dart';
import '../../../data/models/project.dart';
import '../../../data/models/scene.dart';
import '../../../engine/blocks/block_definitions.dart';
import '../../../engine/blocks/block_factory.dart';
import '../../../engine/runtime/values.dart';
import '../block_drag_data.dart';
import '../block_text.dart';
import '../editor_controller.dart';

/// Pinta un bloque (apilable, C o reportero) de forma recursiva con sus
/// entradas editables y zonas de soltado. Es la pieza central del editor visual.
class BlockWidget extends StatelessWidget {
  const BlockWidget({
    super.key,
    required this.block,
    required this.controller,
    this.onDelete,
  });

  final BlockInstance block;
  final EditorController controller;

  /// Si no es null, muestra la "×" para quitar el bloque de su lista.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    if (project == null) return const SizedBox.shrink();
    final editable = !controller.runtime.running;
    final def = blockDefFor(project, block);
    if (def == null) return _unknownBlock(editable);

    final color = Color(def.category.colorValue);
    final fg = def.category.usesLightText ? Colors.white : const Color(0xFF3A2A00);

    switch (def.shape) {
      case BlockShape.reporter:
      case BlockShape.boolean:
        final isBool = def.shape == BlockShape.boolean;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(isBool ? 13 : 20),
            border: Border.all(color: Colors.black.withAlpha(isBool ? 46 : 20), width: 1.5),
          ),
          child: _partsWrap(def, fg, editable, project),
        );

      case BlockShape.hat:
      case BlockShape.stack:
        final isHat = def.shape == BlockShape.hat;
        return Container(
          padding: const EdgeInsets.fromLTRB(9, 5, 4, 5),
          decoration: BoxDecoration(
            color: color,
            borderRadius: isHat
                ? const BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomLeft: Radius.circular(8), bottomRight: Radius.circular(8))
                : BorderRadius.circular(8),
            boxShadow: [BoxShadow(color: Colors.black.withAlpha(46), blurRadius: 2, offset: const Offset(0, 1))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: _partsWrap(def, fg, editable, project)),
              if (onDelete != null && editable) ...[
                const SizedBox(width: 2),
                _miniButton(icon: Icons.close, tooltip: 'Quitar bloque', color: fg.withAlpha(210), onTap: onDelete),
              ],
            ],
          ),
        );

      case BlockShape.cBlock:
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 5, 4, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: _partsWrap(def, fg, editable, project)),
                    if (onDelete != null && editable) ...[
                      const SizedBox(width: 2),
                      _miniButton(icon: Icons.close, tooltip: 'Quitar bloque', color: fg.withAlpha(210), onTap: onDelete),
                    ],
                  ],
                ),
              ),
              Container(
                color: Color.lerp(color, Colors.black, 0.3),
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _statementSlot(def, 'DO', fg, editable, project),
                    if (def.midLabel != null) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(def.midLabel!, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w700)),
                      ),
                      _statementSlot(def, 'ELSE', fg, editable, project),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
                child: Text('fin', style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );
    }
  }

  // ───────────────────────── Partes de la fila ─────────────────────────

  Widget _partsWrap(BlockDef def, Color fg, bool editable, Project project) {
    final children = <Widget>[];
    final template = def.template;
    final matches = RegExp(r'\{([A-Z0-9_]+)\}').allMatches(template).toList();
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        final t = template.substring(cursor, m.start).trim();
        if (t.isNotEmpty) children.add(_label(t, fg));
      }
      final token = m.group(1)!;
      final fdef = def.fieldDef(token);
      final idef = def.inputDef(token);
      if (fdef != null) {
        children.add(_fieldChip(fdef, project, fg, editable));
      } else if (idef != null) {
        children.add(_inputSlot(idef, fg, editable, project));
      }
      cursor = m.end;
    }
    if (cursor < template.length) {
      final t = template.substring(cursor).trim();
      if (t.isNotEmpty) children.add(_label(t, fg));
    }
    if (children.isEmpty) children.add(_label(def.type, fg));
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }

  Widget _label(String text, Color fg) => Text(
        text,
        style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600, height: 1.1),
      );

  // ───────────────────────── Campos (desplegables) ─────────────────────────

  Widget _fieldChip(FieldDef fdef, Project project, Color fg, bool editable) {
    final current = block.fields[fdef.name] ?? '';
    final options = BlockFactory.resolveOptions(project, fdef, current);
    var label = current.isEmpty ? '—' : current;
    for (final o in options) {
      if (o.value == current) {
        label = o.label;
        break;
      }
    }
    return PopupMenuButton<String>(
      enabled: editable && options.isNotEmpty,
      tooltip: 'Cambiar ${fdef.label.isEmpty ? fdef.name : fdef.label}',
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      color: const Color(0xFF1B2740),
      onSelected: (value) {
        block.fields[fdef.name] = value;
        controller.markDirty();
      },
      itemBuilder: (context) => [
        for (final o in options)
          PopupMenuItem<String>(
            value: o.value,
            height: 38,
            child: Text(o.label, style: const TextStyle(color: Color(0xFFE8EEF9), fontSize: 13)),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 4, 2, 4),
        decoration: BoxDecoration(color: Colors.black.withAlpha(40), borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w700, height: 1.1)),
            Icon(Icons.arrow_drop_down, size: 18, color: fg.withAlpha(220)),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── Entradas ─────────────────────────

  Widget _inputSlot(InputDef idef, Color fg, bool editable, Project project) {
    final value = block.inputs[idef.name];

    // Reportero anidado
    if (value is BlockInstance) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: BlockWidget(
              key: ValueKey('${block.id}:${idef.name}:${value.id}'),
              block: value,
              controller: controller,
            ),
          ),
          _miniButton(
            icon: Icons.close,
            tooltip: 'Quitar expresión',
            color: fg.withAlpha(210),
            onTap: editable
                ? () {
                    block.inputs[idef.name] = _defaultFor(idef);
                    controller.markDirty();
                  }
                : null,
          ),
        ],
      );
    }

    // Condición vacía: solo acepta bloques booleanos
    if (idef.kind == InputKind.condition) {
      return DragTarget<PaletteDragData>(
        onWillAcceptWithDetails: (d) => editable && _isReporterDrop(project, d.data, booleanOnly: true),
        onAcceptWithDetails: (d) => _installReporter(idef, d.data),
        builder: (context, candidate, rejected) {
          final active = candidate.isNotEmpty;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withAlpha(active ? 76 : 36),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withAlpha(active ? 220 : 80), width: active ? 2 : 1),
            ),
            child: Text(
              'condición',
              style: TextStyle(color: fg.withAlpha(210), fontSize: 12, fontStyle: FontStyle.italic, height: 1.1),
            ),
          );
        },
      );
    }

    // Literal editable (acepta también reporteros al soltarlos encima)
    final holder = _LiteralInput(
      key: ValueKey('${block.id}:${idef.name}:literal'),
      initialValue: value,
      numeric: idef.kind == InputKind.number,
      fg: fg,
      enabled: editable,
      onChanged: (v) {
        block.inputs[idef.name] = v;
        controller.markDirty();
      },
    );
    return DragTarget<PaletteDragData>(
      onWillAcceptWithDetails: (d) => editable && _isReporterDrop(project, d.data),
      onAcceptWithDetails: (d) => _installReporter(idef, d.data),
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withAlpha(active ? 230 : 0), width: 2),
          ),
          child: holder,
        );
      },
    );
  }

  dynamic _defaultFor(InputDef idef) {
    if (idef.kind == InputKind.condition) return null;
    if (idef.kind == InputKind.any || idef.kind == InputKind.text) return idef.defaultValue ?? '';
    return idef.defaultValue ?? 0;
  }

  bool _isReporterDrop(Project project, PaletteDragData data, {bool booleanOnly = false}) {
    if (data.type == 'custom_call') return false;
    final def = BlockCatalog.byType[data.type];
    if (def == null || !def.shape.isReporter) return false;
    if (booleanOnly && def.shape != BlockShape.boolean) return false;
    return true;
  }

  void _installReporter(InputDef idef, PaletteDragData data) {
    final project = controller.project;
    if (project == null || controller.runtime.running) return;
    final reporter = BlockFactory.create(project, data.type, customId: data.customId);
    block.inputs[idef.name] = reporter;
    controller.markDirty();
  }

  // ───────────────────────── Cuerpos de bloques C ─────────────────────────

  Widget _statementSlot(BlockDef def, String key, Color fg, bool editable, Project project) {
    final raw = block.inputs[key];
    final List<BlockInstance> list;
    if (raw is List<BlockInstance>) {
      list = raw;
    } else if (raw is List) {
      list = raw.whereType<BlockInstance>().toList();
      block.inputs[key] = list;
    } else {
      list = <BlockInstance>[];
      block.inputs[key] = list;
    }

    return DragTarget<PaletteDragData>(
      onWillAcceptWithDetails: (d) => editable && isStackDrop(project, d.data),
      onAcceptWithDetails: (d) {
        if (controller.runtime.running) return;
        final p = controller.project;
        if (p == null) return;
        list.add(BlockFactory.create(p, d.data.type, customId: d.data.customId));
        controller.markDirty();
      },
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return Container(
          constraints: const BoxConstraints(minWidth: 156, minHeight: 34),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.black.withAlpha(active ? 86 : 30),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withAlpha(active ? 220 : 44), width: active ? 1.5 : 1),
          ),
          child: list.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  child: Text(
                    editable ? 'arrastra bloques aquí' : '(vacío)',
                    style: TextStyle(color: fg.withAlpha(180), fontSize: 11, fontStyle: FontStyle.italic),
                  ),
                )
              : BlockListEditor(blocks: list, controller: controller, nested: true),
        );
      },
    );
  }

  Widget _unknownBlock(bool editable) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: const Color(0xFF7F1D1D),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            block.type == 'custom_call' ? 'bloque personalizado no encontrado' : 'bloque desconocido: ${block.type}',
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
          if (onDelete != null && editable)
            _miniButton(icon: Icons.close, tooltip: 'Quitar bloque', color: Colors.white, onTap: onDelete),
        ],
      ),
    );
  }

  static Widget _miniButton({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback? onTap,
  }) {
    if (onTap == null) return const SizedBox.shrink();
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: 16),
      color: color,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(26, 26),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// Lista vertical de bloques con eliminación individual.
class BlockListEditor extends StatelessWidget {
  const BlockListEditor({
    super.key,
    required this.blocks,
    required this.controller,
    this.nested = false,
  });

  final List<BlockInstance> blocks;
  final EditorController controller;
  final bool nested;

  @override
  Widget build(BuildContext context) {
    if (blocks.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 3, bottom: i == blocks.length - 1 ? 0 : 3),
            child: BlockWidget(
              key: ValueKey(blocks[i].id),
              block: blocks[i],
              controller: controller,
              onDelete: () {
                if (controller.runtime.running) return;
                blocks.removeAt(i);
                controller.markDirty();
              },
            ),
          ),
      ],
    );
  }
}

/// ¿Se puede soltar este bloque de la paleta como sentencia (stack/C)?
bool isStackDrop(Project project, PaletteDragData data) {
  if (data.type == 'custom_call') {
    final id = data.customId;
    if (id != null) return project.customBlockById(id) != null;
    return project.customBlocks.isNotEmpty;
  }
  final def = BlockCatalog.byType[data.type];
  return def != null && !def.hidden && def.shape.isStatement;
}

/// Entrada de texto/numérica compacta que vive dentro de un bloque.
class _LiteralInput extends StatefulWidget {
  const _LiteralInput({
    super.key,
    required this.initialValue,
    required this.numeric,
    required this.fg,
    required this.enabled,
    required this.onChanged,
  });

  final dynamic initialValue;
  final bool numeric;
  final Color fg;
  final bool enabled;
  final ValueChanged<dynamic> onChanged;

  @override
  State<_LiteralInput> createState() => _LiteralInputState();
}

class _LiteralInputState extends State<_LiteralInput> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: valueToText(widget.initialValue));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  dynamic _parse(String raw) {
    final t = raw.trim().replaceAll(',', '.');
    if (t.isEmpty) return widget.numeric ? 0 : raw;
    final n = num.tryParse(t);
    if (widget.numeric) return n ?? raw;
    return n ?? raw;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.numeric ? 58 : 98,
      child: TextField(
        controller: _controller,
        readOnly: !widget.enabled,
        keyboardType: TextInputType.numberWithOptions(decimal: true, signed: true),
        inputFormatters: widget.numeric
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9\-\.,]'))]
            : null,
        textAlign: TextAlign.center,
        style: TextStyle(color: widget.fg, fontSize: 13, fontWeight: FontWeight.w700, height: 1.1),
        cursorColor: widget.fg,
        cursorHeight: 14,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Colors.black.withAlpha(36),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          counterText: '',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.white.withAlpha(170), width: 1.2),
          ),
        ),
        maxLines: 1,
        onChanged: (raw) => widget.onChanged(_parse(raw)),
      ),
    );
  }
}
