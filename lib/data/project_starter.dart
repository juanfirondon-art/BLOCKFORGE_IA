import '../core/utils/pixel_art.dart';
import '../engine/blocks/block_factory.dart';
import 'models/block.dart';
import 'models/custom_block.dart';
import 'models/project.dart';
import 'models/scene.dart';

/// Proyecto de ejemplo "Atrapa al Slime": incluye sprites pixel art generados
/// por código, un bloque personalizado y scripts reales que demuestran el motor.
///
/// Controles: flechas (o WASD) para mover al caballero. Cada vez que toca al
/// slime suma 1 punto y el slime salta a otra posición.
class StarterProject {
  static const String playerActorId = 'act_jugador';
  static const String slimeActorId = 'act_slime';
  static const String heroSpriteId = 'spr_hero';
  static const String slimeSpriteId = 'spr_slime';
  static const String chaseBlockId = 'cb_perseguir';
  static const String scoreVar = 'puntos';

  static const List<String> _heroRows = [
    '....BBBB....',
    '...BBBBBB...',
    '..BBLLLLBB..',
    '..BLLLLLLB..',
    '..BSSSSSSB..',
    '..BSKSSKSB..',
    '..BSSSSSSB..',
    '..BBBBBBBB..',
    '.BBYBBBBYBB.',
    '.BBBBBBBBBB.',
    '..BB....BB..',
    '..KK....KK..',
  ];

  static const Map<String, int> _heroPalette = {
    'B': 0xFF3B82F6,
    'L': 0xFF93C5FD,
    'S': 0xFFFCD9B6,
    'K': 0xFF0F172A,
    'Y': 0xFFFDE047,
  };

  static const List<String> _slimeRows = [
    '....GGGG....',
    '..GGGGGGGG..',
    '.GGLLGGGGGG.',
    'GGGLGGGGGGGG',
    'GGGGGGGGGGGG',
    'GGWWGGGGWWGG',
    'GGWKGGGGWKGG',
    'GGGGGGGGGGGG',
    'GGGGKKKKGGGG',
    '.GGGGGGGGGG.',
    '..GGGGGGGG..',
    '...gggggg...',
  ];

  static const Map<String, int> _slimePalette = {
    'G': 0xFF4ADE80,
    'L': 0xFFBBF7D0,
    'g': 0xFF16A34A,
    'W': 0xFFFFFFFF,
    'K': 0xFF0F172A,
  };

  static Future<Project> create() async {
    final heroPng = await pixelArtToPngBase64(_heroRows, _heroPalette);
    final slimePng = await pixelArtToPngBase64(_slimeRows, _slimePalette);

    final project = Project(id: newId('prj'), name: 'Atrapa al Slime');
    project.sprites.addAll([
      SpriteAsset(id: heroSpriteId, name: 'Caballero', width: 12, height: 12, pngBase64: heroPng),
      SpriteAsset(id: slimeSpriteId, name: 'Slime', width: 12, height: 12, pngBase64: slimePng),
    ]);

    final scene = Scene(
      id: 'scn_main',
      name: 'Escena principal',
      actors: [
        Actor(id: playerActorId, name: 'Jugador', spriteId: heroSpriteId, x: 0, y: -70, size: 34, layer: 2),
        Actor(id: slimeActorId, name: 'Slime', spriteId: slimeSpriteId, x: 150, y: 80, size: 30, layer: 1),
      ],
      variables: [VariableDef(id: 'var_puntos', name: scoreVar, value: 0)],
    );
    project.scenes.add(scene);
    final player = scene.actors[0];
    final slime = scene.actors[1];

    // ───────────── Bloque personalizado: perseguir jugador ─────────────
    project.customBlocks.add(CustomBlockDef(
      id: chaseBlockId,
      name: 'perseguir jugador',
      description: 'Apunta hacia el jugador y avanza a la velocidad indicada (unidades por fotograma).',
      params: const [CustomBlockParam(name: 'velocidad', defaultValue: 1.4)],
      body: [
        _b(project, 'motion_point_towards', fields: {'TARGET': playerActorId}),
        _b(project, 'motion_move_steps', inputs: {
          'STEPS': _b(project, 'data_param', fields: {'NAME': 'velocidad'}),
        }),
      ],
      createdBy: 'starter',
    ));

    // ───────────── Scripts del jugador ─────────────
    BlockInstance keyIs(String key) => _b(project, 'sensing_key_pressed', fields: {'KEY': key});

    BlockInstance moveWhen(Project p, String key, num direction) => _b(p, 'control_if', inputs: {
          'COND': keyIs(key),
          'DO': [
            _b(p, 'motion_point_in_direction', inputs: {'DIRECTION': direction}),
            _b(p, 'motion_move_steps', inputs: {'STEPS': 4}),
          ],
        });

    final playerScript = Script(id: newId('scr'), blocks: [
      _b(project, 'event_when_started'),
      _b(project, 'control_forever', inputs: {
        'DO': [
          moveWhen(project, 'right', 90),
          moveWhen(project, 'left', -90),
          moveWhen(project, 'up', 0),
          moveWhen(project, 'down', 180),
          _b(project, 'control_if', inputs: {
            'COND': _b(project, 'sensing_touching_actor', fields: {'TARGET': slimeActorId}),
            'DO': [
              _b(project, 'data_change_var', fields: {'VAR': scoreVar}, inputs: {'VALUE': 1}),
              _b(project, 'event_broadcast', fields: {'MSG': 'atrapado'}),
              _b(project, 'looks_say', inputs: {'TEXT': '¡Atrapado!', 'SECS': 0.6}),
            ],
          }),
        ],
      }),
    ]);
    player.scripts.add(playerScript);

    // ───────────── Scripts del slime ─────────────
    slime.scripts.add(Script(id: newId('scr'), blocks: [
      _b(project, 'event_when_started'),
      _b(project, 'control_forever', inputs: {
        'DO': [
          _b(project, 'custom_call', fields: {'CUSTOM_ID': chaseBlockId}, inputs: {'ARG_0': 1.4}),
        ],
      }),
    ]));

    slime.scripts.add(Script(id: newId('scr'), blocks: [
      _b(project, 'event_when_receive', fields: {'MSG': 'atrapado'}),
      _b(project, 'motion_go_to_xy', inputs: {
        'X': _b(project, 'operator_random', inputs: {'FROM': -200, 'TO': 200}),
        'Y': _b(project, 'operator_random', inputs: {'FROM': -100, 'TO': 100}),
      }),
      _b(project, 'looks_say', inputs: {'TEXT': '¡Ñam!', 'SECS': 0.5}),
    ]));

    return project;
  }

  /// Crea un bloque con los valores por defecto del catálogo y sobrescribe los
  /// inputs/fields indicados.
  static BlockInstance _b(
    Project project,
    String type, {
    Map<String, dynamic>? inputs,
    Map<String, String>? fields,
  }) {
    final block = BlockFactory.create(project, type);
    if (inputs != null) block.inputs.addAll(inputs);
    if (fields != null) block.fields.addAll(fields);
    return block;
  }
}
