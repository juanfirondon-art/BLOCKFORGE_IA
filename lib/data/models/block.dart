import 'package:flutter/foundation.dart';

import '../../core/utils/json_utils.dart';

int _idCounter = 0;

/// Genera identificadores únicos y cortos (no criptográficos).
String newId([String prefix = 'b']) {
  _idCounter++;
  return '${prefix}_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_idCounter.toRadixString(36)}';
}

/// Instancia concreta de un bloque dentro de un script o dentro de otro bloque.
///
/// Es un modelo mutable: el editor y el intérprete trabajan sobre la misma
/// instancia en memoria y la persisten con [toJson].
///
/// - [inputs]: valores de entradas. Puede ser un literal (num/String/bool),
///   un [BlockInstance] reportero anidado, `null` (condición vacía) o una
///   `List<BlockInstance>` (cuerpo de un bloque C: DO / ELSE).
/// - [fields]: valores de menús desplegables (siempre String).
class BlockInstance {
  BlockInstance({
    required this.id,
    required this.type,
    Map<String, dynamic>? inputs,
    Map<String, String>? fields,
  })  : inputs = inputs ?? <String, dynamic>{},
        fields = fields ?? <String, String>{};

  String id;
  String type;
  final Map<String, dynamic> inputs;
  final Map<String, String> fields;

  factory BlockInstance.fromJson(Map<String, dynamic> json) {
    final inputs = <String, dynamic>{};
    final rawInputs = json['inputs'];
    if (rawInputs is Map) {
      rawInputs.forEach((key, value) {
        inputs[key.toString()] = _decodeInput(value);
      });
    }
    final fields = <String, String>{};
    final rawFields = json['fields'];
    if (rawFields is Map) {
      rawFields.forEach((key, value) {
        if (value != null) fields[key.toString()] = value.toString();
      });
    }
    return BlockInstance(
      id: asString(json['id'], newId()),
      type: asString(json['type'], 'unknown'),
      inputs: inputs,
      fields: fields,
    );
  }

  static dynamic _decodeInput(dynamic v) {
    if (v is Map) {
      final block = BlockInstance.fromJson(asMap(v));
      return block;
    }
    if (v is List) {
      return v.whereType<Map>().map((e) => BlockInstance.fromJson(asMap(e))).toList();
    }
    return v;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        if (inputs.isNotEmpty)
          'inputs': inputs.map((key, value) => MapEntry(key, _encodeInput(value))),
        if (fields.isNotEmpty) 'fields': fields,
      };

  static dynamic _encodeInput(dynamic v) {
    if (v is BlockInstance) return v.toJson();
    if (v is List) return v.map(_encodeInput).toList();
    return v;
  }

  @override
  String toString() => 'BlockInstance($type, id: $id)';
}

/// Acciones de edición que la UI puede realizar sobre una lista de bloques.
@immutable
class BlockListActions {
  const BlockListActions({required this.onChanged});
  final VoidCallback onChanged;
}
