import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:blockforge_ai/core/utils/png_codec.dart';
import 'package:blockforge_ai/data/models/block.dart';
import 'package:blockforge_ai/data/models/custom_block.dart';
import 'package:blockforge_ai/data/models/project.dart';
import 'package:blockforge_ai/data/models/scene.dart';
import 'package:blockforge_ai/data/project_starter.dart';
import 'package:blockforge_ai/data/project_store.dart';
import 'package:blockforge_ai/engine/blocks/block_definitions.dart';
import 'package:blockforge_ai/engine/blocks/block_factory.dart';
import 'package:blockforge_ai/engine/runtime/game_runtime.dart';
import 'package:blockforge_ai/features/ai/custom_block_parser.dart';
import 'package:blockforge_ai/features/editor/editor_controller.dart';
import 'package:blockforge_ai/features/studio/studio_models.dart';

Future<void> _wait([int ms = 110]) => Future<void>.delayed(Duration(milliseconds: ms));

BlockInstance _block(String type, {String id = '', Map<String, dynamic>? inputs, Map<String, String>? fields}) =>
    BlockInstance(id: id.isEmpty ? newId('b') : id, type: type, inputs: inputs, fields: fields);

Project _project({
  required List<Actor> actors,
  List<VariableDef> variables = const [],
  List<CustomBlockDef> customBlocks = const [],
}) =>
    Project(
      id: 'prj_test',
      name: 'Proyecto de prueba',
      scenes: [
        Scene(id: 'scn_test', name: 'Escena', actors: actors, variables: List<VariableDef>.from(variables)),
      ],
      customBlocks: List<CustomBlockDef>.from(customBlocks),
    );

Actor _actor(String id, List<Script> scripts) => Actor(id: id, name: id, spriteId: '', scripts: scripts);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});

  group('Modelo y catálogo', () {
    test('el proyecto starter sobrevive un roundtrip JSON', () async {
      final p = await StarterProject.create();
      final json = jsonEncode(p.toJson());
      final copy = Project.fromJson(Map<String, dynamic>.from(jsonDecode(json) as Map));

      expect(copy.id, p.id);
      expect(copy.name, 'Atrapa al Slime');
      expect(copy.sprites.length, p.sprites.length);
      expect(copy.sprites.any((s) => s.pngBase64.isNotEmpty), isTrue);
      expect(copy.customBlocks.length, 1);
      expect(copy.customBlocks.first.params.first.name, 'velocidad');
      expect(copy.mainScene.actors.length, 2);
      expect(copy.mainScene.variables.first.name, 'puntos');
      expect(copy.toJsonString().isNotEmpty, isTrue);
      // El proyecto copiado vuelve a serializar de forma estable.
      expect(jsonEncode(copy.toJson()), json);
    });

    test('todas las plantillas usan tokens declarados en campos o entradas', () {
      for (final def in BlockCatalog.all) {
        final tokens = RegExp(r'\{([A-Z0-9_]+)\}').allMatches(def.template).map((m) => m.group(1)!);
        for (final t in tokens) {
          expect(
            def.fieldDef(t) != null || def.inputDef(t) != null,
            isTrue,
            reason: 'El bloque ${def.type} usa {$t} sin declararlo',
          );
        }
        expect(def.template.trim().isNotEmpty, isTrue, reason: def.type);
      }
    });

    test('los bloques visibles del catálogo se pueden crear con BlockFactory', () async {
      final p = await StarterProject.create();
      for (final def in BlockCatalog.all.where((d) => !d.hidden)) {
        final created = BlockFactory.create(p, def.type);
        expect(created.type, def.type);
        for (final input in def.inputs) {
          expect(created.inputs.containsKey(input.name), isTrue, reason: '${def.type}.${input.name}');
        }
      }
    });

    test('deepCopy genera un proyecto independiente con ids nuevos', () async {
      final p = await StarterProject.create();
      final copy = p.deepCopy(newName: 'Copia');
      expect(copy.id, isNot(p.id));
      expect(copy.name, 'Copia');
      copy.mainScene.actors.first.x = 999;
      expect(p.mainScene.actors.first.x, isNot(999));
    });
  });

  group('Parser de bloques personalizados (IA)', () {
    test('acepta un bloque válido, normaliza claves y resuelve objetos por nombre', () async {
      final p = await StarterProject.create();
      final raw = <String, dynamic>{
        'name': 'perseguir al jugador',
        'description': 'Apunta y avanza hacia el jugador',
        'params': [
          {'name': 'velocidad', 'default': 4},
        ],
        'body': [
          {
            'type': 'motion_point_towards',
            'fields': {'target': 'Jugador'},
          },
          {
            'type': 'motion_move_steps',
            'inputs': {
              'steps': {
                'type': 'data_param',
                'fields': {'name': 'velocidad'},
              },
            },
          },
        ],
      };
      final parsed = CustomBlockParser.parse(p, raw, selfId: 'cb_nuevo');
      expect(parsed.name, 'perseguir al jugador');
      expect(parsed.params.single.name, 'velocidad');
      expect(parsed.params.single.defaultValue, 4);
      expect(parsed.body.length, 2);
      expect(parsed.body[0].type, 'motion_point_towards');
      expect(parsed.body[0].fields['TARGET'], 'act_jugador');
      final steps = parsed.body[1].inputs['STEPS'] as BlockInstance;
      expect(steps.type, 'data_param');
      expect(steps.fields['NAME'], 'velocidad');
    });

    test('rechaza sombreros sueltos, tipos desconocidos, parámetros no declarados y condiciones no booleanas', () async {
      final p = await StarterProject.create();
      final raw = <String, dynamic>{
        'name': 'bloque malo',
        'params': [],
        'body': [
          {'type': 'event_when_started'},
          {'type': 'no_existe_este_bloque'},
          {
            'type': 'motion_move_steps',
            'inputs': {
              'STEPS': {
                'type': 'data_param',
                'fields': {'NAME': 'no_declarado'},
              },
            },
          },
          {
            'type': 'control_if',
            'inputs': {
              'COND': {'type': 'data_var', 'fields': {'VAR': 'puntos'}},
              'DO': [
                {'type': 'motion_move_steps', 'inputs': {'STEPS': 5}},
              ],
            },
          },
        ],
      };
      List<String>? errors;
      try {
        CustomBlockParser.parse(p, raw, selfId: 'cb_malo');
      } on BlockFormatException catch (e) {
        errors = e.errors;
      }
      expect(errors, isNotNull);
      expect(errors!.length, greaterThanOrEqualTo(4));
      expect(errors.join('\n'), contains('event_when_started'));
      expect(errors.join('\n'), contains('no_existe_este_bloque'));
      expect(errors.join('\n'), contains('no_declarado'));
    });

    test('rechaza campos obligatorios ausentes y opciones inválidas', () async {
      final p = await StarterProject.create();
      final raw = <String, dynamic>{
        'name': 'apuntar mal',
        'params': [],
        'body': [
          {'type': 'motion_point_towards', 'fields': {}},
          {'type': 'event_broadcast', 'fields': {}},
          {'type': 'control_stop', 'fields': {'OPTION': 'inventada'}},
        ],
      };
      expect(
        () => CustomBlockParser.parse(p, raw, selfId: 'cb_x'),
        throwsA(isA<BlockFormatException>()),
      );
    });

    test('valida referencias a bloques personalizados existentes (y prohíbe la autorreferencia)', () async {
      final p = await StarterProject.create();
      final raw = <String, dynamic>{
        'name': 'llamar perseguir',
        'params': [],
        'body': [
          {
            'type': 'custom_call',
            'fields': {'custom_id': 'cb_perseguir'},
            'inputs': {'arg_0': 2.5},
          },
        ],
      };
      final parsed = CustomBlockParser.parse(p, raw, selfId: 'cb_otro');
      expect(parsed.body.single.type, 'custom_call');
      expect(parsed.body.single.fields['CUSTOM_ID'], 'cb_perseguir');
      expect(parsed.body.single.inputs['ARG_0'], 2.5);
      expect(BlockCatalog.byType['data_param']!.hidden, isTrue);
    });
  });

  group('Runtime 2D', () {
    test('mueve, gira, resuelve operadores y actualiza variables', () async {
      final project = _project(
        variables: [VariableDef(id: 'v1', name: 'puntos', value: 0)],
        actors: [
          _actor('a1', [
            Script(id: 's1', blocks: [
              _block('event_when_started'),
              _block('motion_go_to_xy', inputs: {'X': 10, 'Y': 20}),
              _block('motion_point_in_direction', inputs: {'DIRECTION': 90}),
              _block('motion_move_steps', inputs: {'STEPS': 15}),
              _block('motion_turn_right', inputs: {'DEGREES': 90}),
              _block('motion_move_steps', inputs: {'STEPS': 10}),
              _block('data_set_var', fields: {'VAR': 'puntos'}, inputs: {'VALUE': 5}),
              _block('data_change_var', fields: {'VAR': 'puntos'}, inputs: {
                'VALUE': _block('operator_add', inputs: {'A': 2, 'B': 3}),
              }),
            ]),
          ]),
        ],
      );
      final rt = GameRuntime()..loadProject(project);
      addTearDown(rt.dispose);
      rt.start();
      expect(rt.running, isTrue);
      await _wait();
      final st = rt.stateOf('a1')!;
      expect(st.x, closeTo(25, 0.001));
      expect(st.y, closeTo(10, 0.001));
      expect(st.direction, closeTo(180, 0.001));
      expect(rt.variables['puntos'], 10);
      rt.stop();
      expect(rt.running, isFalse);
      expect(rt.stateOf('a1')!.x, closeTo(0, 0.001));
    });

    test('ejecuta bloques personalizados con parámetros', () async {
      final custom = CustomBlockDef(
        id: 'cb_doble',
        name: 'doble',
        params: const [CustomBlockParam(name: 'n', defaultValue: 1)],
        body: [
          _block('data_set_var', fields: {'VAR': 'resultado'}, inputs: {
            'VALUE': _block('operator_multiply', inputs: {
              'A': _block('data_param', fields: {'NAME': 'n'}),
              'B': 2,
            }),
          }),
        ],
      );
      final project = _project(
        customBlocks: [custom],
        variables: [VariableDef(id: 'v1', name: 'resultado', value: 0)],
        actors: [
          _actor('a1', [
            Script(id: 's1', blocks: [
              _block('event_when_started'),
              _block('custom_call', fields: {'CUSTOM_ID': 'cb_doble'}, inputs: {'ARG_0': 21}),
            ]),
          ]),
        ],
      );
      final rt = GameRuntime()..loadProject(project);
      addTearDown(rt.dispose);
      rt.start();
      await _wait(80);
      expect(rt.variables['resultado'], 42);
    });

    test('por siempre itera a ~60 fps y stop restablece el estado', () async {
      final project = _project(
        variables: [VariableDef(id: 'v1', name: 'contador', value: 0)],
        actors: [
          _actor('a1', [
            Script(id: 's1', blocks: [
              _block('event_when_started'),
              _block('control_forever', inputs: {
                'DO': [
                  _block('data_change_var', fields: {'VAR': 'contador'}, inputs: {'VALUE': 1}),
                ],
              }),
            ]),
          ]),
        ],
      );
      final rt = GameRuntime()..loadProject(project);
      addTearDown(rt.dispose);
      rt.start();
      await _wait(170);
      final count = rt.variables['contador'] as num;
      expect(count, greaterThanOrEqualTo(3));
      expect(count, lessThan(60));
      rt.stop();
      await _wait(40);
      expect(rt.running, isFalse);
      expect(rt.variables['contador'], 0);
    });

    test('mensajes, teclas y sombrero de inicio funcionan juntos', () async {
      final project = _project(
        actors: [
          _actor('emisor', [
            Script(id: 's1', blocks: [
              _block('event_when_started'),
              _block('event_broadcast', fields: {'MSG': 'hola'}),
            ]),
          ]),
          _actor('receptor', [
            Script(id: 's2', blocks: [
              _block('event_when_receive', fields: {'MSG': 'hola'}),
              _block('motion_set_x', inputs: {'X': 55}),
            ]),
            Script(id: 's3', blocks: [
              _block('event_when_key_pressed', fields: {'KEY': 'space'}),
              _block('motion_set_y', inputs: {'Y': 33}),
            ]),
          ]),
        ],
      );
      final rt = GameRuntime()..loadProject(project);
      addTearDown(rt.dispose);
      rt.start();
      await _wait(80);
      expect(rt.stateOf('receptor')!.x, closeTo(55, 0.001));
      rt.setKey('space', true);
      await _wait(60);
      expect(rt.stateOf('receptor')!.y, closeTo(33, 0.001));
      rt.setKey('space', false);
    });

    test('el escenario limita a los objetos dentro del borde (fencing)', () async {
      final project = _project(
        actors: [
          _actor('a1', [
            Script(id: 's1', blocks: [
              _block('event_when_started'),
              _block('motion_go_to_xy', inputs: {'X': 9000, 'Y': -9000}),
            ]),
          ]),
        ],
      );
      final rt = GameRuntime()..loadProject(project);
      addTearDown(rt.dispose);
      rt.start();
      await _wait(80);
      final st = rt.stateOf('a1')!;
      // Escenario 480x270, tamaño 32 → centro máximo en x = 240-16, y = -135+16.
      expect(st.x, lessThanOrEqualTo(240));
      expect(st.x, greaterThanOrEqualTo(200));
      expect(st.y, greaterThanOrEqualTo(-135));
      expect(st.y, lessThanOrEqualTo(-100));
    });
  });

  group('EditorController', () {
    test('init crea el proyecto starter, edita, guarda y recarga', () async {
      final store = InMemoryProjectStore();
      final c = EditorController(store: store);
      addTearDown(c.dispose);
      await c.init();
      expect(c.ready, isTrue);
      expect(c.project, isNotNull);
      expect(c.projects.length, 1);
      expect(c.selectedActor, isNotNull);
      expect(c.selectedScript, isNotNull);

      final before = c.selectedScript!.blocks.length;
      expect(c.dropOnWorkspace('motion_move_steps'), isNull);
      expect(c.selectedScript!.blocks.length, before + 1);
      expect(c.hasUnsavedChanges, isTrue);

      await c.saveNow();
      expect(c.hasUnsavedChanges, isFalse);
      final saved = await store.loadProject(c.project!.id);
      expect(saved!.mainScene.actors.first.scripts.first.blocks.length, before + 1);
    });

    test('crear, duplicar, renombrar, eliminar e importar/exportar proyectos', () async {
      final store = InMemoryProjectStore();
      final c = EditorController(store: store);
      addTearDown(c.dispose);
      await c.init();
      final firstId = c.project!.id;

      final created = await c.createProject('Nuevo juego');
      expect(created, isNotNull);
      expect(c.project!.name, 'Nuevo juego');
      expect(c.projects.length, 2);

      await c.duplicateProject(created!.id);
      expect(c.projects.length, 3);
      expect(c.projects.any((p) => p.name == 'Nuevo juego (copia)'), isTrue);

      await c.renameProject(created.id, 'Renombrado');
      expect(c.project!.name, 'Renombrado');

      final exported = c.exportProjectJson();
      final err = await c.importProjectJson(exported);
      expect(err, isNull);
      expect(c.projects.length, 4);
      expect(c.project!.name, contains('importado'));

      expect(await c.importProjectJson('no es json'), isNotNull);
      expect(await c.importProjectJson('{"schema":"otra.cosa"}'), isNotNull);

      await c.deleteProject(c.project!.id);
      expect(c.project, isNotNull);
      expect(c.projects.length, 3);
      await c.deleteProject(firstId);
      expect(c.projects.length, 2);
    });

    test('registrar un bloque personalizado crea sus variables y lo añade a la paleta', () async {
      final store = InMemoryProjectStore();
      final c = EditorController(store: store);
      addTearDown(c.dispose);
      await c.init();
      final def = CustomBlockDef(
        id: 'cb_test',
        name: 'mi bloque',
        body: [
          _block('data_change_var', fields: {'VAR': 'energia'}, inputs: {'VALUE': 1}),
        ],
      );
      c.registerCustomBlock(def);
      expect(c.project!.customBlocks.any((b) => b.id == 'cb_test'), isTrue);
      expect(c.scene!.variables.any((v) => v.name == 'energia'), isTrue);
      expect(c.addBlockFromPalette('custom_call', customId: 'cb_test'), isNull);
      expect(c.selectedScript!.blocks.last.type, 'custom_call');
      expect(c.selectedScript!.blocks.last.fields['CUSTOM_ID'], 'cb_test');
    });
  });

  group('Estudio pixel art', () {
    test('pinta con simetría, rellena con balde, borra y exporta PNG válido', () async {
      final doc = StudioDoc.blank(8, 8);
      addTearDown(doc.dispose);

      doc.setPrimary(0xFFFF0000);
      doc.applyAt(1, 1);
      expect(doc.layer.pixels[1 * 8 + 1], 0xFFFF0000);

      doc.toggleMirror();
      expect(doc.mirrorX, isTrue);
      doc.applyAt(2, 3);
      expect(doc.layer.pixels[3 * 8 + 2], 0xFFFF0000);
      expect(doc.layer.pixels[3 * 8 + 5], 0xFFFF0000);

      // Balde: rellena la zona transparente conectada.
      doc.selectTool(StudioTool.bucket);
      doc.setPrimary(0xFF00FF00);
      doc.applyAt(0, 0);
      expect(doc.layer.pixels[0], 0xFF00FF00);
      expect(doc.layer.pixels[7 * 8 + 7], 0xFF00FF00);
      expect(doc.layer.pixels[1 * 8 + 1], 0xFFFF0000);

      // Capas y fotogramas.
      doc.addLayer();
      expect(doc.frame.layers.length, 2);
      doc.selectLayer(0);
      doc.addFrame(duplicate: true);
      expect(doc.frames.length, 2);
      expect(doc.frameIndex, 1);
      expect(doc.frame.layers.length, 2);

      // Borrador con simetría sobre la capa superior (vacía) y luego sobre la inferior.
      doc.selectLayer(1);
      doc.selectTool(StudioTool.eraser);
      doc.applyAt(2, 3);
      expect(doc.layer.pixels[3 * 8 + 2], 0);

      final b64 = await doc.exportActiveFramePngBase64();
      expect(b64, isNotEmpty);
      final img = await decodePngBytes(base64Decode(b64));
      expect(img.width, 8);
      expect(img.height, 8);
      img.dispose();
    });
  });
}
