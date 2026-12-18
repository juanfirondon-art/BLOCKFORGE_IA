import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/utils/json_utils.dart';
import '../../data/models/block.dart';
import '../../data/models/custom_block.dart';
import '../../data/models/project.dart';
import '../../data/models/scene.dart';
import '../../data/project_starter.dart';
import '../../data/project_store.dart';
import '../../engine/blocks/block_definitions.dart';
import '../../engine/blocks/block_factory.dart';
import '../../engine/runtime/game_runtime.dart';
import '../ai/ai_service.dart';
import '../ai/ai_settings.dart';

/// Estado central de la aplicación (patrón ChangeNotifier + InheritedNotifier).
/// Gestiona el proyecto abierto, selección, guardado automático, acciones de
/// edición y la comunicación con el runtime y la IA.
class EditorController extends ChangeNotifier {
  EditorController({required this.store, GameRuntime? runtime, AiService? ai})
      : runtime = runtime ?? GameRuntime(),
        ai = ai ?? AiService();

  final ProjectStore store;
  final GameRuntime runtime;
  final AiService ai;

  Project? project;
  AiSettings aiSettings = AiSettings();
  List<Project> projects = <Project>[];

  bool ready = false;
  String statusMessage = 'Listo';

  bool _dirty = false;
  bool get hasUnsavedChanges => _dirty;

  String? selectedActorId;
  String? selectedScriptId;

  Timer? _autosaveTimer;

  // ───────────────────────── Inicialización ─────────────────────────

  Future<void> init() async {
    try {
      aiSettings = await AiSettings.load();
    } catch (_) {
      aiSettings = AiSettings();
    }
    try {
      projects = await store.listProjects();
      Project? loaded;
      final lastId = await store.lastOpenedId();
      if (lastId != null) loaded = await store.loadProject(lastId);
      if (loaded == null && projects.isNotEmpty) {
        loaded = await store.loadProject(projects.first.id);
      }
      if (loaded == null) {
        loaded = await StarterProject.create();
        await store.saveProject(loaded);
        projects = await store.listProjects();
      }
      _bindProject(loaded);
      await store.setLastOpenedId(loaded.id);
    } catch (e) {
      // Si el almacenamiento falla, la app sigue siendo usable en memoria.
      statusMessage = 'Error al cargar proyectos: $e';
      _bindProject(await StarterProject.create());
    }
    ready = true;
    notifyListeners();
  }

  void _bindProject(Project p) {
    _autosaveTimer?.cancel();
    project = p;
    runtime.loadProject(p);
    final scene = p.scenes.isEmpty ? null : p.scenes.first;
    final actors = scene?.actors ?? const <Actor>[];
    selectedActorId = actors.isNotEmpty ? actors.first.id : null;
    selectedScriptId = actors.isNotEmpty && actors.first.scripts.isNotEmpty
        ? actors.first.scripts.first.id
        : null;
    _dirty = false;
    statusMessage = 'Proyecto cargado';
  }

  // ───────────────────────── Consultas de selección ─────────────────────────

  Scene? get scene {
    final p = project;
    if (p == null || p.scenes.isEmpty) return null;
    return p.scenes.first;
  }

  Actor? get selectedActor {
    final s = scene;
    if (s == null) return null;
    for (final a in s.actors) {
      if (a.id == selectedActorId) return a;
    }
    return null;
  }

  Script? get selectedScript {
    final a = selectedActor;
    if (a == null) return null;
    for (final sc in a.scripts) {
      if (sc.id == selectedScriptId) return sc;
    }
    return null;
  }

  // ───────────────────────── Guardado ─────────────────────────

  void markDirty({bool refreshRuntime = false}) {
    final p = project;
    if (p == null) return;
    p.updatedAt = DateTime.now();
    _dirty = true;
    statusMessage = 'Cambios sin guardar…';
    if (refreshRuntime) runtime.syncFromProject();
    notifyListeners();
    _scheduleAutosave();
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 900), () {
      unawaited(saveNow());
    });
  }

  Future<void> saveNow() async {
    final p = project;
    if (p == null) return;
    _autosaveTimer?.cancel();
    try {
      p.updatedAt = DateTime.now();
      await store.saveProject(p);
      _dirty = false;
      statusMessage = 'Guardado ${_hhmmss(DateTime.now())}';
    } catch (e) {
      statusMessage = 'Error al guardar: $e';
    }
    notifyListeners();
  }

  // ───────────────────────── Gestión de proyectos ─────────────────────────

  Future<void> refreshProjects() async {
    projects = await store.listProjects();
    notifyListeners();
  }

  Future<void> openProject(String id) async {
    if (project?.id == id) return;
    if (_dirty && project != null) await saveNow();
    final loaded = await store.loadProject(id);
    if (loaded == null) {
      statusMessage = 'No se encontró el proyecto';
      notifyListeners();
      return;
    }
    await store.setLastOpenedId(id);
    _bindProject(loaded);
    projects = await store.listProjects();
    notifyListeners();
  }

  Future<Project?> createProject(String name) async {
    final n = name.trim();
    if (n.isEmpty) return null;
    if (_dirty && project != null) await saveNow();
    final p = Project(
      id: newId('prj'),
      name: n,
      scenes: [Scene(id: newId('scn'), name: 'Escena principal')],
    );
    await store.saveProject(p);
    await store.setLastOpenedId(p.id);
    _bindProject(p);
    projects = await store.listProjects();
    notifyListeners();
    return p;
  }

  Future<void> duplicateProject(String id) async {
    if (_dirty && project != null) await saveNow();
    final src = await store.loadProject(id);
    if (src == null) return;
    final copy = src.deepCopy(newIdValue: newId('prj'), newName: '${src.name} (copia)');
    await store.saveProject(copy);
    projects = await store.listProjects();
    statusMessage = 'Proyecto duplicado';
    notifyListeners();
  }

  Future<void> renameProject(String id, String newName) async {
    final n = newName.trim();
    if (n.isEmpty) return;
    final current = project;
    if (current != null && current.id == id) {
      current.name = n;
      markDirty();
      await saveNow();
    } else {
      final other = await store.loadProject(id);
      if (other == null) return;
      other.name = n;
      other.updatedAt = DateTime.now();
      await store.saveProject(other);
    }
    projects = await store.listProjects();
    notifyListeners();
  }

  Future<void> deleteProject(String id) async {
    final wasCurrent = project?.id == id;
    await store.deleteProject(id);
    if (wasCurrent) {
      _autosaveTimer?.cancel();
      _dirty = false;
      project = null;
      runtime.stop();
      projects = await store.listProjects();
      if (projects.isNotEmpty) {
        await openProject(projects.first.id);
      } else {
        final p = await StarterProject.create();
        await store.saveProject(p);
        await store.setLastOpenedId(p.id);
        _bindProject(p);
        projects = await store.listProjects();
        notifyListeners();
      }
    } else {
      projects = await store.listProjects();
      notifyListeners();
    }
  }

  String exportProjectJson() {
    final p = project;
    if (p == null) return '{}';
    return const JsonEncoder.withIndent('  ').convert(p.toJson());
  }

  /// Importa un proyecto desde el JSON de un archivo `.bfai`/`.json`.
  /// Devuelve `null` si todo fue bien o un mensaje de error.
  Future<String?> importProjectJson(String text) async {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return 'El archivo no contiene un proyecto válido.';
      final raw = Map<String, dynamic>.from(decoded);
      if (raw['schema'] != Project.schemaName) {
        return 'El archivo no es un proyecto de BlockForge (schema inválido).';
      }
      if (raw['version'] is num && (raw['version'] as num) > Project.schemaVersion) {
        return 'El proyecto fue creado con una versión más reciente de BlockForge AI.';
      }
      final imported = Project.fromJson(asMap(raw));
      imported.id = newId('prj');
      imported.name = '${imported.name} (importado)';
      imported.createdAt = DateTime.now();
      imported.updatedAt = DateTime.now();
      if (imported.scenes.isEmpty) {
        imported.scenes.add(Scene(id: newId('scn'), name: 'Escena principal'));
      }
      if (_dirty && project != null) await saveNow();
      await store.saveProject(imported);
      await store.setLastOpenedId(imported.id);
      projects = await store.listProjects();
      _bindProject(imported);
      statusMessage = 'Proyecto importado';
      notifyListeners();
      return null;
    } catch (e) {
      return 'No se pudo importar el proyecto: $e';
    }
  }

  // ───────────────────────── Ajustes de IA ─────────────────────────

  Future<void> updateAiSettings(AiSettings settings) async {
    aiSettings = settings;
    await settings.save();
    notifyListeners();
  }

  // ───────────────────────── Actores ─────────────────────────

  void selectActor(String id) {
    if (selectedActorId == id) return;
    selectedActorId = id;
    final a = selectedActor;
    selectedScriptId = a != null && a.scripts.isNotEmpty ? a.scripts.first.id : null;
    notifyListeners();
  }

  void selectScript(String id) {
    if (selectedScriptId == id) return;
    selectedScriptId = id;
    notifyListeners();
  }

  Actor? addActor({String? spriteId}) {
    final p = project;
    final s = scene;
    if (p == null || s == null) return null;
    SpriteAsset? sprite;
    if (spriteId != null) sprite = p.spriteById(spriteId);
    if (sprite == null && p.sprites.isNotEmpty) sprite = p.sprites.first;
    final baseName = sprite?.name ?? 'Objeto';
    var name = baseName;
    var i = 2;
    while (s.actors.any((a) => a.name == name)) {
      name = '$baseName $i';
      i++;
    }
    final actor = Actor(
      id: newId('act'),
      name: name,
      spriteId: sprite?.id ?? '',
      size: 32,
      layer: s.actors.length,
      x: ((s.actors.length % 5) - 2) * 70.0,
      y: (((s.actors.length ~/ 5) % 3) - 1) * 50.0,
    );
    s.actors.add(actor);
    selectedActorId = actor.id;
    selectedScriptId = null;
    markDirty(refreshRuntime: true);
    return actor;
  }

  void updateActor(String actorId, void Function(Actor a) change) {
    final s = scene;
    if (s == null) return;
    for (final a in s.actors) {
      if (a.id == actorId) {
        change(a);
        break;
      }
    }
    markDirty(refreshRuntime: true);
  }

  void removeActor(String actorId) {
    final s = scene;
    if (s == null) return;
    s.actors.removeWhere((a) => a.id == actorId);
    final replacement = s.actors.isNotEmpty ? s.actors.first.id : '';
    for (final a in s.actors) {
      for (final sc in a.scripts) {
        _rewriteField(sc.blocks, 'TARGET', actorId, replacement);
      }
    }
    if (project != null) {
      for (final c in project!.customBlocks) {
        _rewriteField(c.body, 'TARGET', actorId, replacement);
      }
    }
    if (selectedActorId == actorId) {
      selectedActorId = s.actors.isNotEmpty ? s.actors.first.id : null;
      selectedScriptId = null;
    }
    markDirty(refreshRuntime: true);
  }

  /// Busca un objeto por nombre (para que la IA pueda resolver nombres).
  Actor? findActorByName(String name) {
    final s = scene;
    if (s == null) return null;
    for (final a in s.actors) {
      if (a.name.toLowerCase() == name.trim().toLowerCase()) return a;
    }
    return null;
  }

  // ───────────────────────── Scripts y bloques ─────────────────────────

  /// Añade un bloque de la paleta al script seleccionado (o crea uno nuevo).
  /// Devuelve `null` si tuvo éxito o un mensaje para mostrar al usuario.
  String? addBlockFromPalette(String type, {String? customId}) {
    if (runtime.running) return 'Detén la ejecución para editar los bloques.';
    final p = project;
    final s = scene;
    if (p == null || s == null) return 'No hay ningún proyecto abierto.';
    if (s.actors.isEmpty) return 'Crea primero un objeto en la pestaña Escenario.';

    var actor = selectedActor;
    if (actor == null) {
      actor = s.actors.first;
      selectedActorId = actor.id;
      selectedScriptId = null;
    }

    final block = BlockFactory.create(p, type, customId: customId);
    final def = BlockCatalog.byType[type];
    final isReporter = def != null && def.shape.isReporter;
    if (isReporter) {
      return 'Los bloques redondos van dentro de una entrada: arrástralos hasta un hueco del script.';
    }

    var script = selectedScript;
    if (script == null) {
      script = Script(id: newId('scr'), blocks: <BlockInstance>[block]);
      actor.scripts.add(script);
      selectedScriptId = script.id;
    } else {
      script.blocks.add(block);
    }
    markDirty();
    return null;
  }

  /// Suelta un bloque de la paleta sobre el lienzo de scripts.
  String? dropOnWorkspace(String type, {String? customId}) =>
      addBlockFromPalette(type, customId: customId);

  void removeScript(String actorId, String scriptId) {
    if (runtime.running) return;
    final s = scene;
    if (s == null) return;
    for (final a in s.actors) {
      if (a.id != actorId) continue;
      a.scripts.removeWhere((sc) => sc.id == scriptId);
      if (selectedActorId == actorId && selectedScriptId == scriptId) {
        selectedScriptId = a.scripts.isNotEmpty ? a.scripts.first.id : null;
      }
      break;
    }
    markDirty();
  }

  // ───────────────────────── Bloques personalizados (IA) ─────────────────────────

  void registerCustomBlock(CustomBlockDef def) {
    final p = project;
    if (p == null) return;
    p.customBlocks.add(def);
    _ensureVariablesInBlocks(def.body);
    statusMessage = 'Bloque "${def.name}" añadido a la paleta';
    markDirty();
  }

  void removeCustomBlock(String id) {
    if (runtime.running) return;
    final p = project;
    if (p == null) return;
    p.customBlocks.removeWhere((c) => c.id == id);
    _pruneCustomCallsInAllBlocks(id);
    markDirty();
  }

  void _ensureVariablesInBlocks(List<BlockInstance> blocks) {
    for (final b in blocks) {
      if (b.type == 'data_set_var' || b.type == 'data_change_var' || b.type == 'data_var') {
        final name = (b.fields['VAR'] ?? '').trim();
        if (name.isNotEmpty) BlockFactory.ensureVariable(project!, name);
      }
      for (final v in b.inputs.values) {
        if (v is BlockInstance) {
          _ensureVariablesInBlocks(<BlockInstance>[v]);
        } else if (v is List) {
          _ensureVariablesInBlocks(v.whereType<BlockInstance>().toList());
        }
      }
    }
  }

  void _pruneCustomCallsInAllBlocks(String customId) {
    final p = project;
    final s = scene;
    if (p == null || s == null) return;
    for (final a in s.actors) {
      for (final sc in a.scripts) {
        _pruneCustomCalls(sc.blocks, customId);
      }
    }
    for (final c in p.customBlocks) {
      _pruneCustomCalls(c.body, customId);
    }
  }

  void _pruneCustomCalls(List<BlockInstance> blocks, String customId) {
    for (var i = blocks.length - 1; i >= 0; i--) {
      final b = blocks[i];
      if (b.type == 'custom_call' && b.fields['CUSTOM_ID'] == customId) {
        blocks.removeAt(i);
        continue;
      }
      for (final key in b.inputs.keys.toList()) {
        final v = b.inputs[key];
        if (v is List) {
          final list = v.whereType<BlockInstance>().toList();
          _pruneCustomCalls(list, customId);
          b.inputs[key] = list;
        } else if (v is BlockInstance) {
          final list = <BlockInstance>[v];
          _pruneCustomCalls(list, customId);
          b.inputs[key] = list.isEmpty ? null : list.first;
        }
      }
    }
  }

  // ───────────────────────── Variables de escena ─────────────────────────

  String? addVariable([String? name]) {
    final s = scene;
    if (s == null) return null;
    final base = (name ?? 'variable').trim().isEmpty ? 'variable' : (name ?? 'variable').trim();
    var n = base;
    var i = 2;
    while (s.variables.any((v) => v.name == n)) {
      n = '$base$i';
      i++;
    }
    s.variables.add(VariableDef(id: newId('var'), name: n, value: 0));
    markDirty(refreshRuntime: true);
    return n;
  }

  void setVariableValue(String variableId, dynamic value) {
    final s = scene;
    if (s == null) return;
    for (final v in s.variables) {
      if (v.id == variableId) {
        v.value = value;
        break;
      }
    }
    markDirty(refreshRuntime: true);
  }

  void removeVariable(String variableId) {
    final s = scene;
    if (s == null) return;
    s.variables.removeWhere((v) => v.id == variableId);
    markDirty(refreshRuntime: true);
  }

  // ───────────────────────── Sprites (Estudio / IA) ─────────────────────────

  SpriteAsset? addOrUpdateSprite({
    String? id,
    required String name,
    required int width,
    required int height,
    required String pngBase64,
  }) {
    final p = project;
    if (p == null) return null;
    if (id != null) {
      for (final s in p.sprites) {
        if (s.id == id) {
          s.name = name;
          s.width = width;
          s.height = height;
          s.pngBase64 = pngBase64;
          statusMessage = 'Sprite "${s.name}" actualizado';
          markDirty(refreshRuntime: true);
          return s;
        }
      }
    }
    var unique = name.trim().isEmpty ? 'Sprite' : name.trim();
    var i = 2;
    while (p.sprites.any((s) => s.name.toLowerCase() == unique.toLowerCase())) {
      unique = '${name.trim()} $i';
      i++;
    }
    final sprite = SpriteAsset(id: newId('spr'), name: unique, width: width, height: height, pngBase64: pngBase64);
    p.sprites.add(sprite);
    statusMessage = 'Sprite "$unique" añadido';
    markDirty(refreshRuntime: true);
    return sprite;
  }

  // ───────────────────────── Utilidades internas ─────────────────────────

  void _rewriteField(List<BlockInstance> blocks, String field, String from, String to) {
    for (final b in blocks) {
      if (b.fields[field] == from) b.fields[field] = to;
      for (final v in b.inputs.values) {
        if (v is BlockInstance) {
          _rewriteField(<BlockInstance>[v], field, from, to);
        } else if (v is List) {
          _rewriteField(v.whereType<BlockInstance>().toList(), field, from, to);
        }
      }
    }
  }

  static String _hhmmss(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    runtime.dispose();
    super.dispose();
  }
}
