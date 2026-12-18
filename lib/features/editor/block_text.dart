import '../../data/models/block.dart';
import '../../data/models/project.dart';
import '../../data/models/scene.dart';
import '../../engine/blocks/block_definitions.dart';
import '../../engine/runtime/values.dart';

/// Resuelve la definición de un bloque, incluyendo los bloques personalizados
/// (`custom_call`) que se construyen dinámicamente desde el proyecto.
BlockDef? blockDefFor(Project project, BlockInstance block) {
  if (block.type == 'custom_call') {
    final id = block.fields['CUSTOM_ID'] ?? '';
    final custom = project.customBlockById(id);
    return custom == null ? null : BlockCatalog.customCallDef(custom);
  }
  return BlockCatalog.byType[block.type];
}

/// Texto legible de un bloque con sus valores actuales (para la paleta y el
/// feedback de arrastre).
String blockText(Project project, BlockInstance block) {
  final def = blockDefFor(project, block);
  if (def == null) return block.type == 'custom_call' ? 'bloque personalizado' : block.type;
  return blockTextForDef(project, def, block);
}

String blockTextForDef(Project project, BlockDef def, BlockInstance block) {
  final actors = project.scenes.isEmpty ? const <Actor>[] : project.scenes.first.actors;
  final text = def.template.replaceAllMapped(RegExp(r'\{([A-Z0-9_]+)\}'), (match) {
    final token = match.group(1)!;
    final field = def.fieldDef(token);
    if (field != null) {
      final value = block.fields[token] ?? '';
      if (field.source == 'actors') {
        for (final a in actors) {
          if (a.id == value) return a.name;
        }
      }
      final options = field.options;
      if (options != null) {
        for (final o in options) {
          if (o.value == value) return o.label;
        }
      }
      return value.isEmpty ? '…' : value;
    }
    final input = def.inputDef(token);
    if (input != null) {
      final value = block.inputs[token];
      if (input.kind == InputKind.condition) return value == null ? 'condición' : '⟨condición⟩';
      if (input.kind == InputKind.statements) return '…';
      if (value is BlockInstance) return '⟨${_shortType(project, value)}⟩';
      return valueToText(value);
    }
    return token;
  });
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _shortType(Project project, BlockInstance block) {
  final def = blockDefFor(project, block);
  if (def == null) return '?';
  final text = blockTextForDef(project, def, block);
  return text.length > 16 ? '${text.substring(0, 16)}…' : text;
}
