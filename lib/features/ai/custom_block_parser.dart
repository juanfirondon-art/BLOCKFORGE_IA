import 'dart:convert';

import '../../core/utils/json_utils.dart';
import '../../data/models/block.dart';
import '../../data/models/custom_block.dart';
import '../../data/models/project.dart';
import '../../data/models/scene.dart';
import '../../engine/blocks/block_definitions.dart';
import '../../engine/blocks/block_factory.dart';
import '../../engine/runtime/values.dart';

/// Error de formato de un bloque generado por la IA. [errors] se le devuelve
/// al modelo para que corrija su propuesta.
class BlockFormatException implements Exception {
  BlockFormatException(this.errors);
  final List<String> errors;

  @override
  String toString() => errors.join(' ');
}

class ParsedCustomBlock {
  ParsedCustomBlock({
    required this.name,
    required this.description,
    required this.params,
    required this.body,
  });

  final String name;
  final String description;
  final List<CustomBlockParam> params;
  final List<BlockInstance> body;
}

/// Valida y normaliza el JSON que devuelve la IA para un bloque personalizado.
/// Convierte el JSON "flexible" del modelo en [BlockInstance] seguros para el
/// intérprete: tipos existentes, entradas con su forma correcta, campos con
/// valores permitidos y objetos/variables existentes.
class CustomBlockParser {
  static const int maxBodyBlocks = 60;
  static const int maxDepth = 14;
  static const int maxParams = 6;

  /// Lanza [BlockFormatException] si el JSON no es válido.
  static ParsedCustomBlock parse(Project project, Map<String, dynamic> raw, {String? selfId}) {
    final errors = <String>[];

    var name = asString(raw['name']).trim();
    if (name.isEmpty) {
      errors.add('Falta "name" (nombre del bloque).');
      name = 'bloque ia';
    }
    if (name.length > 48) name = name.substring(0, 48);
    final description = asString(raw['description']).trim();

    // Parámetros
    final params = <CustomBlockParam>[];
    final paramNames = <String>{};
    final rawParams = raw['params'];
    if (rawParams is List) {
      for (final item in rawParams) {
        String pname;
        dynamic def;
        if (item is Map) {
          pname = asString(item['name']).trim();
          def = item.containsKey('default') ? item['default'] : (item['defaultValue'] ?? 0);
        } else if (item is String) {
          pname = item.trim();
          def = 0;
        } else {
          continue;
        }
        pname = pname.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
        if (pname.isEmpty) pname = 'param${params.length + 1}';
        if (!paramNames.add(pname)) continue;
        if (def == null) def = 0;
        if (def is! num) def = tryNum(def) ?? asString(def);
        params.add(CustomBlockParam(name: pname, defaultValue: def));
      }
    } else if (rawParams != null) {
      errors.add('"params" debe ser una lista.');
    }
    if (params.length > maxParams) {
      errors.add('Demasiados parámetros: ${params.length} (máximo $maxParams).');
    }

    // Cuerpo
    final body = <BlockInstance>[];
    final rawBody = raw['body'];
    if (rawBody is! List || rawBody.isEmpty) {
      errors.add('"body" debe ser una lista no vacía de bloques apilables.');
    } else {
      for (final item in rawBody) {
        final block = _parseStack(project, item, paramNames, selfId, errors, 0, 'body');
        if (block != null) body.add(block);
      }
    }
    final total = _countBlocks(body);
    if (total > maxBodyBlocks) {
      errors.add('El bloque tiene $total bloques y el máximo es $maxBodyBlocks.');
    }

    if (errors.isNotEmpty) throw BlockFormatException(errors);
    return ParsedCustomBlock(name: name, description: description, params: params, body: body);
  }

  // ───────────────────────── Bloque apilable ─────────────────────────

  static BlockInstance? _parseStack(
    Project project,
    dynamic raw,
    Set<String> paramNames,
    String? selfId,
    List<String> errors,
    int depth,
    String where,
  ) {
    if (depth > maxDepth) {
      errors.add('Anidamiento demasiado profundo en $where (máximo $maxDepth).');
      return null;
    }
    if (raw is! Map) {
      errors.add('En $where se esperaba un bloque (objeto) y llegó ${jsonEncode(raw)}.');
      return null;
    }
    final json = asMap(raw);
    final type = asString(json['type']).trim();

    if (type == 'custom_call') return _parseCustomCall(project, json, paramNames, selfId, errors, depth, where);

    final def = BlockCatalog.byType[type];
    if (def == null || def.hidden) {
      errors.add('Tipo de bloque desconocido en $where: "$type".');
      return null;
    }
    if (def.shape == BlockShape.hat) {
      errors.add('El bloque sombrero "$type" en $where no puede ir dentro de "body"; solo se permiten bloques apilables (stack o C).');
      return null;
    }
    if (!def.shape.isStatement) {
      errors.add('El reportero "$type" en $where no puede ir suelto en "body"; debe ir dentro de una entrada.');
      return null;
    }

    final block = BlockInstance(id: newId(), type: type);
    _fillInputsAndFields(project, def, block, json, paramNames, selfId, errors, depth, '$where→$type');
    return block;
  }

  static BlockInstance? _parseCustomCall(
    Project project,
    Map<String, dynamic> json,
    Set<String> paramNames,
    String? selfId,
    List<String> errors,
    int depth,
    String where,
  ) {
    final fields = _lowerKeys(asMap(json['fields']));
    final customId = asString(fields['custom_id'] ?? json['customId']).trim();
    CustomBlockDef? target;
    for (final c in project.customBlocks) {
      if (c.id == customId && c.id != selfId) target = c;
    }
    if (target == null) {
      errors.add('custom_call en $where referencia un bloque personalizado inexistente (o a sí mismo): "$customId". '
          'Ids válidos: ${project.customBlocks.where((c) => c.id != selfId).map((c) => c.id).join(', ')}.');
      return null;
    }
    final call = BlockFactory.createCustomCall(target);
    final rawInputs = _lowerKeys(asMap(json['inputs']));
    for (var i = 0; i < target.params.length; i++) {
      final v = rawInputs['arg_$i'];
      if (v == null) continue;
      call.inputs['ARG_$i'] = v is Map
          ? _parseReporter(project, v, paramNames, selfId, errors, depth + 1, false, '$where→custom_call.ARG_$i')
          : v;
    }
    return call;
  }

  // ───────────────────────── Reporteros ─────────────────────────

  static BlockInstance? _parseReporter(
    Project project,
    dynamic raw,
    Set<String> paramNames,
    String? selfId,
    List<String> errors,
    int depth,
    bool expectBoolean,
    String where,
  ) {
    if (depth > maxDepth) {
      errors.add('Anidamiento demasiado profundo en $where (máximo $maxDepth).');
      return null;
    }
    if (raw is! Map) {
      errors.add('En $where se esperaba un bloque reportero (objeto) y llegó ${jsonEncode(raw)}.');
      return null;
    }
    final json = asMap(raw);
    final type = asString(json['type']).trim();

    if (type == 'data_param') {
      final fields = _lowerKeys(asMap(json['fields']));
      final pname = asString(fields['name'] ?? json['param'] ?? json['name']).trim();
      if (!paramNames.contains(pname)) {
        errors.add('data_param en $where usa el parámetro "$pname", que no está declarado en "params" '
            '(declarados: ${paramNames.isEmpty ? 'ninguno' : paramNames.join(', ')}).');
        return null;
      }
      return BlockInstance(id: newId(), type: 'data_param', fields: {'NAME': pname});
    }

    final def = BlockCatalog.byType[type];
    if (def == null || def.hidden) {
      errors.add('Tipo de reportero desconocido en $where: "$type".');
      return null;
    }
    if (!def.shape.isReporter) {
      errors.add('El bloque "$type" en $where no es un reportero; se esperaba un bloque que devuelva un valor.');
      return null;
    }
    if (expectBoolean && def.shape != BlockShape.boolean) {
      errors.add('La condición en $where debe ser un bloque booleano (hexagonal), pero "$type" devuelve un valor normal.');
    }

    final block = BlockInstance(id: newId(), type: type);
    _fillInputsAndFields(project, def, block, json, paramNames, selfId, errors, depth, '$where→$type');
    return block;
  }

  // ───────────────────────── Entradas y campos ─────────────────────────

  static void _fillInputsAndFields(
    Project project,
    BlockDef def,
    BlockInstance block,
    Map<String, dynamic> json,
    Set<String> paramNames,
    String? selfId,
    List<String> errors,
    int depth,
    String where,
  ) {
    final rawInputs = _lowerKeys(asMap(json['inputs']));

    for (final idef in def.inputs) {
      final key = idef.name.toLowerCase();
      final has = rawInputs.containsKey(key);
      final v = rawInputs[key];
      final label = '$where.${idef.name}';

      switch (idef.kind) {
        case InputKind.statements:
          final list = <BlockInstance>[];
          if (v is List) {
            for (final item in v) {
              final child = _parseStack(project, item, paramNames, selfId, errors, depth + 1, label);
              if (child != null) list.add(child);
            }
          } else if (has && v != null) {
            errors.add('La entrada "$label" debe ser una lista de bloques.');
          }
          block.inputs[idef.name] = list;
          break;

        case InputKind.condition:
          if (v == null) {
            block.inputs[idef.name] = null;
          } else if (v is Map) {
            block.inputs[idef.name] = _parseReporter(project, v, paramNames, selfId, errors, depth + 1, true, label);
          } else {
            errors.add('La condición "$label" debe ser un bloque booleano anidado, no ${jsonEncode(v)}.');
            block.inputs[idef.name] = null;
          }
          break;

        case InputKind.number:
          if (v is Map) {
            block.inputs[idef.name] = _parseReporter(project, v, paramNames, selfId, errors, depth + 1, false, label);
          } else if (!has || v == null) {
            block.inputs[idef.name] = idef.defaultValue ?? 0;
          } else {
            final n = v is num ? v : tryNum(v);
            if (n == null) {
              errors.add('La entrada "$label" debe ser un número o un reportero, y llegó ${jsonEncode(v)}.');
              block.inputs[idef.name] = idef.defaultValue ?? 0;
            } else {
              block.inputs[idef.name] = n;
            }
          }
          break;

        case InputKind.any:
        case InputKind.text:
          if (v is Map) {
            block.inputs[idef.name] = _parseReporter(project, v, paramNames, selfId, errors, depth + 1, false, label);
          } else if (!has || v == null) {
            block.inputs[idef.name] = idef.defaultValue;
          } else if (v is List) {
            errors.add('La entrada "$label" no puede ser una lista.');
            block.inputs[idef.name] = idef.defaultValue;
          } else {
            block.inputs[idef.name] = v;
          }
          break;
      }
    }

    final rawFields = _lowerKeys(asMap(json['fields']));
    for (final fdef in def.fields) {
      final raw = rawFields[fdef.name.toLowerCase()];
      final provided = raw != null && raw.toString().trim().isNotEmpty;
      final label = '$where.${fdef.name}';
      String? chosen;

      if (fdef.source == 'actors') {
        if (!provided) {
          errors.add('Falta el campo "$label" (id de objeto).');
        } else {
          final wanted = raw.toString().trim();
          final actors = project.scenes.isEmpty ? const <Actor>[] : project.scenes.first.actors;
          Actor? match;
          for (final a in actors) {
            if (a.id == wanted) {
              match = a;
              break;
            }
          }
          if (match == null) {
            for (final a in actors) {
              if (a.name.toLowerCase() == wanted.toLowerCase()) {
                match = a;
                break;
              }
            }
          }
          if (match == null) {
            errors.add('El campo "$label" referencia un objeto desconocido "$wanted". '
                'Valores válidos (id): ${actors.map((a) => '${a.id} (${a.name})').join(', ')}.');
          } else {
            chosen = match.id;
          }
        }
      } else if (fdef.source == 'variables') {
        if (!provided) {
          errors.add('Falta el campo "$label" (nombre de variable).');
        } else {
          chosen = raw.toString().trim();
        }
      } else if (fdef.source == 'messages') {
        chosen = provided ? raw.toString().trim() : (fdef.defaultValue.isEmpty ? 'mensaje1' : fdef.defaultValue);
      } else if (fdef.options != null) {
        final options = fdef.options!;
        if (provided) {
          final wanted = raw.toString().trim();
          for (final o in options) {
            if (o.value == wanted) {
              chosen = o.value;
              break;
            }
          }
          if (chosen == null) {
            for (final o in options) {
              if (o.label.toLowerCase() == wanted.toLowerCase()) {
                chosen = o.value;
                break;
              }
            }
          }
          if (chosen == null && fdef.name == 'OPTION') {
            final w = wanted.toLowerCase();
            if (w == 'todo' || w == 'todos' || w == 'all') {
              chosen = 'all';
            } else if (w == 'este script' || w == 'this') {
              chosen = 'this';
            }
          }
          if (chosen == null) {
            errors.add('El campo "$label" tiene un valor no permitido ${jsonEncode(raw)}. '
                'Opciones: ${options.map((o) => o.value).join(', ')}.');
          }
        } else if (fdef.defaultValue.isNotEmpty) {
          chosen = fdef.defaultValue;
        } else {
          errors.add('Falta el campo "$label". Opciones: ${options.map((o) => o.value).join(', ')}.');
        }
      } else {
        chosen = provided ? raw.toString() : fdef.defaultValue;
      }

      if (chosen != null) block.fields[fdef.name] = chosen;
    }
  }

  static Map<String, dynamic> _lowerKeys(Map<String, dynamic> map) {
    final result = <String, dynamic>{};
    map.forEach((k, v) => result[k.toLowerCase()] = v);
    return result;
  }

  static int _countBlocks(List<BlockInstance> blocks) {
    var total = 0;
    for (final b in blocks) {
      total++;
      for (final v in b.inputs.values) {
        if (v is BlockInstance) {
          total += _countBlocks([v]);
        } else if (v is List) {
          total += _countBlocks(v.whereType<BlockInstance>().toList());
        }
      }
    }
    return total;
  }
}
