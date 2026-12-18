/*
 * BlockForge Player — intérprete del proyecto BlockForge en JavaScript puro
 * (Canvas 2D). Replica la semántica de lib/engine/runtime/game_runtime.dart:
 * coordenadas con origen en el centro, x a la derecha, y hacia ARRIBA,
 * dirección 0 = arriba / 90 = derecha / 180 = abajo, hilos async con un
 * "fotograma lógico" por requestAnimationFrame (~60 fps).
 */
(function () {
  'use strict';

  // ───────────────────────── Utilidades de valores ─────────────────────────

  function asNum(v) {
    if (typeof v === 'number') return v;
    if (typeof v === 'boolean') return v ? 1 : 0;
    if (typeof v === 'string') {
      var t = v.trim().replace(',', '.');
      if (!t) return 0;
      var n = parseFloat(t);
      return Number.isFinite(n) ? n : 0;
    }
    return 0;
  }

  function tryNum(v) {
    if (typeof v === 'number') return v;
    if (typeof v === 'string') {
      var t = v.trim().replace(',', '.');
      if (!t) return null;
      var n = Number(t);
      return Number.isFinite(n) ? n : null;
    }
    return null;
  }

  function truthy(v) {
    if (v === null || v === undefined) return false;
    if (typeof v === 'boolean') return v;
    if (typeof v === 'number') return v !== 0;
    if (typeof v === 'string') {
      var t = v.trim().toLowerCase();
      return !(t === '' || t === 'false' || t === '0' || t === 'no');
    }
    return true;
  }

  function valueToText(v) {
    if (v === null || v === undefined) return '';
    if (typeof v === 'number') {
      if (Number.isFinite(v) && v === Math.round(v)) return String(Math.round(v));
      return String(v);
    }
    if (typeof v === 'boolean') return v ? 'true' : 'false';
    return String(v);
  }

  function looseEquals(a, b) {
    if (typeof a === 'number' && typeof b === 'number') return a === b;
    if ((a === null || a === undefined) && (b === null || b === undefined)) return true;
    var an = tryNum(a);
    var bn = tryNum(b);
    if (an !== null && bn !== null) return an === bn;
    return valueToText(a) === valueToText(b);
  }

  function clamp(v, lo, hi) {
    return v < lo ? lo : (v > hi ? hi : v);
  }

  // ───────────────────────── Estado global ─────────────────────────

  var project = null;
  var scene = null;
  var stage = { width: 480, height: 270, background: '#0B1220', fencing: true };

  var states = {};
  var vars = {};
  var pressedKeys = new Set();
  var pointer = { x: 0, y: 0, down: false };
  var images = {};

  var running = false;
  var generation = 0;
  var threads = 0;
  var stopwatchStart = 0;
  var elapsed = 0;
  var rafId = 0;
  var frameResolvers = [];

  var canvas = null;
  var ctx = null;
  var msgEl = null;

  // ───────────────────────── Carga del proyecto ─────────────────────────

  function loadProjectData() {
    if (window.__BLOCKFORGE_PROJECT__) {
      return Promise.resolve(window.__BLOCKFORGE_PROJECT__);
    }
    return fetch('project.json', { cache: 'no-store' }).then(function (r) {
      if (!r.ok) throw new Error('No se pudo cargar project.json (' + r.status + ')');
      return r.json();
    });
  }

  function setup(p) {
    project = p;
    scene = project.scenes && project.scenes.length ? project.scenes[0] : { actors: [], variables: [] };
    scene.actors = scene.actors || [];
    scene.variables = scene.variables || [];
    project.customBlocks = project.customBlocks || [];
    project.sprites = project.sprites || [];
    var s = (project.settings && project.settings.stage) || {};
    stage = {
      width: Number(s.width) || 480,
      height: Number(s.height) || 270,
      background: s.background || '#0B1220',
      fencing: s.fencing !== false
    };
    if (canvas) {
      canvas.width = Math.round(stage.width);
      canvas.height = Math.round(stage.height);
    }
    loadSprites();
    resetState();
    start();
  }

  function loadSprites() {
    for (var i = 0; i < project.sprites.length; i++) {
      (function (sprite) {
        if (!sprite || !sprite.pngBase64) return;
        var img = new Image();
        img.onload = function () {
          images[sprite.id] = img;
          if (!running) draw();
        };
        img.onerror = function () { /* sprite inválido: se dibuja un marcador */ };
        img.src = 'data:image/png;base64,' + sprite.pngBase64;
      })(project.sprites[i]);
    }
  }

  function resetState() {
    states = {};
    for (var i = 0; i < scene.actors.length; i++) {
      var a = scene.actors[i];
      states[a.id] = {
        x: Number(a.x) || 0,
        y: Number(a.y) || 0,
        direction: a.direction === undefined ? 90 : Number(a.direction),
        sizeScale: 1,
        visible: a.visible !== false,
        sayText: null,
        sayUntil: 0
      };
    }
    vars = {};
    for (var j = 0; j < scene.variables.length; j++) {
      vars[scene.variables[j].name] = scene.variables[j].value === undefined ? 0 : scene.variables[j].value;
    }
  }

  // ───────────────────────── Control de ejecución ─────────────────────────

  function start() {
    if (running || !project) return;
    generation++;
    var gen = generation;
    running = true;
    threads = 0;
    frameResolvers = [];
    resetState();
    pressedKeys.clear();
    pointer.down = false;
    elapsed = 0;
    stopwatchStart = performance.now();
    hideMessage();
    if (rafId) cancelAnimationFrame(rafId);
    rafId = requestAnimationFrame(tick);
    for (var i = 0; i < scene.actors.length; i++) {
      var actor = scene.actors[i];
      for (var j = 0; j < (actor.scripts || []).length; j++) {
        var blocks = actor.scripts[j].blocks || [];
        if (blocks.length && blocks[0].type === 'event_when_started') {
          spawn(gen, actor.id, blocks);
        }
      }
    }
  }

  function stop() {
    if (!running) {
      resetState();
      draw();
      return;
    }
    generation++;
    running = false;
    threads = 0;
    if (rafId) {
      cancelAnimationFrame(rafId);
      rafId = 0;
    }
    var resolvers = frameResolvers;
    frameResolvers = [];
    for (var i = 0; i < resolvers.length; i++) resolvers[i]();
    pressedKeys.clear();
    pointer.down = false;
    resetState();
    draw();
  }

  function tick() {
    if (!running) return;
    elapsed = (performance.now() - stopwatchStart) / 1000;
    var resolvers = frameResolvers;
    frameResolvers = [];
    for (var i = 0; i < resolvers.length; i++) resolvers[i]();
    draw();
    rafId = requestAnimationFrame(tick);
  }

  function nextFrame() {
    if (!running) return Promise.resolve();
    return new Promise(function (resolve) { frameResolvers.push(resolve); });
  }

  function spawn(gen, actorId, blocks, params) {
    var c = { gen: gen, actorId: actorId, params: params || null, stopThisScript: false, depth: 0 };
    threads++;
    runList(c, blocks).catch(function (e) {
      console.error('BlockForge player:', e);
    }).finally(function () {
      if (gen === generation) threads = Math.max(0, threads - 1);
    });
  }

  function alive(c) {
    return running && c.gen === generation && !c.stopThisScript;
  }

  // ───────────────────────── Búsquedas ─────────────────────────

  function actorById(id) {
    for (var i = 0; i < scene.actors.length; i++) {
      if (scene.actors[i].id === id) return scene.actors[i];
    }
    return null;
  }

  function findCustomBlock(id) {
    for (var i = 0; i < project.customBlocks.length; i++) {
      if (project.customBlocks[i].id === id) return project.customBlocks[i];
    }
    return null;
  }

  function readVar(name) {
    if (!name) return 0;
    if (Object.prototype.hasOwnProperty.call(vars, name)) return vars[name];
    vars[name] = 0;
    return 0;
  }

  function listInput(block, key) {
    var v = block.inputs ? block.inputs[key] : null;
    return Array.isArray(v) ? v.filter(function (x) { return x && typeof x === 'object' && x.type; }) : [];
  }

  // ───────────────────────── Evaluación ─────────────────────────

  function evalValue(c, value) {
    if (value && typeof value === 'object' && value.type) return evalReporter(c, value);
    return Promise.resolve(value);
  }

  function numOf(c, block, key) {
    var inputs = block.inputs || {};
    return evalValue(c, inputs[key]).then(asNum);
  }

  function binNum(c, block, op) {
    return numOf(c, block, 'A').then(function (a) {
      return numOf(c, block, 'B').then(function (b) { return op(a, b); });
    });
  }

  function randomValue(from, to) {
    var lo = Math.min(from, to);
    var hi = Math.max(from, to);
    var bothInt = lo === Math.round(lo) && hi === Math.round(hi);
    if (bothInt) {
      var span = Math.round(hi - lo);
      return Math.round(lo) + Math.floor(Math.random() * (span + 1));
    }
    return lo + Math.random() * (hi - lo);
  }

  function evalReporter(c, b) {
    var f = b.fields || {};
    var inputs = b.inputs || {};
    switch (b.type) {
      case 'data_param':
        return Promise.resolve(c.params && c.params[f.NAME] !== undefined ? c.params[f.NAME] : 0);
      case 'data_var':
        return Promise.resolve(readVar(f.VAR || ''));
      case 'operator_add':
        return binNum(c, b, function (a, x) { return a + x; });
      case 'operator_subtract':
        return binNum(c, b, function (a, x) { return a - x; });
      case 'operator_multiply':
        return binNum(c, b, function (a, x) { return a * x; });
      case 'operator_divide':
        return binNum(c, b, function (a, x) { return x === 0 ? 0 : a / x; });
      case 'operator_random':
        return Promise.all([numOf(c, b, 'FROM'), numOf(c, b, 'TO')]).then(function (v) {
          return randomValue(v[0], v[1]);
        });
      case 'operator_gt':
        return binNum(c, b, function (a, x) { return a > x ? 1 : 0; }).then(function (v) { return v === 1; });
      case 'operator_lt':
        return binNum(c, b, function (a, x) { return a < x ? 1 : 0; }).then(function (v) { return v === 1; });
      case 'operator_equals':
        return Promise.all([evalValue(c, inputs.A), evalValue(c, inputs.B)]).then(function (v) {
          return looseEquals(v[0], v[1]);
        });
      case 'operator_and':
        return evalValue(c, inputs.A).then(function (a) {
          if (!truthy(a)) return false;
          return evalValue(c, inputs.B).then(truthy);
        });
      case 'operator_or':
        return evalValue(c, inputs.A).then(function (a) {
          if (truthy(a)) return true;
          return evalValue(c, inputs.B).then(truthy);
        });
      case 'operator_not':
        return evalValue(c, inputs.A).then(function (a) { return !truthy(a); });
      case 'operator_join':
        return Promise.all([evalValue(c, inputs.A), evalValue(c, inputs.B)]).then(function (v) {
          return valueToText(v[0]) + valueToText(v[1]);
        });
      case 'sensing_key_pressed':
        return Promise.resolve(pressedKeys.has((f.KEY || '').toLowerCase()));
      case 'sensing_mouse_x':
        return Promise.resolve(pointer.x);
      case 'sensing_mouse_y':
        return Promise.resolve(pointer.y);
      case 'sensing_mouse_down':
        return Promise.resolve(pointer.down);
      case 'sensing_touching_actor':
        return Promise.resolve(isTouching(c.actorId, f.TARGET || ''));
      case 'sensing_touching_edge':
        return Promise.resolve(isTouchingEdge(c.actorId));
      case 'sensing_timer':
        return Promise.resolve(elapsed);
      default:
        return Promise.resolve(0);
    }
  }

  function normDir(d) {
    var r = d % 360;
    if (r < 0) r += 360;
    return r;
  }

  function fence(actorId, st) {
    if (!stage.fencing) return;
    var halfW = stage.width / 2;
    var halfH = stage.height / 2;
    var actor = actorById(actorId);
    var rawMargin = actor ? (Number(actor.size) || 32) * st.sizeScale * 0.5 : 0;
    var margin = Math.min(rawMargin, Math.min(halfW, halfH) * 0.9);
    st.x = clamp(st.x, -halfW + margin, halfW - margin);
    st.y = clamp(st.y, -halfH + margin, halfH - margin);
  }

  function isTouching(aId, bId) {
    if (!aId || !bId || aId === bId) return false;
    var a = actorById(aId);
    var b = actorById(bId);
    var sa = states[aId];
    var sb = states[bId];
    if (!a || !b || !sa || !sb) return false;
    if (!sa.visible || !sb.visible) return false;
    var ra = (Number(a.size) || 32) * sa.sizeScale * 0.42;
    var rb = (Number(b.size) || 32) * sb.sizeScale * 0.42;
    var dx = sa.x - sb.x;
    var dy = sa.y - sb.y;
    var rr = ra + rb;
    return dx * dx + dy * dy <= rr * rr;
  }

  function isTouchingEdge(actorId) {
    var a = actorById(actorId);
    var st = states[actorId];
    if (!a || !st) return false;
    var halfW = stage.width / 2;
    var halfH = stage.height / 2;
    var r = (Number(a.size) || 32) * st.sizeScale * 0.42;
    return Math.abs(st.x) >= halfW - r || Math.abs(st.y) >= halfH - r;
  }

  // ───────────────────────── Ejecución de bloques ─────────────────────────

  function runList(c, blocks) {
    if (!blocks || !blocks.length || c.depth > 200) return Promise.resolve();
    c.depth++;
    var chain = Promise.resolve();
    blocks.forEach(function (block) {
      chain = chain.then(function () {
        if (!alive(c)) return null;
        return exec(c, block);
      });
    });
    return chain.then(function () { c.depth--; }, function (e) { c.depth--; throw e; });
  }

  function exec(c, b) {
    var st = states[c.actorId];
    if (!st) return Promise.resolve();
    var f = b.fields || {};
    var inputs = b.inputs || {};

    switch (b.type) {
      // ── Eventos ──
      case 'event_when_started':
      case 'event_when_key_pressed':
      case 'event_when_clicked':
      case 'event_when_receive':
        return Promise.resolve();
      case 'event_broadcast':
        broadcast(f.MSG || '', c.gen);
        return Promise.resolve();

      // ── Movimiento ──
      case 'motion_move_steps':
        return numOf(c, b, 'STEPS').then(function (steps) {
          var rad = st.direction * Math.PI / 180;
          st.x += Math.sin(rad) * steps;
          st.y += Math.cos(rad) * steps;
          fence(c.actorId, st);
        });
      case 'motion_turn_right':
        return numOf(c, b, 'DEGREES').then(function (d) { st.direction = normDir(st.direction + d); });
      case 'motion_turn_left':
        return numOf(c, b, 'DEGREES').then(function (d) { st.direction = normDir(st.direction - d); });
      case 'motion_point_in_direction':
        return numOf(c, b, 'DIRECTION').then(function (d) { st.direction = normDir(d); });
      case 'motion_point_towards':
        var target = actorById(f.TARGET || '');
        var ts = target ? states[target.id] : null;
        if (target && ts && target.id !== c.actorId) {
          var dx = ts.x - st.x;
          var dy = ts.y - st.y;
          if (dx !== 0 || dy !== 0) st.direction = normDir(Math.atan2(dx, dy) * 180 / Math.PI);
        }
        return Promise.resolve();
      case 'motion_go_to_xy':
        return Promise.all([numOf(c, b, 'X'), numOf(c, b, 'Y')]).then(function (v) {
          st.x = v[0];
          st.y = v[1];
          fence(c.actorId, st);
        });
      case 'motion_change_x':
        return numOf(c, b, 'DX').then(function (d) { st.x += d; fence(c.actorId, st); });
      case 'motion_change_y':
        return numOf(c, b, 'DY').then(function (d) { st.y += d; fence(c.actorId, st); });
      case 'motion_set_x':
        return numOf(c, b, 'X').then(function (x) { st.x = x; fence(c.actorId, st); });
      case 'motion_set_y':
        return numOf(c, b, 'Y').then(function (y) { st.y = y; fence(c.actorId, st); });

      // ── Apariencia ──
      case 'looks_say':
        return Promise.all([evalValue(c, inputs.TEXT), numOf(c, b, 'SECS')]).then(function (v) {
          var secs = clamp(v[1], 0.1, 600);
          st.sayText = valueToText(v[0]);
          st.sayUntil = performance.now() + secs * 1000;
        });
      case 'looks_show':
        st.visible = true;
        return Promise.resolve();
      case 'looks_hide':
        st.visible = false;
        return Promise.resolve();
      case 'looks_set_size':
        return numOf(c, b, 'PERCENT').then(function (p) { st.sizeScale = clamp(p / 100, 0.05, 10); });
      case 'looks_change_size':
        return numOf(c, b, 'PERCENT').then(function (p) { st.sizeScale = clamp(st.sizeScale + p / 100, 0.05, 10); });

      // ── Sonido (sin audio en el reproductor web; se ignora) ──
      case 'sound_play':
        return Promise.resolve();

      // ── Control ──
      case 'control_wait':
        return numOf(c, b, 'SECS').then(function (secs) {
          secs = clamp(secs, 0, 30);
          if (secs <= 0) return null;
          return new Promise(function (resolve) { setTimeout(resolve, Math.round(secs * 1000)); });
        });
      case 'control_repeat':
        return numOf(c, b, 'TIMES').then(function (times) {
          times = clamp(Math.round(times), 0, 100000);
          var body = listInput(b, 'DO');
          var i = 0;
          function step() {
            if (i >= times || !alive(c)) return Promise.resolve();
            i++;
            return runList(c, body).then(function () {
              if (!alive(c)) return null;
              return nextFrame().then(step);
            });
          }
          return step();
        });
      case 'control_forever':
        var foreverBody = listInput(b, 'DO');
        function loop() {
          if (!alive(c)) return Promise.resolve();
          return runList(c, foreverBody).then(function () {
            if (!alive(c)) return null;
            return nextFrame().then(loop);
          });
        }
        return loop();
      case 'control_if':
        return evalValue(c, inputs.COND).then(function (cond) {
          if (truthy(cond)) return runList(c, listInput(b, 'DO'));
          return null;
        });
      case 'control_if_else':
        return evalValue(c, inputs.COND).then(function (cond) {
          return runList(c, truthy(cond) ? listInput(b, 'DO') : listInput(b, 'ELSE'));
        });
      case 'control_repeat_until':
        var untilBody = listInput(b, 'DO');
        function untilLoop() {
          if (!alive(c)) return Promise.resolve();
          return evalValue(c, inputs.COND).then(function (cond) {
            if (truthy(cond)) return null;
            return runList(c, untilBody).then(function () {
              if (!alive(c)) return null;
              return nextFrame().then(untilLoop);
            });
          });
        }
        return untilLoop();
      case 'control_stop':
        if ((f.OPTION || 'all') === 'this') c.stopThisScript = true;
        else stop();
        return Promise.resolve();

      // ── Variables ──
      case 'data_set_var':
        return evalValue(c, inputs.VALUE).then(function (value) {
          if (f.VAR) vars[f.VAR] = value;
        });
      case 'data_change_var':
        return numOf(c, b, 'VALUE').then(function (delta) {
          if (f.VAR) vars[f.VAR] = asNum(readVar(f.VAR)) + delta;
        });

      // ── Bloque personalizado ──
      case 'custom_call':
        var def = findCustomBlock(f.CUSTOM_ID || '');
        if (!def || c.depth > 64) return Promise.resolve();
        var params = def.params || [];
        var chain = Promise.resolve();
        var args = {};
        params.forEach(function (p, i) {
          chain = chain.then(function () {
            var key = 'ARG_' + i;
            var raw = Object.prototype.hasOwnProperty.call(inputs, key) ? inputs[key] : p.defaultValue;
            return evalValue(c, raw).then(function (v) { args[p.name] = v === undefined ? 0 : v; });
          });
        });
        return chain.then(function () {
          var previous = c.params;
          c.params = args;
          return runList(c, def.body || []).finally(function () { c.params = previous; });
        });

      default:
        console.warn('BlockForge player: bloque desconocido', b.type);
        return Promise.resolve();
    }
  }

  // ───────────────────────── Eventos externos ─────────────────────────

  function broadcast(message, gen) {
    if (!running || gen !== generation) return;
    for (var i = 0; i < scene.actors.length; i++) {
      var actor = scene.actors[i];
      var scripts = actor.scripts || [];
      for (var j = 0; j < scripts.length; j++) {
        var blocks = scripts[j].blocks || [];
        if (blocks.length && blocks[0].type === 'event_when_receive' && (blocks[0].fields || {}).MSG === message) {
          spawn(gen, actor.id, blocks);
        }
      }
    }
  }

  function handleClick(worldX, worldY) {
    if (!running) return;
    var gen = generation;
    for (var i = 0; i < scene.actors.length; i++) {
      var actor = scene.actors[i];
      var st = states[actor.id];
      if (!st || !st.visible) continue;
      var radius = (Number(actor.size) || 32) * st.sizeScale * 0.5;
      var dx = st.x - worldX;
      var dy = st.y - worldY;
      if (dx * dx + dy * dy > radius * radius) continue;
      var scripts = actor.scripts || [];
      for (var j = 0; j < scripts.length; j++) {
        var blocks = scripts[j].blocks || [];
        if (blocks.length && blocks[0].type === 'event_when_clicked') {
          spawn(gen, actor.id, blocks);
        }
      }
    }
  }

  function fireKeyHats(key) {
    if (!running) return;
    var gen = generation;
    for (var i = 0; i < scene.actors.length; i++) {
      var actor = scene.actors[i];
      var scripts = actor.scripts || [];
      for (var j = 0; j < scripts.length; j++) {
        var blocks = scripts[j].blocks || [];
        if (!blocks.length) continue;
        var hat = blocks[0];
        if (hat.type === 'event_when_key_pressed' && String((hat.fields || {}).KEY || '').toLowerCase() === key) {
          spawn(gen, actor.id, blocks);
        }
      }
    }
  }

  function setKey(key, down) {
    if (down) {
      var isNew = !pressedKeys.has(key);
      pressedKeys.add(key);
      if (isNew) fireKeyHats(key);
    } else {
      pressedKeys.delete(key);
    }
  }

  // ───────────────────────── Entrada (teclado / táctil / ratón) ─────────────────────────

  function keyNameFor(e) {
    switch (e.key) {
      case 'ArrowUp': return 'up';
      case 'ArrowDown': return 'down';
      case 'ArrowLeft': return 'left';
      case 'ArrowRight': return 'right';
      case ' ': case 'Spacebar': return 'space';
      case 'Enter': return 'enter';
    }
    var k = (e.key || '').toLowerCase();
    if (k === 'w' || k === 'a' || k === 's' || k === 'd') return k;
    return null;
  }

  function bindInput() {
    window.addEventListener('keydown', function (e) {
      var name = keyNameFor(e);
      if (!name) return;
      if (running) e.preventDefault();
      setKey(name, true);
    });
    window.addEventListener('keyup', function (e) {
      var name = keyNameFor(e);
      if (name) setKey(name, false);
    });
    window.addEventListener('blur', function () {
      pressedKeys.forEach(function (k) { pressedKeys.delete(k); });
      pointer.down = false;
    });

    function toWorld(clientX, clientY) {
      var rect = canvas.getBoundingClientRect();
      if (!rect.width || !rect.height) return { x: 0, y: 0 };
      return {
        x: (clientX - rect.left) / rect.width * stage.width - stage.width / 2,
        y: stage.height / 2 - (clientY - rect.top) / rect.height * stage.height
      };
    }

    canvas.addEventListener('pointerdown', function (e) {
      e.preventDefault();
      try { canvas.setPointerCapture(e.pointerId); } catch (err) { /* opcional */ }
      var w = toWorld(e.clientX, e.clientY);
      pointer.x = w.x;
      pointer.y = w.y;
      var wasDown = pointer.down;
      pointer.down = true;
      if (!wasDown) handleClick(w.x, w.y);
    });
    canvas.addEventListener('pointermove', function (e) {
      var w = toWorld(e.clientX, e.clientY);
      pointer.x = w.x;
      pointer.y = w.y;
    });
    function release(e) {
      pointer.down = false;
      if (e && e.clientX !== undefined) {
        var w = toWorld(e.clientX, e.clientY);
        pointer.x = w.x;
        pointer.y = w.y;
      }
    }
    canvas.addEventListener('pointerup', release);
    canvas.addEventListener('pointercancel', release);
    window.addEventListener('contextmenu', function (e) { e.preventDefault(); });
  }

  // ───────────────────────── Render (Canvas 2D) ─────────────────────────

  function fitCanvas() {
    if (!canvas) return;
    var vw = window.innerWidth;
    var vh = window.innerHeight;
    var scale = Math.min(vw / stage.width, vh / stage.height);
    canvas.style.width = Math.max(1, Math.floor(stage.width * scale)) + 'px';
    canvas.style.height = Math.max(1, Math.floor(stage.height * scale)) + 'px';
  }

  function roundRectPath(c, x, y, w, h, r) {
    var rr = Math.min(r, w / 2, h / 2);
    c.beginPath();
    c.moveTo(x + rr, y);
    c.lineTo(x + w - rr, y);
    c.quadraticCurveTo(x + w, y, x + w, y + rr);
    c.lineTo(x + w, y + h - rr);
    c.quadraticCurveTo(x + w, y + h, x + w - rr, y + h);
    c.lineTo(x + rr, y + h);
    c.quadraticCurveTo(x, y + h, x, y + h - rr);
    c.lineTo(x, y + rr);
    c.quadraticCurveTo(x, y, x + rr, y);
    c.closePath();
  }

  function draw() {
    if (!ctx) return;
    fitCanvas();
    var w = stage.width;
    var h = stage.height;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.imageSmoothingEnabled = false;
    ctx.fillStyle = stage.background || '#0B1220';
    ctx.fillRect(0, 0, w, h);

    if (!scene) return;
    var actors = scene.actors.slice().sort(function (a, b) { return (a.layer || 0) - (b.layer || 0); });
    var now = performance.now();

    for (var i = 0; i < actors.length; i++) {
      var actor = actors[i];
      var st = states[actor.id];
      if (!st || !st.visible) continue;
      var cx = w / 2 + st.x;
      var cy = h / 2 - st.y;
      var size = (Number(actor.size) || 32) * st.sizeScale;
      var img = images[actor.spriteId];
      if (img && img.complete) {
        ctx.save();
        ctx.translate(cx, cy);
        ctx.rotate((st.direction - 90) * Math.PI / 180);
        ctx.drawImage(img, -size / 2, -size / 2, size, size);
        ctx.restore();
      } else {
        var colors = ['#4C97FF', '#9966FF', '#FF8C1A', '#59C059', '#CF63CF', '#FFAB19', '#5CB1D6'];
        var color = colors[Math.abs(hashCode(actor.id)) % colors.length];
        ctx.fillStyle = color;
        roundRectPath(ctx, cx - size / 2, cy - size / 2, size, size, Math.max(2, size * 0.18));
        ctx.fill();
        var label = (actor.name || '?').trim().charAt(0).toUpperCase() || '?';
        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 ' + Math.max(8, Math.round(size * 0.42)) + 'px system-ui, sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText(label, cx, cy + 1);
      }

      if (st.sayText !== null && st.sayText !== undefined && now < st.sayUntil) {
        drawBubble(ctx, w, h, cx, cy, size, st.sayText);
      }
    }
  }

  function hashCode(s) {
    var h = 0;
    s = String(s || '');
    for (var i = 0; i < s.length; i++) {
      h = ((h << 5) - h + s.charCodeAt(i)) | 0;
    }
    return h;
  }

  function wrapText(text, maxWidth, font) {
    ctx.font = font;
    var words = String(text).split(/\s+/).filter(Boolean);
    var lines = [];
    var line = '';
    for (var i = 0; i < words.length; i++) {
      var test = line ? line + ' ' + words[i] : words[i];
      if (ctx.measureText(test).width > maxWidth && line) {
        lines.push(line);
        line = words[i];
        if (lines.length >= 3) break;
      } else {
        line = test;
      }
    }
    if (lines.length < 3 && line) lines.push(line);
    // Recorta la última línea si es demasiado larga.
    if (lines.length === 3) {
      var last = lines[2];
      while (last.length > 1 && ctx.measureText(last + '…').width > maxWidth) last = last.slice(0, -1);
      if (last !== lines[2]) lines[2] = last + '…';
    }
    return lines;
  }

  function drawBubble(c, w, h, cx, cy, size, text) {
    var font = '700 11px system-ui, sans-serif';
    var maxTextW = Math.max(60, w * 0.42 - 16);
    var lines = wrapText(text, maxTextW, font);
    c.font = font;
    var lineH = 13;
    var textW = 0;
    for (var i = 0; i < lines.length; i++) textW = Math.max(textW, c.measureText(lines[i]).width);
    var bw = textW + 16;
    var bh = lines.length * lineH + 10;
    var left = cx + size * 0.25;
    var top = cy - size / 2 - bh - 6;
    if (left + bw > w - 4) left = w - bw - 4;
    if (left < 4) left = 4;
    if (top < 4) top = cy + size / 2 + 6;
    if (top + bh > h - 4) top = h - bh - 4;
    roundRectPath(c, left, top, bw, bh, 8);
    c.fillStyle = 'rgba(255,255,255,0.95)';
    c.fill();
    c.lineWidth = 1;
    c.strokeStyle = '#0F172A';
    c.stroke();
    c.fillStyle = '#0F172A';
    c.textAlign = 'left';
    c.textBaseline = 'top';
    for (var j = 0; j < lines.length; j++) {
      c.fillText(lines[j], left + 8, top + 5 + j * lineH);
    }
  }

  // ───────────────────────── Mensajes y arranque ─────────────────────────

  function showMessage(text) {
    if (!msgEl) return;
    msgEl.textContent = text;
    msgEl.style.display = 'block';
  }

  function hideMessage() {
    if (!msgEl) return;
    msgEl.style.display = 'none';
  }

  function boot() {
    canvas = document.getElementById('stage');
    ctx = canvas.getContext('2d');
    msgEl = document.getElementById('msg');
    bindInput();
    window.addEventListener('resize', function () {
      if (!running) draw();
    });
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) {
        pressedKeys.clear();
        pointer.down = false;
      }
    });

    // API mínima para depuración / incrustar en iframes.
    window.BlockForgePlayer = {
      start: start,
      stop: stop,
      isRunning: function () { return running; },
      getVars: function () { return Object.assign({}, vars); }
    };

    loadProjectData().then(function (p) {
      if (!p || typeof p !== 'object' || !Array.isArray(p.scenes)) {
        throw new Error('El proyecto no tiene un formato válido de BlockForge.');
      }
      setup(p);
    }).catch(function (e) {
      console.error(e);
      showMessage('No se pudo iniciar el juego: ' + (e && e.message ? e.message : e));
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
})();
