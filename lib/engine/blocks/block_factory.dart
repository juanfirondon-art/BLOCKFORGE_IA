import '../../data/models/block.dart';
import '../../data/models/custom_block.dart';
import '../../data/models/project.dart';
import '../../data/models/scene.dart';
import 'block_definitions.dart';

/// Crea instancias nuevas de bloques con sus valores por defecto, resolviendo
/// menús dinámicos (objetos, variables de la escena, etc.).
class BlockFactory {
  static BlockInstance create(Project project, String type, {String? customId}) {
    if (type == 'custom_call') {
      CustomBlockDef? def;
      for (final c in project.customBlocks) {
        if (c.id == customId) def = c;
      }
      def ??= project.customBlocks.isNotEmpty ? project.customBlocks.first : null;
      if (def == null) {
        return BlockInstance(id: newId(), type: type, fields: {'CUSTOM_ID': customId ?? ''});
      }
      return createCustomCall(def);
    }

    final def = BlockCatalog.byType[type];
    if (def == null) return BlockInstance(id: newId(), type: type);

    final inputs = <String, dynamic>{};
    for (final i in def.inputs) {
      if (i.kind == InputKind.statements) {
        inputs[i.name] = <BlockInstance>[];
      } else if (i.kind == InputKind.condition) {
        inputs[i.name] = null;
      } else {
        inputs[i.name] = i.defaultValue;
      }
    }

    final fields = <String, String>{};
    for (final f in def.fields) {
      fields[f.name] = defaultFieldValue(project, f);
    }

    final block = BlockInstance(id: newId(), type: type, inputs: inputs, fields: fields);
    if (type == 'data_set_var' || type == 'data_change_var' || type == 'data_var') {
      ensureVariable(project, fields['VAR'] ?? '');
    }
    return block;
  }

  static BlockInstance createCustomCall(CustomBlockDef def) {
    final inputs = <String, dynamic>{};
    for (var i = 0; i < def.params.length; i++) {
      inputs['ARG_$i'] = def.params[i].defaultValue;
    }
    return BlockInstance(
      id: newId(),
      type: 'custom_call',
      inputs: inputs,
      fields: {'CUSTOM_ID': def.id},
    );
  }

  /// Valor inicial de un desplegable. Para `keys`/`messages` se usan las
  /// opciones definidas en el catálogo; para `actors`/`variables` se toma el
  /// primer elemento disponible del proyecto.
  static String defaultFieldValue(Project project, FieldDef f) {
    switch (f.source) {
      case 'actors':
        final scene = project.scenes.isEmpty ? null : project.scenes.first;
        final actors = scene?.actors ?? const <Actor>[];
        if (f.defaultValue.isNotEmpty && actors.any((a) => a.id == f.defaultValue)) {
          return f.defaultValue;
        }
        return actors.isEmpty ? '' : actors.first.id;
      case 'variables':
        final scene = project.scenes.isEmpty ? null : project.scenes.first;
        final vars = scene?.variables ?? const <VariableDef>[];
        if (f.defaultValue.isNotEmpty && vars.any((v) => v.name == f.defaultValue)) {
          return f.defaultValue;
        }
        if (vars.isNotEmpty) return vars.first.name;
        return f.defaultValue.isNotEmpty ? f.defaultValue : 'variable1';
      case 'keys':
        return f.defaultValue.isEmpty ? 'space' : f.defaultValue;
      case 'messages':
        return f.defaultValue.isEmpty ? 'mensaje1' : f.defaultValue;
      default:
        return f.defaultValue;
    }
  }

  /// Opciones disponibles para un desplegable dinámico en el proyecto actual.
  static List<FieldOption> resolveOptions(Project project, FieldDef f, String current) {
    List<FieldOption> options;
    if (f.options != null) {
      options = List<FieldOption>.from(f.options!);
    } else {
      switch (f.source) {
        case 'actors':
          final scene = project.scenes.isEmpty ? null : project.scenes.first;
          final actors = scene?.actors ?? const <Actor>[];
          options = [for (final a in actors) FieldOption(a.id, a.name)];
          break;
        case 'variables':
          final scene = project.scenes.isEmpty ? null : project.scenes.first;
          final vars = scene?.variables ?? const <VariableDef>[];
          options = [for (final v in vars) FieldOption(v.name, v.name)];
          break;
        case 'messages':
          options = [for (final m in messagesInUse(project)) FieldOption(m, m)];
          break;
        default:
          options = <FieldOption>[];
      }
    }
    if (current.isNotEmpty && !options.any((o) => o.value == current)) {
      options = [...options, FieldOption(current, current)];
    }
    return options;
  }

  /// Mensajes de broadcast usados en el proyecto (para los desplegables).
  static List<String> messagesInUse(Project project) {
    final result = <String>['mensaje1'];
    void visit(List<BlockInstance> blocks) {
      for (final b in blocks) {
        if (b.type == 'event_broadcast' || b.type == 'event_when_receive') {
          final m = b.fields['MSG'];
          if (m != null && m.isNotEmpty && !result.contains(m)) result.add(m);
        }
        for (final v in b.inputs.values) {
          if (v is List) visit(v.whereType<BlockInstance>().toList());
        }
      }
    }

    if (project.scenes.isNotEmpty) {
      for (final a in project.scenes.first.actors) {
        for (final s in a.scripts) {
          visit(s.blocks);
        }
      }
    }
    for (final c in project.customBlocks) {
      visit(c.body);
    }
    return result;
  }

  static VariableDef? ensureVariable(Project project, String name) {
    final n = name.trim();
    if (n.isEmpty) return null;
    final scene = project.mainScene;
    for (final v in scene.variables) {
      if (v.name == n) return v;
    }
    final created = VariableDef(id: newId('var'), name: n, value: 0);
    scene.variables.add(created);
    return created;
  }
}
