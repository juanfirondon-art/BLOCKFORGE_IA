import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/utils/png_codec.dart';
import '../../data/models/block.dart';
import '../../data/models/custom_block.dart';
import '../../data/models/project.dart';
import '../../data/models/scene.dart';
import 'values.dart';

/// Estado en tiempo de ejecución de un objeto (actor) del escenario.
class ActorState {
  ActorState({
    required this.x,
    required this.y,
    this.direction = 90,
    this.sizeScale = 1,
    this.visible = true,
    this.sayText,
    this.sayUntil,
  });

  factory ActorState.fromActor(Actor a) =>
      ActorState(x: a.x, y: a.y, direction: a.direction, visible: a.visible);

  double x;
  double y;

  /// 0 = arriba, 90 = derecha (grados).
  double direction;

  /// Multiplicador sobre `Actor.size` (1 = 100 %).
  double sizeScale;
  bool visible;
  String? sayText;
  DateTime? sayUntil;

  bool get isSaying {
    final until = sayUntil;
    return visible && sayText != null && sayText!.isNotEmpty && until != null && DateTime.now().isBefore(until);
  }

  void resetFrom(Actor a) {
    x = a.x;
    y = a.y;
    direction = a.direction;
    sizeScale = 1;
    visible = a.visible;
    sayText = null;
    sayUntil = null;
  }
}

/// Contexto de un hilo de ejecución (un script corriendo).
class _Ctx {
  _Ctx(this.gen, this.actorId);
  final int gen;
  final String actorId;

  /// Parámetros del bloque personalizado en ejecución.
  Map<String, dynamic> params = const <String, dynamic>{};
  bool stopThisScript = false;
  int depth = 0;
}

/// Intérprete en tiempo real del AST de bloques + estado del escenario.
///
/// Es un [ChangeNotifier]: la vista del escenario se repinta con cada tick
/// mientras el juego está en marcha. El motor usa coordenadas estilo Scratch:
/// origen en el centro, x hacia la derecha, y hacia arriba, dirección 0 =
/// arriba y 90 = derecha.
class GameRuntime extends ChangeNotifier {
  Project? _project;
  bool _running = false;
  int _generation = 0;
  int _activeThreads = 0;

  final Map<String, ActorState> _states = <String, ActorState>{};
  final Map<String, dynamic> _vars = <String, dynamic>{};

  /// Teclas presionadas ahora mismo (nombres en minúsculas: 'space', 'up', 'w'...).
  final Set<String> pressedKeys = <String>{};

  double mouseX = 0;
  double mouseY = 0;
  bool pointerDown = false;

  Stopwatch _stopwatch = Stopwatch();
  Timer? _frameTimer;
  Completer<void>? _framePulse;
  final math.Random _rand = math.Random();

  final Map<String, ui.Image> _images = <String, ui.Image>{};
  final Map<String, String> _spriteSources = <String, String>{};
  final Map<String, int> _spriteRequests = <String, int>{};
  final Set<String> _failedSprites = <String>{};

  static const Duration frameDuration = Duration(milliseconds: 16);

  Project? get project => _project;
  bool get running => _running;
  int get activeThreads => _running ? _activeThreads : 0;

  double get elapsedSeconds => _running ? _stopwatch.elapsedMilliseconds / 1000.0 : 0;

  Map<String, ActorState> get states => _states;
  Map<String, dynamic> get variables => _vars;

  ActorState? stateOf(String actorId) => _states[actorId];

  ui.Image? imageFor(String spriteId) => _images[spriteId];

  /// Evento opcional para sonidos (tests o plataformas sin SystemSound).
  void Function(String sound)? onSound;

  // ───────────────────────── Carga y sincronización ─────────────────────────

  /// Asocia el runtime a un proyecto. Si es otro proyecto, detiene la ejecución
  /// y libera las imágenes cargadas.
  void loadProject(Project project) {
    if (!identical(_project, project)) {
      _stopInternal(notify: false);
      _disposeImages();
      _project = project;
    }
    syncFromProject();
  }

  /// Refresca el estado "en reposo" desde el modelo (posición, variables...).
  /// Si el juego está corriendo no pisa el estado en vivo del escenario.
  void syncFromProject() {
    final p = _project;
    if (p == null) return;
    if (!_running) {
      final scene = p.mainScene;
      final ids = <String>{for (final a in scene.actors) a.id};
      _states.removeWhere((id, _) => !ids.contains(id));
      for (final a in scene.actors) {
        final existing = _states[a.id];
        if (existing == null) {
          _states[a.id] = ActorState.fromActor(a);
        } else {
          existing.resetFrom(a);
        }
      }
      _vars
        ..clear()
        ..addEntries(scene.variables.map((v) => MapEntry<String, dynamic>(v.name, v.value)));
    }
    _loadSprites();
    notifyListeners();
  }

  /// Lanza todos los scripts "al hacer clic en ▶".
  void start() {
    final p = _project;
    if (p == null || _running) return;
    final scene = p.mainScene;

    _generation++;
    final gen = _generation;
    _running = true;
    _activeThreads = 0;

    _states
      ..clear()
      ..addEntries(scene.actors.map((a) => MapEntry<String, ActorState>(a.id, ActorState.fromActor(a))));
    _vars
      ..clear()
      ..addEntries(scene.variables.map((v) => MapEntry<String, dynamic>(v.name, v.value)));
    pressedKeys.clear();
    pointerDown = false;
    _stopwatch = Stopwatch()..start();

    _startTicker();
    _loadSprites();
    notifyListeners();

    for (final actor in scene.actors) {
      for (final script in actor.scripts) {
        if (script.blocks.isEmpty) continue;
        if (script.blocks.first.type == 'event_when_started') {
          _spawn(gen, actor.id, script.blocks);
        }
      }
    }
  }

  /// Detiene la ejecución y devuelve los objetos y variables a su estado inicial.
  void stop() => _stopInternal();

  void _stopInternal({bool notify = true}) {
    _generation++;
    _running = false;
    _activeThreads = 0;
    _frameTimer?.cancel();
    _frameTimer = null;
    final pulse = _framePulse;
    _framePulse = null;
    if (pulse != null && !pulse.isCompleted) pulse.complete();
    _stopwatch.stop();
    pressedKeys.clear();
    pointerDown = false;

    final p = _project;
    if (p != null) {
      final scene = p.mainScene;
      final ids = <String>{for (final a in scene.actors) a.id};
      _states.removeWhere((id, _) => !ids.contains(id));
      for (final a in scene.actors) {
        (_states[a.id] ??= ActorState.fromActor(a)).resetFrom(a);
      }
      _vars
        ..clear()
        ..addEntries(scene.variables.map((v) => MapEntry<String, dynamic>(v.name, v.value)));
    }
    if (notify) notifyListeners();
  }

  // ───────────────────────── Entradas (teclado / puntero) ─────────────────────────

  void setKey(String key, bool down) {
    final k = key.toLowerCase();
    if (down) {
      final isNew = pressedKeys.add(k);
      if (isNew && _running) _fireKeyHats(k);
    } else {
      pressedKeys.remove(k);
    }
  }

  /// Actualiza el puntero en coordenadas del escenario (origen en el centro).
  void setPointer(double worldX, double worldY, {bool? down}) {
    mouseX = worldX;
    mouseY = worldY;
    if (down != null) {
      final wasDown = pointerDown;
      pointerDown = down;
      if (down && !wasDown && _running) _handleClick(worldX, worldY);
    }
  }

  void _handleClick(double worldX, double worldY) {
    final p = _project;
    if (p == null) return;
    final gen = _generation;
    for (final actor in p.mainScene.actors) {
      final st = _states[actor.id];
      if (st == null || !st.visible) continue;
      final radius = actor.size * st.sizeScale * 0.5;
      final dx = st.x - worldX;
      final dy = st.y - worldY;
      if (dx * dx + dy * dy > radius * radius) continue;
      for (final script in actor.scripts) {
        if (script.blocks.isNotEmpty && script.blocks.first.type == 'event_when_clicked') {
          _spawn(gen, actor.id, script.blocks);
        }
      }
    }
  }

  void _fireKeyHats(String key) {
    final p = _project;
    if (p == null) return;
    final gen = _generation;
    for (final actor in p.mainScene.actors) {
      for (final script in actor.scripts) {
        if (script.blocks.isEmpty) continue;
        final hat = script.blocks.first;
        if (hat.type == 'event_when_key_pressed' && (hat.fields['KEY'] ?? '').toLowerCase() == key) {
          _spawn(gen, actor.id, script.blocks);
        }
      }
    }
  }

  void _broadcast(String message, int gen) {
    final p = _project;
    if (p == null || !_running || gen != _generation) return;
    for (final actor in p.mainScene.actors) {
      for (final script in actor.scripts) {
        if (script.blocks.isEmpty) continue;
        final hat = script.blocks.first;
        if (hat.type == 'event_when_receive' && (hat.fields['MSG'] ?? '') == message) {
          _spawn(gen, actor.id, script.blocks);
        }
      }
    }
  }

  // ───────────────────────── Planificador de hilos ─────────────────────────

  void _spawn(int gen, String actorId, List<BlockInstance> blocks, [Map<String, dynamic>? params]) {
    final ctx = _Ctx(gen, actorId);
    if (params != null) ctx.params = params;
    _activeThreads++;
    unawaited(_runList(ctx, blocks).whenComplete(() {
      if (gen == _generation) _activeThreads = math.max(0, _activeThreads - 1);
    }));
  }

  void _startTicker() {
    _frameTimer?.cancel();
    _framePulse = Completer<void>();
    _frameTimer = Timer.periodic(frameDuration, (_) {
      if (!_running) return;
      final pulse = _framePulse;
      _framePulse = Completer<void>();
      if (pulse != null && !pulse.isCompleted) pulse.complete();
      notifyListeners();
    });
  }

  /// Espera al siguiente fotograma lógico (60 fps). Así los bucles `por siempre`
  /// consumen CPU de forma controlada y el movimiento es fluido.
  Future<void> _nextFrame() {
    if (!_running) return Future<void>.value();
    return (_framePulse ??= Completer<void>()).future;
  }

  bool _alive(_Ctx ctx) => _running && ctx.gen == _generation && !ctx.stopThisScript;

  // ───────────────────────── Ejecución de bloques ─────────────────────────

  Future<void> _runList(_Ctx ctx, List<BlockInstance> blocks) async {
    if (ctx.depth > 200) return;
    ctx.depth++;
    try {
      for (final block in blocks) {
        if (!_alive(ctx)) break;
        await _exec(ctx, block);
      }
    } catch (e, st) {
      debugPrint('BlockForge runtime: error de ejecución: $e\n$st');
    } finally {
      ctx.depth--;
    }
  }

  List<BlockInstance> _listInput(BlockInstance block, String key) {
    final v = block.inputs[key];
    if (v is List) return v.whereType<BlockInstance>().toList(growable: false);
    return const <BlockInstance>[];
  }

  Future<dynamic> _eval(_Ctx ctx, dynamic value) async {
    if (value is BlockInstance) return _evalReporter(ctx, value);
    return value;
  }

  Future<double> _numOf(_Ctx ctx, BlockInstance block, String key) async =>
      asNum(await _eval(ctx, block.inputs[key]));

  Future<double> _binNum(_Ctx ctx, BlockInstance block, double Function(double a, double b) op) async {
    final a = await _numOf(ctx, block, 'A');
    final b = await _numOf(ctx, block, 'B');
    return op(a, b);
  }

  Future<dynamic> _evalReporter(_Ctx ctx, BlockInstance b) async {
    switch (b.type) {
      case 'data_param':
        return ctx.params[b.fields['NAME'] ?? ''] ?? 0;
      case 'data_var':
        return _readVar(b.fields['VAR'] ?? '');
      case 'operator_add':
        return _binNum(ctx, b, (a, c) => a + c);
      case 'operator_subtract':
        return _binNum(ctx, b, (a, c) => a - c);
      case 'operator_multiply':
        return _binNum(ctx, b, (a, c) => a * c);
      case 'operator_divide':
        return _binNum(ctx, b, (a, c) => c == 0 ? 0 : a / c);
      case 'operator_random':
        return _randomValue(await _numOf(ctx, b, 'FROM'), await _numOf(ctx, b, 'TO'));
      case 'operator_gt':
        return await _binNum(ctx, b, (a, c) => a > c ? 1 : 0) == 1;
      case 'operator_lt':
        return await _binNum(ctx, b, (a, c) => a < c ? 1 : 0) == 1;
      case 'operator_equals': {
        final a = await _eval(ctx, b.inputs['A']);
        final c = await _eval(ctx, b.inputs['B']);
        return looseEquals(a, c);
      }
      case 'operator_and':
        if (!truthy(await _eval(ctx, b.inputs['A']))) return false;
        return truthy(await _eval(ctx, b.inputs['B']));
      case 'operator_or':
        if (truthy(await _eval(ctx, b.inputs['A']))) return true;
        return truthy(await _eval(ctx, b.inputs['B']));
      case 'operator_not':
        return !truthy(await _eval(ctx, b.inputs['A']));
      case 'operator_join': {
        final a = valueToText(await _eval(ctx, b.inputs['A']));
        final c = valueToText(await _eval(ctx, b.inputs['B']));
        return '$a$c';
      }
      case 'sensing_key_pressed':
        return pressedKeys.contains((b.fields['KEY'] ?? '').toLowerCase());
      case 'sensing_mouse_x':
        return mouseX;
      case 'sensing_mouse_y':
        return mouseY;
      case 'sensing_mouse_down':
        return pointerDown;
      case 'sensing_touching_actor':
        return _isTouching(ctx.actorId, b.fields['TARGET'] ?? '');
      case 'sensing_touching_edge':
        return _isTouchingEdge(ctx.actorId);
      case 'sensing_timer':
        return elapsedSeconds;
    }
    return 0;
  }

  dynamic _randomValue(double from, double to) {
    final lo = math.min(from, to);
    final hi = math.max(from, to);
    final bothIntegers = lo == lo.roundToDouble() && hi == hi.roundToDouble();
    if (bothIntegers) {
      final span = (hi - lo).round();
      if (span <= 0) return lo.round();
      if (span > 1000000000) return lo.round() + _rand.nextInt(1000000000);
      return lo.round() + _rand.nextInt(span + 1);
    }
    return lo + _rand.nextDouble() * (hi - lo);
  }

  Future<void> _exec(_Ctx ctx, BlockInstance b) async {
    final state = _states[ctx.actorId];
    if (state == null) return;
    final project = _project;
    if (project == null) return;

    switch (b.type) {
      // ── Eventos (los sombreros no hacen nada al ejecutarse) ──
      case 'event_when_started':
      case 'event_when_key_pressed':
      case 'event_when_clicked':
      case 'event_when_receive':
        return;
      case 'event_broadcast':
        _broadcast(b.fields['MSG'] ?? '', ctx.gen);
        return;

      // ── Movimiento ──
      case 'motion_move_steps': {
        final steps = await _numOf(ctx, b, 'STEPS');
        final rad = state.direction * math.pi / 180.0;
        state.x += math.sin(rad) * steps;
        state.y += math.cos(rad) * steps;
        _fence(ctx.actorId, state, project);
        return;
      }
      case 'motion_turn_right':
        state.direction = _normDir(state.direction + await _numOf(ctx, b, 'DEGREES'));
        return;
      case 'motion_turn_left':
        state.direction = _normDir(state.direction - await _numOf(ctx, b, 'DEGREES'));
        return;
      case 'motion_point_in_direction':
        state.direction = _normDir(await _numOf(ctx, b, 'DIRECTION'));
        return;
      case 'motion_point_towards': {
        final target = _actorById(project.mainScene, b.fields['TARGET'] ?? '');
        final ts = target == null ? null : _states[target.id];
        if (target != null && ts != null && target.id != ctx.actorId) {
          final dx = ts.x - state.x;
          final dy = ts.y - state.y;
          if (dx != 0 || dy != 0) state.direction = _normDir(math.atan2(dx, dy) * 180 / math.pi);
        }
        return;
      }
      case 'motion_go_to_xy': {
        final x = await _numOf(ctx, b, 'X');
        final y = await _numOf(ctx, b, 'Y');
        state.x = x;
        state.y = y;
        _fence(ctx.actorId, state, project);
        return;
      }
      case 'motion_change_x':
        state.x += await _numOf(ctx, b, 'DX');
        _fence(ctx.actorId, state, project);
        return;
      case 'motion_change_y':
        state.y += await _numOf(ctx, b, 'DY');
        _fence(ctx.actorId, state, project);
        return;
      case 'motion_set_x':
        state.x = await _numOf(ctx, b, 'X');
        _fence(ctx.actorId, state, project);
        return;
      case 'motion_set_y':
        state.y = await _numOf(ctx, b, 'Y');
        _fence(ctx.actorId, state, project);
        return;

      // ── Apariencia ──
      case 'looks_say': {
        final text = valueToText(await _eval(ctx, b.inputs['TEXT']));
        final secs = (await _numOf(ctx, b, 'SECS')).clamp(0.1, 600.0);
        state.sayText = text;
        state.sayUntil = DateTime.now().add(Duration(milliseconds: (secs * 1000).round()));
        return;
      }
      case 'looks_show':
        state.visible = true;
        return;
      case 'looks_hide':
        state.visible = false;
        return;
      case 'looks_set_size':
        state.sizeScale = ((await _numOf(ctx, b, 'PERCENT')) / 100.0).clamp(0.05, 10.0).toDouble();
        return;
      case 'looks_change_size':
        state.sizeScale =
            (state.sizeScale + (await _numOf(ctx, b, 'PERCENT')) / 100.0).clamp(0.05, 10.0).toDouble();
        return;

      // ── Sonido ──
      case 'sound_play': {
        final sound = b.fields['SOUND'] ?? 'click';
        final cb = onSound;
        if (cb != null) {
          cb(sound);
        } else if (project.settings.soundsEnabled) {
          try {
            await SystemSound.play(sound == 'alert' ? SystemSoundType.alert : SystemSoundType.click);
          } catch (_) {
            // Plataformas sin sonidos de sistema: se ignora.
          }
        }
        return;
      }

      // ── Control ──
      case 'control_wait': {
        final secs = (await _numOf(ctx, b, 'SECS')).clamp(0.0, 30.0);
        if (secs > 0) {
          await Future<void>.delayed(Duration(milliseconds: (secs * 1000).round()));
        }
        return;
      }
      case 'control_repeat': {
        final times = (await _numOf(ctx, b, 'TIMES')).round().clamp(0, 100000);
        final body = _listInput(b, 'DO');
        for (var i = 0; i < times; i++) {
          if (!_alive(ctx)) break;
          await _runList(ctx, body);
          if (!_alive(ctx)) break;
          await _nextFrame();
        }
        return;
      }
      case 'control_forever': {
        final body = _listInput(b, 'DO');
        while (_alive(ctx)) {
          await _runList(ctx, body);
          await _nextFrame();
        }
        return;
      }
      case 'control_if':
        if (truthy(await _eval(ctx, b.inputs['COND']))) {
          await _runList(ctx, _listInput(b, 'DO'));
        }
        return;
      case 'control_if_else':
        if (truthy(await _eval(ctx, b.inputs['COND']))) {
          await _runList(ctx, _listInput(b, 'DO'));
        } else {
          await _runList(ctx, _listInput(b, 'ELSE'));
        }
        return;
      case 'control_repeat_until': {
        final body = _listInput(b, 'DO');
        while (_alive(ctx)) {
          final done = truthy(await _eval(ctx, b.inputs['COND']));
          if (done) break;
          await _runList(ctx, body);
          await _nextFrame();
        }
        return;
      }
      case 'control_stop':
        if ((b.fields['OPTION'] ?? 'all') == 'this') {
          ctx.stopThisScript = true;
        } else {
          stop();
        }
        return;

      // ── Variables ──
      case 'data_set_var': {
        final name = b.fields['VAR'] ?? '';
        final value = await _eval(ctx, b.inputs['VALUE']);
        if (name.isNotEmpty) _vars[name] = value;
        return;
      }
      case 'data_change_var': {
        final name = b.fields['VAR'] ?? '';
        if (name.isNotEmpty) {
          final next = asNum(_readVar(name)) + await _numOf(ctx, b, 'VALUE');
          _vars[name] = next;
        }
        return;
      }

      // ── Llamada a bloque personalizado ──
      case 'custom_call': {
        final def = _findCustomBlock(project, b.fields['CUSTOM_ID'] ?? '');
        if (def == null || ctx.depth > 64) return;
        final args = <String, dynamic>{};
        for (var i = 0; i < def.params.length; i++) {
          final key = 'ARG_$i';
          final raw = b.inputs.containsKey(key) ? b.inputs[key] : def.params[i].defaultValue;
          args[def.params[i].name] = await _eval(ctx, raw);
        }
        final previous = ctx.params;
        ctx.params = args;
        try {
          await _runList(ctx, def.body);
        } finally {
          ctx.params = previous;
        }
        return;
      }
    }
    debugPrint('BlockForge runtime: tipo de bloque desconocido "${b.type}"');
  }

  // ───────────────────────── Utilidades internas ─────────────────────────

  double _normDir(double d) {
    var r = d % 360.0;
    if (r < 0) r += 360.0;
    return r;
  }

  void _fence(String actorId, ActorState st, Project project) {
    if (!project.settings.stage.fencing) return;
    final halfW = project.settings.stage.width / 2;
    final halfH = project.settings.stage.height / 2;
    final actor = _actorById(project.mainScene, actorId);
    // Margen para que el sprite completo quede dentro del escenario.
    final rawMargin = actor == null ? 0.0 : actor.size * st.sizeScale * 0.5;
    final margin = math.min(rawMargin, math.min(halfW, halfH) * 0.9);
    st.x = st.x.clamp(-halfW + margin, halfW - margin).toDouble();
    st.y = st.y.clamp(-halfH + margin, halfH - margin).toDouble();
  }

  Actor? _actorById(Scene scene, String id) {
    for (final a in scene.actors) {
      if (a.id == id) return a;
    }
    return null;
  }

  CustomBlockDef? _findCustomBlock(Project project, String id) {
    for (final c in project.customBlocks) {
      if (c.id == id) return c;
    }
    return null;
  }

  dynamic _readVar(String name) {
    if (name.isEmpty) return 0;
    if (_vars.containsKey(name)) return _vars[name];
    _vars[name] = 0;
    return 0;
  }

  bool _isTouching(String aId, String bId) {
    final p = _project;
    if (p == null || aId == bId) return false;
    final scene = p.mainScene;
    final a = _actorById(scene, aId);
    final b = _actorById(scene, bId);
    final sa = _states[aId];
    final sb = _states[bId];
    if (a == null || b == null || sa == null || sb == null) return false;
    if (!sa.visible || !sb.visible) return false;
    final ra = a.size * sa.sizeScale * 0.42;
    final rb = b.size * sb.sizeScale * 0.42;
    final dx = sa.x - sb.x;
    final dy = sa.y - sb.y;
    final rr = ra + rb;
    return dx * dx + dy * dy <= rr * rr;
  }

  bool _isTouchingEdge(String actorId) {
    final p = _project;
    if (p == null) return false;
    final actor = _actorById(p.mainScene, actorId);
    final st = _states[actorId];
    if (actor == null || st == null) return false;
    final halfW = p.settings.stage.width / 2;
    final halfH = p.settings.stage.height / 2;
    final r = actor.size * st.sizeScale * 0.42;
    return st.x.abs() >= halfW - r || st.y.abs() >= halfH - r;
  }

  // ───────────────────────── Imágenes de sprites ─────────────────────────

  void _loadSprites() {
    final p = _project;
    if (p == null) return;
    for (final sprite in p.sprites) {
      if (sprite.pngBase64.isEmpty) continue;
      if (_spriteSources[sprite.id] == sprite.pngBase64) continue;
      _spriteSources[sprite.id] = sprite.pngBase64;
      _failedSprites.remove(sprite.id);
      final token = DateTime.now().microsecondsSinceEpoch ^ sprite.pngBase64.hashCode;
      _spriteRequests[sprite.id] = token;
      final id = sprite.id;
      final source = sprite.pngBase64;
      unawaited(() async {
        try {
          final bytes = base64Decode(source);
          final image = await decodePngBytes(bytes);
          if (!identical(p, _project) || _spriteRequests[id] != token) {
            image.dispose();
            return;
          }
          final old = _images[id];
          _images[id] = image;
          old?.dispose();
          notifyListeners();
        } catch (e) {
          if (identical(p, _project) && _spriteRequests[id] == token) {
            _failedSprites.add(id);
            debugPrint('BlockForge: no se pudo decodificar el sprite "$id": $e');
          }
        }
      }());
    }
  }

  void _disposeImages() {
    for (final img in _images.values) {
      img.dispose();
    }
    _images.clear();
    _spriteSources.clear();
    _spriteRequests.clear();
    _failedSprites.clear();
  }

  @override
  void dispose() {
    _stopInternal(notify: false);
    _disposeImages();
    super.dispose();
  }
}
