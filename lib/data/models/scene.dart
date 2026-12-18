import '../../core/utils/json_utils.dart';
import 'block.dart';

class Script {
  Script({required this.id, List<BlockInstance>? blocks}) : blocks = blocks ?? <BlockInstance>[];

  String id;
  List<BlockInstance> blocks;

  factory Script.fromJson(Map<String, dynamic> json) => Script(
        id: asString(json['id'], newId('scr')),
        blocks: asMapList(json['blocks']).map(BlockInstance.fromJson).toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'blocks': blocks.map((b) => b.toJson()).toList(),
      };
}

class Actor {
  Actor({
    required this.id,
    required this.name,
    required this.spriteId,
    this.x = 0,
    this.y = 0,
    this.direction = 90,
    this.size = 32,
    this.visible = true,
    this.layer = 0,
    List<String>? tags,
    List<Script>? scripts,
  })  : tags = tags ?? <String>[],
        scripts = scripts ?? <Script>[];

  String id;
  String name;
  String spriteId;
  double x;
  double y;

  /// Dirección en grados estilo Scratch: 0 = arriba, 90 = derecha, 180 = abajo.
  double direction;

  /// Tamaño base en unidades del escenario (el bloque "tamaño %" lo escala).
  double size;
  bool visible;
  int layer;
  List<String> tags;
  List<Script> scripts;

  factory Actor.fromJson(Map<String, dynamic> json) => Actor(
        id: asString(json['id'], newId('act')),
        name: asString(json['name'], 'Objeto'),
        spriteId: asString(json['spriteId']),
        x: asDouble(json['x']),
        y: asDouble(json['y']),
        direction: asDouble(json['direction'], 90),
        size: asDouble(json['size'], 32),
        visible: asBool(json['visible'], true),
        layer: asInt(json['layer']),
        tags: asList(json['tags']).map((e) => e.toString()).toList(),
        scripts: asMapList(json['scripts']).map(Script.fromJson).toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'spriteId': spriteId,
        'x': x,
        'y': y,
        'direction': direction,
        'size': size,
        'visible': visible,
        'layer': layer,
        if (tags.isNotEmpty) 'tags': tags,
        'scripts': scripts.map((s) => s.toJson()).toList(),
      };
}

class VariableDef {
  VariableDef({required this.id, required this.name, this.value = 0});

  String id;
  String name;
  dynamic value;

  factory VariableDef.fromJson(Map<String, dynamic> json) => VariableDef(
        id: asString(json['id'], newId('var')),
        name: asString(json['name'], 'variable'),
        value: json['value'] ?? 0,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'value': value};
}

class Scene {
  Scene({
    required this.id,
    required this.name,
    List<Actor>? actors,
    List<VariableDef>? variables,
  })  : actors = actors ?? <Actor>[],
        variables = variables ?? <VariableDef>[];

  String id;
  String name;
  List<Actor> actors;
  List<VariableDef> variables;

  factory Scene.fromJson(Map<String, dynamic> json) => Scene(
        id: asString(json['id'], newId('scn')),
        name: asString(json['name'], 'Escena'),
        actors: asMapList(json['actors']).map(Actor.fromJson).toList(),
        variables: asMapList(json['variables']).map(VariableDef.fromJson).toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'actors': actors.map((a) => a.toJson()).toList(),
        'variables': variables.map((v) => v.toJson()).toList(),
      };
}
