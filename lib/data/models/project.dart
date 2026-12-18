import 'dart:convert';

import '../../core/utils/json_utils.dart';
import 'block.dart';
import 'custom_block.dart';
import 'scene.dart';

class StageSettings {
  StageSettings({
    this.width = 480,
    this.height = 270,
    this.background = '#0B1220',
    this.fencing = true,
  });

  double width;
  double height;
  String background;

  /// Si es true, los actores no pueden salir del escenario.
  bool fencing;

  factory StageSettings.fromJson(Map<String, dynamic> json) => StageSettings(
        width: asDouble(json['width'], 480).clamp(160, 4096).toDouble(),
        height: asDouble(json['height'], 270).clamp(90, 4096).toDouble(),
        background: asString(json['background'], '#0B1220'),
        fencing: asBool(json['fencing'], true),
      );

  Map<String, dynamic> toJson() => {
        'width': width,
        'height': height,
        'background': background,
        'fencing': fencing,
      };
}

class ProjectSettings {
  ProjectSettings({StageSettings? stage, this.soundsEnabled = true}) : stage = stage ?? StageSettings();

  StageSettings stage;
  bool soundsEnabled;

  factory ProjectSettings.fromJson(Map<String, dynamic> json) => ProjectSettings(
        stage: StageSettings.fromJson(asMap(json['stage'])),
        soundsEnabled: asBool(json['soundsEnabled'], true),
      );

  Map<String, dynamic> toJson() => {'stage': stage.toJson(), 'soundsEnabled': soundsEnabled};
}

class SpriteAsset {
  SpriteAsset({
    required this.id,
    required this.name,
    required this.width,
    required this.height,
    required this.pngBase64,
  });

  String id;
  String name;
  int width;
  int height;
  String pngBase64;

  factory SpriteAsset.fromJson(Map<String, dynamic> json) => SpriteAsset(
        id: asString(json['id'], newId('spr')),
        name: asString(json['name'], 'Sprite'),
        width: asInt(json['width'], 16),
        height: asInt(json['height'], 16),
        pngBase64: asString(json['pngBase64']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'width': width,
        'height': height,
        'pngBase64': pngBase64,
      };
}

/// Proyecto completo de BlockForge. Es la unidad que se guarda en disco.
class Project {
  Project({
    required this.id,
    required this.name,
    DateTime? createdAt,
    DateTime? updatedAt,
    ProjectSettings? settings,
    List<SpriteAsset>? sprites,
    List<Scene>? scenes,
    List<CustomBlockDef>? customBlocks,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now(),
        settings = settings ?? ProjectSettings(),
        sprites = sprites ?? <SpriteAsset>[],
        scenes = scenes ?? <Scene>[],
        customBlocks = customBlocks ?? <CustomBlockDef>[];

  static const String schemaName = 'blockforge.project';
  static const int schemaVersion = 1;

  String id;
  String name;
  DateTime createdAt;
  DateTime updatedAt;
  ProjectSettings settings;
  List<SpriteAsset> sprites;
  List<Scene> scenes;
  List<CustomBlockDef> customBlocks;

  Scene get mainScene {
    if (scenes.isEmpty) {
      scenes.add(Scene(id: newId('scn'), name: 'Escena principal'));
    }
    return scenes.first;
  }

  SpriteAsset? spriteById(String id) {
    for (final s in sprites) {
      if (s.id == id) return s;
    }
    return null;
  }

  CustomBlockDef? customBlockById(String id) {
    for (final c in customBlocks) {
      if (c.id == id) return c;
    }
    return null;
  }

  factory Project.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return Project(
      id: asString(json['id'], newId('prj')),
      name: asString(json['name'], 'Proyecto sin nombre'),
      createdAt: asDate(json['createdAt'] ?? now.toIso8601String()),
      updatedAt: asDate(json['updatedAt'] ?? now.toIso8601String()),
      settings: ProjectSettings.fromJson(asMap(json['settings'])),
      sprites: asMapList(json['sprites']).map(SpriteAsset.fromJson).toList(),
      scenes: asMapList(json['scenes']).map(Scene.fromJson).toList(),
      customBlocks: asMapList(json['customBlocks']).map(CustomBlockDef.fromJson).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'schema': schemaName,
        'version': schemaVersion,
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'settings': settings.toJson(),
        'sprites': sprites.map((s) => s.toJson()).toList(),
        'scenes': scenes.map((s) => s.toJson()).toList(),
        'customBlocks': customBlocks.map((c) => c.toJson()).toList(),
      };

  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Copia profunda vía JSON. Sirve para duplicar proyectos o para tests.
  Project deepCopy({String? newIdValue, String? newName}) {
    final copy = Project.fromJson(asMap(jsonDecode(jsonEncode(toJson()))));
    copy.id = newIdValue ?? newId('prj');
    copy.name = newName ?? name;
    copy.createdAt = DateTime.now();
    copy.updatedAt = DateTime.now();
    return copy;
  }
}
