import 'dart:convert';

import '../../data/models/custom_block.dart';

/// Categorías de bloques, en el orden en que aparecen en la paleta.
enum BlockCategory { events, motion, looks, sound, control, sensing, operators, variables, custom }

extension BlockCategoryInfo on BlockCategory {
  String get label {
    switch (this) {
      case BlockCategory.events:
        return 'Eventos';
      case BlockCategory.motion:
        return 'Movimiento';
      case BlockCategory.looks:
        return 'Apariencia';
      case BlockCategory.sound:
        return 'Sonido';
      case BlockCategory.control:
        return 'Control';
      case BlockCategory.sensing:
        return 'Sensores';
      case BlockCategory.operators:
        return 'Operadores';
      case BlockCategory.variables:
        return 'Variables';
      case BlockCategory.custom:
        return 'Personalizados';
    }
  }

  /// Color ARGB de la categoría (se usa con `Color(value)` en la UI).
  int get colorValue {
    switch (this) {
      case BlockCategory.events:
        return 0xFFF5A623;
      case BlockCategory.motion:
        return 0xFF4C97FF;
      case BlockCategory.looks:
        return 0xFF9966FF;
      case BlockCategory.sound:
        return 0xFFCF63CF;
      case BlockCategory.control:
        return 0xFFFFAB19;
      case BlockCategory.sensing:
        return 0xFF5CB1D6;
      case BlockCategory.operators:
        return 0xFF59C059;
      case BlockCategory.variables:
        return 0xFFFF8C1A;
      case BlockCategory.custom:
        return 0xFF14B8A6;
    }
  }

  /// Eventos y Control son colores claros: llevan texto oscuro.
  bool get usesLightText => this != BlockCategory.events && this != BlockCategory.control;

  static BlockCategory fromId(String id) {
    for (final c in BlockCategory.values) {
      if (c.name == id) return c;
    }
    return BlockCategory.custom;
  }
}

enum BlockShape { hat, stack, cBlock, reporter, boolean }

extension BlockShapeInfo on BlockShape {
  bool get isReporter => this == BlockShape.reporter || this == BlockShape.boolean;
  bool get isStatement => !isReporter;
}

enum InputKind { number, text, any, condition, statements }

class FieldOption {
  const FieldOption(this.value, this.label);
  final String value;
  final String label;
}

/// Menú desplegable de un bloque. [source] indica opciones dinámicas:
/// `keys`, `actors`, `variables`, `messages`. Si [options] no es null se usan
/// esas opciones estáticas.
class FieldDef {
  const FieldDef({
    required this.name,
    this.label = '',
    this.options,
    this.source,
    this.defaultValue = '',
  });

  final String name;
  final String label;
  final List<FieldOption>? options;
  final String? source;
  final String defaultValue;
}

class InputDef {
  const InputDef(this.name, this.kind, [this.defaultValue]);

  final String name;
  final InputKind kind;
  final dynamic defaultValue;
}

/// Definición (metadatos) de un tipo de bloque. No contiene lógica de
/// ejecución: el intérprete vive en `game_runtime.dart` y la UI en
/// `block_widget.dart`. Así el catálogo sirve para UI, IA y validación.
class BlockDef {
  const BlockDef({
    required this.type,
    required this.category,
    required this.shape,
    required this.template,
    this.description = '',
    this.inputs = const <InputDef>[],
    this.fields = const <FieldDef>[],
    this.midLabel,
    this.hidden = false,
    this.customId,
  });

  final String type;
  final BlockCategory category;
  final BlockShape shape;
  final String template;
  final String description;
  final List<InputDef> inputs;
  final List<FieldDef> fields;

  /// Etiqueta intermedia de los bloques C con dos ramas (`si no`).
  final String? midLabel;
  final bool hidden;
  final String? customId;

  InputDef? inputDef(String name) {
    for (final i in inputs) {
      if (i.name == name) return i;
    }
    return null;
  }

  FieldDef? fieldDef(String name) {
    for (final f in fields) {
      if (f.name == name) return f;
    }
    return null;
  }

  bool get isControlFlow => shape == BlockShape.cBlock;
}

const List<FieldOption> kKeyOptions = [
  FieldOption('space', 'espacio'),
  FieldOption('up', 'flecha ↑'),
  FieldOption('down', 'flecha ↓'),
  FieldOption('left', 'flecha ←'),
  FieldOption('right', 'flecha →'),
  FieldOption('w', 'W'),
  FieldOption('a', 'A'),
  FieldOption('s', 'S'),
  FieldOption('d', 'D'),
  FieldOption('enter', 'Enter'),
];

const List<FieldOption> kSoundOptions = [
  FieldOption('click', 'clic'),
  FieldOption('alert', 'alerta'),
];

const List<FieldOption> kStopOptions = [
  FieldOption('all', 'todo'),
  FieldOption('this', 'este script'),
];

/// Catálogo maestro de bloques integrados.
class BlockCatalog {
  static final List<BlockDef> all = <BlockDef>[
    // ───────────────────────── EVENTOS ─────────────────────────
    const BlockDef(
      type: 'event_when_started',
      category: BlockCategory.events,
      shape: BlockShape.hat,
      template: 'al hacer clic en ▶',
      description: 'Ejecuta este script cuando se pulsa Play.',
    ),
    const BlockDef(
      type: 'event_when_key_pressed',
      category: BlockCategory.events,
      shape: BlockShape.hat,
      template: 'al presionar {KEY}',
      description: 'Ejecuta este script cada vez que se presiona la tecla indicada.',
      fields: [FieldDef(name: 'KEY', label: 'tecla', source: 'keys', options: kKeyOptions, defaultValue: 'space')],
    ),
    const BlockDef(
      type: 'event_when_clicked',
      category: BlockCategory.events,
      shape: BlockShape.hat,
      template: 'al hacer clic en este objeto',
      description: 'Ejecuta este script cuando se toca o hace clic sobre el objeto.',
    ),
    const BlockDef(
      type: 'event_when_receive',
      category: BlockCategory.events,
      shape: BlockShape.hat,
      template: 'al recibir {MSG}',
      description: 'Ejecuta este script cuando algún objeto envía el mensaje indicado.',
      fields: [FieldDef(name: 'MSG', label: 'mensaje', source: 'messages', defaultValue: 'mensaje1')],
    ),
    const BlockDef(
      type: 'event_broadcast',
      category: BlockCategory.events,
      shape: BlockShape.stack,
      template: 'enviar mensaje {MSG}',
      description: 'Envía un mensaje a todos los objetos (no espera a que terminen).',
      fields: [FieldDef(name: 'MSG', label: 'mensaje', source: 'messages', defaultValue: 'mensaje1')],
    ),

    // ───────────────────────── MOVIMIENTO ─────────────────────────
    const BlockDef(
      type: 'motion_move_steps',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'mover {STEPS} pasos',
      description: 'Avanza en la dirección actual. 1 paso = 1 unidad del escenario.',
      inputs: [InputDef('STEPS', InputKind.number, 10)],
    ),
    const BlockDef(
      type: 'motion_turn_right',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'girar ↻ {DEGREES} grados',
      description: 'Gira a la derecha (sentido horario).',
      inputs: [InputDef('DEGREES', InputKind.number, 15)],
    ),
    const BlockDef(
      type: 'motion_turn_left',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'girar ↺ {DEGREES} grados',
      description: 'Gira a la izquierda (sentido antihorario).',
      inputs: [InputDef('DEGREES', InputKind.number, 15)],
    ),
    const BlockDef(
      type: 'motion_point_in_direction',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'apuntar en dirección {DIRECTION}',
      description: 'Orienta el objeto: 0 = arriba, 90 = derecha, 180 = abajo, -90 = izquierda.',
      inputs: [InputDef('DIRECTION', InputKind.number, 90)],
    ),
    const BlockDef(
      type: 'motion_point_towards',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'apuntar hacia {TARGET}',
      description: 'Orienta el objeto hacia otro objeto del escenario.',
      fields: [FieldDef(name: 'TARGET', label: 'objeto', source: 'actors')],
    ),
    const BlockDef(
      type: 'motion_go_to_xy',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'ir a x: {X} y: {Y}',
      description: 'Coloca el objeto en la posición indicada (origen en el centro del escenario).',
      inputs: [InputDef('X', InputKind.number, 0), InputDef('Y', InputKind.number, 0)],
    ),
    const BlockDef(
      type: 'motion_change_x',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'cambiar x por {DX}',
      description: 'Suma el valor indicado a la coordenada x.',
      inputs: [InputDef('DX', InputKind.number, 10)],
    ),
    const BlockDef(
      type: 'motion_change_y',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'cambiar y por {DY}',
      description: 'Suma el valor indicado a la coordenada y (positivo = arriba).',
      inputs: [InputDef('DY', InputKind.number, 10)],
    ),
    const BlockDef(
      type: 'motion_set_x',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'fijar x en {X}',
      description: 'Fija la coordenada x.',
      inputs: [InputDef('X', InputKind.number, 0)],
    ),
    const BlockDef(
      type: 'motion_set_y',
      category: BlockCategory.motion,
      shape: BlockShape.stack,
      template: 'fijar y en {Y}',
      description: 'Fija la coordenada y.',
      inputs: [InputDef('Y', InputKind.number, 0)],
    ),

    // ───────────────────────── APARIENCIA ─────────────────────────
    const BlockDef(
      type: 'looks_say',
      category: BlockCategory.looks,
      shape: BlockShape.stack,
      template: 'decir {TEXT} durante {SECS} s',
      description: 'Muestra un globo de texto sobre el objeto durante los segundos indicados (no detiene el script).',
      inputs: [InputDef('TEXT', InputKind.text, '¡Hola!'), InputDef('SECS', InputKind.number, 2)],
    ),
    const BlockDef(
      type: 'looks_show',
      category: BlockCategory.looks,
      shape: BlockShape.stack,
      template: 'mostrar',
      description: 'Hace visible el objeto.',
    ),
    const BlockDef(
      type: 'looks_hide',
      category: BlockCategory.looks,
      shape: BlockShape.stack,
      template: 'esconder',
      description: 'Oculta el objeto (sus scripts siguen ejecutándose).',
    ),
    const BlockDef(
      type: 'looks_set_size',
      category: BlockCategory.looks,
      shape: BlockShape.stack,
      template: 'fijar tamaño al {PERCENT} %',
      description: 'Escala el objeto: 100 = tamaño normal.',
      inputs: [InputDef('PERCENT', InputKind.number, 100)],
    ),
    const BlockDef(
      type: 'looks_change_size',
      category: BlockCategory.looks,
      shape: BlockShape.stack,
      template: 'cambiar tamaño en {PERCENT} %',
      description: 'Suma el porcentaje indicado al tamaño actual.',
      inputs: [InputDef('PERCENT', InputKind.number, 10)],
    ),

    // ───────────────────────── SONIDO ─────────────────────────
    const BlockDef(
      type: 'sound_play',
      category: BlockCategory.sound,
      shape: BlockShape.stack,
      template: 'reproducir sonido {SOUND}',
      description: 'Reproduce un sonido del sistema (clic o alerta).',
      fields: [FieldDef(name: 'SOUND', label: 'sonido', options: kSoundOptions, defaultValue: 'click')],
    ),

    // ───────────────────────── CONTROL ─────────────────────────
    const BlockDef(
      type: 'control_wait',
      category: BlockCategory.control,
      shape: BlockShape.stack,
      template: 'esperar {SECS} segundos',
      description: 'Pausa este script durante los segundos indicados (máx. 30).',
      inputs: [InputDef('SECS', InputKind.number, 1)],
    ),
    const BlockDef(
      type: 'control_repeat',
      category: BlockCategory.control,
      shape: BlockShape.cBlock,
      template: 'repetir {TIMES} veces',
      description: 'Repite los bloques de dentro el número de veces indicado.',
      inputs: [InputDef('TIMES', InputKind.number, 10), InputDef('DO', InputKind.statements)],
    ),
    const BlockDef(
      type: 'control_forever',
      category: BlockCategory.control,
      shape: BlockShape.cBlock,
      template: 'por siempre',
      description: 'Repite los bloques de dentro para siempre (un ciclo por fotograma).',
      inputs: [InputDef('DO', InputKind.statements)],
    ),
    const BlockDef(
      type: 'control_if',
      category: BlockCategory.control,
      shape: BlockShape.cBlock,
      template: 'si {COND} entonces',
      description: 'Ejecuta los bloques de dentro solo si la condición (un bloque hexagonal) es verdadera.',
      inputs: [InputDef('COND', InputKind.condition), InputDef('DO', InputKind.statements)],
    ),
    const BlockDef(
      type: 'control_if_else',
      category: BlockCategory.control,
      shape: BlockShape.cBlock,
      template: 'si {COND} entonces',
      midLabel: 'si no',
      description: 'Ejecuta una rama u otra según la condición.',
      inputs: [
        InputDef('COND', InputKind.condition),
        InputDef('DO', InputKind.statements),
        InputDef('ELSE', InputKind.statements),
      ],
    ),
    const BlockDef(
      type: 'control_repeat_until',
      category: BlockCategory.control,
      shape: BlockShape.cBlock,
      template: 'repetir hasta que {COND}',
      description: 'Repite los bloques de dentro mientras la condición sea falsa.',
      inputs: [InputDef('COND', InputKind.condition), InputDef('DO', InputKind.statements)],
    ),
    const BlockDef(
      type: 'control_stop',
      category: BlockCategory.control,
      shape: BlockShape.stack,
      template: 'detener {OPTION}',
      description: 'Detiene todos los scripts (todo) o solo este script.',
      fields: [FieldDef(name: 'OPTION', label: 'opción', options: kStopOptions, defaultValue: 'all')],
    ),

    // ───────────────────────── SENSORES ─────────────────────────
    const BlockDef(
      type: 'sensing_key_pressed',
      category: BlockCategory.sensing,
      shape: BlockShape.boolean,
      template: '¿tecla {KEY} presionada?',
      description: 'Verdadero mientras la tecla indicada esté presionada.',
      fields: [FieldDef(name: 'KEY', label: 'tecla', source: 'keys', options: kKeyOptions, defaultValue: 'space')],
    ),
    const BlockDef(
      type: 'sensing_mouse_x',
      category: BlockCategory.sensing,
      shape: BlockShape.reporter,
      template: 'posición x del puntero',
      description: 'Coordenada x del puntero o dedo dentro del escenario.',
    ),
    const BlockDef(
      type: 'sensing_mouse_y',
      category: BlockCategory.sensing,
      shape: BlockShape.reporter,
      template: 'posición y del puntero',
      description: 'Coordenada y del puntero o dedo dentro del escenario.',
    ),
    const BlockDef(
      type: 'sensing_mouse_down',
      category: BlockCategory.sensing,
      shape: BlockShape.boolean,
      template: '¿puntero pulsado?',
      description: 'Verdadero mientras se mantiene pulsado el ratón o la pantalla sobre el escenario.',
    ),
    const BlockDef(
      type: 'sensing_touching_actor',
      category: BlockCategory.sensing,
      shape: BlockShape.boolean,
      template: '¿tocando a {TARGET}?',
      description: 'Verdadero si el objeto está tocando al objeto indicado.',
      fields: [FieldDef(name: 'TARGET', label: 'objeto', source: 'actors')],
    ),
    const BlockDef(
      type: 'sensing_touching_edge',
      category: BlockCategory.sensing,
      shape: BlockShape.boolean,
      template: '¿tocando el borde?',
      description: 'Verdadero si el objeto está tocando el borde del escenario.',
    ),
    const BlockDef(
      type: 'sensing_timer',
      category: BlockCategory.sensing,
      shape: BlockShape.reporter,
      template: 'cronómetro (s)',
      description: 'Segundos transcurridos desde que se pulsó Play.',
    ),

    // ───────────────────────── OPERADORES ─────────────────────────
    const BlockDef(
      type: 'operator_add',
      category: BlockCategory.operators,
      shape: BlockShape.reporter,
      template: '{A} + {B}',
      description: 'Suma dos números.',
      inputs: [InputDef('A', InputKind.any, 0), InputDef('B', InputKind.any, 0)],
    ),
    const BlockDef(
      type: 'operator_subtract',
      category: BlockCategory.operators,
      shape: BlockShape.reporter,
      template: '{A} − {B}',
      description: 'Resta A menos B.',
      inputs: [InputDef('A', InputKind.any, 0), InputDef('B', InputKind.any, 0)],
    ),
    const BlockDef(
      type: 'operator_multiply',
      category: BlockCategory.operators,
      shape: BlockShape.reporter,
      template: '{A} × {B}',
      description: 'Multiplica dos números.',
      inputs: [InputDef('A', InputKind.any, 1), InputDef('B', InputKind.any, 1)],
    ),
    const BlockDef(
      type: 'operator_divide',
      category: BlockCategory.operators,
      shape: BlockShape.reporter,
      template: '{A} ÷ {B}',
      description: 'Divide A entre B (si B es 0 devuelve 0).',
      inputs: [InputDef('A', InputKind.any, 1), InputDef('B', InputKind.any, 1)],
    ),
    const BlockDef(
      type: 'operator_random',
      category: BlockCategory.operators,
      shape: BlockShape.reporter,
      template: 'aleatorio entre {FROM} y {TO}',
      description: 'Número aleatorio entre dos valores (enteros si ambos límites son enteros).',
      inputs: [InputDef('FROM', InputKind.any, 1), InputDef('TO', InputKind.any, 10)],
    ),
    const BlockDef(
      type: 'operator_gt',
      category: BlockCategory.operators,
      shape: BlockShape.boolean,
      template: '{A} > {B}',
      description: 'Verdadero si A es mayor que B.',
      inputs: [InputDef('A', InputKind.any, 0), InputDef('B', InputKind.any, 0)],
    ),
    const BlockDef(
      type: 'operator_lt',
      category: BlockCategory.operators,
      shape: BlockShape.boolean,
      template: '{A} < {B}',
      description: 'Verdadero si A es menor que B.',
      inputs: [InputDef('A', InputKind.any, 0), InputDef('B', InputKind.any, 0)],
    ),
    const BlockDef(
      type: 'operator_equals',
      category: BlockCategory.operators,
      shape: BlockShape.boolean,
      template: '{A} = {B}',
      description: 'Verdadero si A y B son iguales (1 = "1").',
      inputs: [InputDef('A', InputKind.any, 0), InputDef('B', InputKind.any, 0)],
    ),
    const BlockDef(
      type: 'operator_and',
      category: BlockCategory.operators,
      shape: BlockShape.boolean,
      template: '{A} y {B}',
      description: 'Verdadero si se cumplen las dos condiciones.',
      inputs: [InputDef('A', InputKind.condition), InputDef('B', InputKind.condition)],
    ),
    const BlockDef(
      type: 'operator_or',
      category: BlockCategory.operators,
      shape: BlockShape.boolean,
      template: '{A} o {B}',
      description: 'Verdadero si se cumple al menos una condición.',
      inputs: [InputDef('A', InputKind.condition), InputDef('B', InputKind.condition)],
    ),
    const BlockDef(
      type: 'operator_not',
      category: BlockCategory.operators,
      shape: BlockShape.boolean,
      template: 'no {A}',
      description: 'Invierte una condición.',
      inputs: [InputDef('A', InputKind.condition)],
    ),
    const BlockDef(
      type: 'operator_join',
      category: BlockCategory.operators,
      shape: BlockShape.reporter,
      template: 'unir {A} y {B}',
      description: 'Une dos valores como texto.',
      inputs: [InputDef('A', InputKind.text, 'hola '), InputDef('B', InputKind.text, 'mundo')],
    ),

    // ───────────────────────── VARIABLES ─────────────────────────
    const BlockDef(
      type: 'data_set_var',
      category: BlockCategory.variables,
      shape: BlockShape.stack,
      template: 'fijar {VAR} en {VALUE}',
      description: 'Asigna un valor a una variable de la escena.',
      inputs: [InputDef('VALUE', InputKind.any, 0)],
      fields: [FieldDef(name: 'VAR', label: 'variable', source: 'variables')],
    ),
    const BlockDef(
      type: 'data_change_var',
      category: BlockCategory.variables,
      shape: BlockShape.stack,
      template: 'cambiar {VAR} en {VALUE}',
      description: 'Suma el valor indicado a una variable numérica.',
      inputs: [InputDef('VALUE', InputKind.number, 1)],
      fields: [FieldDef(name: 'VAR', label: 'variable', source: 'variables')],
    ),
    const BlockDef(
      type: 'data_var',
      category: BlockCategory.variables,
      shape: BlockShape.reporter,
      template: '{VAR}',
      description: 'Valor actual de una variable de la escena.',
      fields: [FieldDef(name: 'VAR', label: 'variable', source: 'variables')],
    ),

    // ─────────────── PARÁMETRO DE BLOQUE PERSONALIZADO (oculto) ───────────────
    const BlockDef(
      type: 'data_param',
      category: BlockCategory.custom,
      shape: BlockShape.reporter,
      template: '{NAME}',
      description: 'Valor de un parámetro dentro de un bloque personalizado. Solo se usa en el cuerpo de bloques personalizados.',
      fields: [FieldDef(name: 'NAME', label: 'parámetro', defaultValue: '')],
      hidden: true,
    ),
  ];

  static final Map<String, BlockDef> byType = {for (final d in all) d.type: d};

  /// Bloques visibles de una categoría (sin `custom_call`, que es dinámico).
  static List<BlockDef> forCategory(BlockCategory category) =>
      all.where((d) => !d.hidden && d.category == category && d.type != 'custom_call').toList();

  /// Definición dinámica del bloque que invoca a un bloque personalizado.
  static BlockDef customCallDef(CustomBlockDef c) {
    final paramTemplate = <String>[];
    final inputs = <InputDef>[];
    for (var i = 0; i < c.params.length; i++) {
      paramTemplate.add('${c.params[i].name}: {ARG_$i}');
      inputs.add(InputDef('ARG_$i', InputKind.any, c.params[i].defaultValue));
    }
    return BlockDef(
      type: 'custom_call',
      category: BlockCategory.custom,
      shape: BlockShape.stack,
      template: paramTemplate.isEmpty ? c.name : '${c.name} · ${paramTemplate.join(' · ')}',
      description: c.description.isEmpty ? 'Ejecuta el bloque personalizado "${c.name}".' : c.description,
      inputs: inputs,
      fields: [FieldDef(name: 'CUSTOM_ID', defaultValue: c.id, label: 'bloque')],
      customId: c.id,
    );
  }

  /// Catálogo en texto plano para el prompt del sistema de la IA.
  static String promptCatalog() {
    final b = StringBuffer();
    for (final d in all) {
      if (d.hidden) continue;
      b.writeln('- ${d.type} [${d.shape.name}] "${d.template}"'
          '${_describeParts(d)} — ${d.description}');
    }
    b.writeln('- custom_call [stack] "<nombre> · <param>: {ARG_0} ..." — ejecuta un bloque '
        'personalizado existente. fields: {"CUSTOM_ID": "<id del bloque>"}, inputs: ARG_0..ARG_n '
        'en el orden de sus params.');
    b.writeln('- data_param [reporter, SOLO dentro de bloques personalizados] "{NAME}" — '
        'devuelve el valor del parámetro indicado. fields: {"NAME": "<nombre del parámetro>"}.');
    return b.toString();
  }

  static String _describeParts(BlockDef d) {
    final parts = <String>[];
    if (d.inputs.isNotEmpty) {
      parts.add('inputs: ${d.inputs.map((i) {
        if (i.kind == InputKind.statements) return '${i.name}:lista de bloques';
        if (i.kind == InputKind.condition) return '${i.name}:condición(reporter booleano)';
        final def = i.defaultValue;
        return '${i.name}:${i.kind.name}${def == null ? '' : '=${jsonEncode(def)}'}';
      }).join(', ')}');
    }
    if (d.fields.isNotEmpty) {
      parts.add('fields: ${d.fields.map((f) {
        final opts = f.options != null
            ? f.options!.map((o) => o.value).join('|')
            : (f.source != null ? '<$f.source>' : '');
        return '${f.name}(${opts.isEmpty ? 'texto' : opts})${f.defaultValue.isEmpty ? '' : '="${f.defaultValue}"'}';
      }).join(', ')}');
    }
    return parts.isEmpty ? '' : ' | ${parts.join(' | ')}';
  }
}
