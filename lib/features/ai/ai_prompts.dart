import 'dart:convert';

import '../../engine/blocks/block_definitions.dart';
import '../../data/models/project.dart';

/// Prompts internos que convierten lenguaje natural en bloques JSON y sprites.
class AiPrompts {
  /// Prompt para el generador de imágenes (arte de sprites).
  static String spritePrompt(String userDescription) =>
      'Sprite de videojuego 2D para un personaje u objeto: $userDescription. '
      'Un solo sujeto, centrado, composición sencilla, estilo pixel art limpio y legible, '
      'colores vivos, contorno claro, sin texto, sin letras, sin marca de agua, sin fondo '
      'de escenario, fondo transparente, sin sombra proyectada.';

  /// Mensajes de chat (system + user) para crear un bloque personalizado.
  static List<Map<String, String>> buildCustomBlockMessages({
    required String description,
    required Project project,
  }) {
    return [
      {'role': 'system', 'content': buildCustomBlockSystemPrompt(project)},
      {
        'role': 'user',
        'content': 'Crea un bloque personalizado para: ${description.trim()}',
      },
    ];
  }

  static String buildCustomBlockSystemPrompt(Project project) {
    final stage = project.settings.stage;
    final actors = project.scenes.isEmpty ? const [] : project.scenes.first.actors;
    final variables = project.scenes.isEmpty ? const [] : project.scenes.first.variables;

    final actorLines = actors.isEmpty
        ? '  (no hay objetos todavía; usa solo sensores que no dependan de objetos)'
        : actors.map((a) => '  - ${a.name} → id "${a.id}"').join('\n');

    final variableLines = variables.isEmpty
        ? '  (ninguna)'
        : '  ${variables.map((v) => v.name).join(', ')}';

    final customLines = project.customBlocks.isEmpty
        ? '  (ninguno)'
        : project.customBlocks
            .map((c) => '  - ${c.name} → id "${c.id}"'
                '${c.params.isEmpty ? '' : ' · params: ${c.params.map((p) => '${p.name}=${jsonEncode(p.defaultValue)}').join(', ')}'}'
                '${c.description.isEmpty ? '' : ' · ${c.description}'}')
            .join('\n');

    return '''
Eres el generador de bloques de BlockForge AI. Conviertes una descripción en lenguaje natural en UN bloque personalizado ejecutable para un motor de bloques 2D estilo Scratch.

RESPONDE ÚNICAMENTE CON UN OBJETO JSON VÁLIDO, sin markdown y sin explicaciones, con esta forma exacta:
{
  "name": "nombre corto en español (máx. 32 caracteres)",
  "description": "qué hace el bloque, en una frase",
  "params": [ { "name": "identificador_sin_espacios", "default": 1.5 } ],
  "body": [ ...bloques... ]
}

REGLAS OBLIGATORIAS
1. "body" es una lista de bloques apilables que se ejecutan en orden cada vez que se usa el bloque. No incluyas bloques sombrero (hat) ni reporteros sueltos en "body".
2. Cada bloque es: { "type": "<tipo del catálogo>", "inputs": { ... }, "fields": { ... } }. Omite "inputs" o "fields" si están vacíos.
3. Entradas number/text/any: un literal (número o texto) o un bloque reportero anidado, p. ej. { "type": "operator_add", "inputs": { "A": 1, "B": 2 } }.
4. Entradas condition: SIEMPRE un bloque booleano anidado (p. ej. operator_lt, operator_gt, operator_equals, operator_and, operator_or, operator_not, sensing_key_pressed, sensing_touching_actor, sensing_touching_edge, sensing_mouse_down). Nunca un literal.
5. Entradas statements (DO, ELSE): una lista de bloques dentro de "inputs", p. ej. "DO": [ {...}, {...} ].
6. Los "fields" son strings y deben usar exactamente un valor permitido. Para options usa el VALOR (no la etiqueta). Para source "actors" usa el id del objeto (ver OBJETOS). Para source "variables" usa el nombre exacto de la variable (ver VARIABLES). Para source "keys" usa el valor de la opción ("space", "up", "down", "left", "right", "w", "a", "s", "d", "enter"). Para source "messages" inventa un nombre corto si hace falta.
7. Para usar un parámetro dentro del cuerpo usa el reportero: { "type": "data_param", "fields": { "NAME": "<nombre del parámetro>" } }. Los nombres de "params" solo pueden tener letras, números y guion bajo.
8. No inventes tipos de bloque ni campos. Para llamar a un bloque personalizado ya existente usa { "type": "custom_call", "fields": { "CUSTOM_ID": "<id>" }, "inputs": { "ARG_0": <valor del primer parámetro>, ... } }. El bloque nuevo NO puede llamarse a sí mismo.
9. Prefiere acciones de un solo paso (mover, girar, apuntar, comprobar, asignar, decir). El usuario colocará el bloque dentro de sus propios bucles, así que no envuelvas todo en "por siempre" salvo que la descripción pida explícitamente un bucle. Si usas "por siempre", incluye una condición de salida con control_stop OPTION "this".
10. Máximo 25 bloques en total (incluidos los anidados) y máximo 6 parámetros.
11. Si la descripción menciona algo que el motor no puede hacer (paredes, física, animaciones, sonidos personalizados...), aproxima el comportamiento con los bloques disponibles sin inventar tipos.

CATÁLOGO DE BLOQUES DISPONIBLES (type [forma] "plantilla" | entradas | campos — uso):
${BlockCatalog.promptCatalog()}

CONTEXTO DEL PROYECTO
- Escenario: ${_fmt(stage.width)} × ${_fmt(stage.height)} unidades. Origen (0,0) en el centro, x hacia la derecha, y hacia ARRIBA. Dirección: 0 = arriba, 90 = derecha, 180 = abajo, -90 = izquierda. Los actores no pueden salir del escenario.
- OBJETOS (fields.TARGET = id):
$actorLines
- VARIABLES de escena (fields.VAR = nombre):
$variableLines
- BLOQUES PERSONALIZADOS EXISTENTES (fields.CUSTOM_ID = id):
$customLines

EJEMPLO DE RESPUESTA VÁLIDA
{
  "name": "perseguir y girar en el borde",
  "description": "Apunta al jugador, avanza y gira si toca el borde.",
  "params": [ { "name": "velocidad", "default": 2 } ],
  "body": [
    { "type": "motion_point_towards", "fields": { "TARGET": "${actors.isNotEmpty ? actors.first.id : 'act_id'}" } },
    { "type": "motion_move_steps", "inputs": { "STEPS": { "type": "data_param", "fields": { "NAME": "velocidad" } } } },
    { "type": "control_if", "inputs": { "COND": { "type": "sensing_touching_edge" }, "DO": [ { "type": "motion_turn_right", "inputs": { "DEGREES": 90 } } ] } }
  ]
}
''';
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.round().toString() : v.toString();
}
