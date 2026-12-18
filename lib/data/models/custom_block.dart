import '../../core/utils/json_utils.dart';
import 'block.dart';

/// Parámetro de un bloque personalizado (creado a mano o por la IA).
class CustomBlockParam {
  const CustomBlockParam({required this.name, this.defaultValue = 0});

  final String name;
  final dynamic defaultValue;

  factory CustomBlockParam.fromJson(Map<String, dynamic> json) => CustomBlockParam(
        name: asString(json['name'], 'param'),
        defaultValue: json['default'] ?? json['defaultValue'] ?? 0,
      );

  Map<String, dynamic> toJson() => {'name': name, 'default': defaultValue};
}

/// Bloque personalizado reutilizable. Su [body] es una lista de bloques que se
/// ejecuta "en línea" cada vez que se usa `custom_call` con este [id].
class CustomBlockDef {
  CustomBlockDef({
    required this.id,
    required this.name,
    this.description = '',
    this.category = 'custom',
    List<CustomBlockParam>? params,
    List<BlockInstance>? body,
    this.createdBy = 'user',
    DateTime? createdAt,
  })  : params = params ?? <CustomBlockParam>[],
        body = body ?? <BlockInstance>[],
        createdAt = createdAt ?? DateTime.now();

  String id;
  String name;
  String description;
  String category;
  List<CustomBlockParam> params;
  List<BlockInstance> body;
  String createdBy;
  DateTime createdAt;

  factory CustomBlockDef.fromJson(Map<String, dynamic> json) => CustomBlockDef(
        id: asString(json['id'], newId('cb')),
        name: asString(json['name'], 'bloque personalizado'),
        description: asString(json['description']),
        category: asString(json['category'], 'custom'),
        params: asMapList(json['params']).map(CustomBlockParam.fromJson).toList(),
        body: asMapList(json['body']).map(BlockInstance.fromJson).toList(),
        createdBy: asString(json['createdBy'], 'user'),
        createdAt: asDate(json['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'category': category,
        'params': params.map((p) => p.toJson()).toList(),
        'body': body.map((b) => b.toJson()).toList(),
        'createdBy': createdBy,
        'createdAt': createdAt.toIso8601String(),
      };
}
