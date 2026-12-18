# BlockForge AI

Creador de videojuegos 2D **sin código** para móvil y PC: bloques visuales estilo Scratch, motor 2D propio en tiempo real, estudio de dibujo pixel art con capas y fotogramas, asistente de IA (sprites y bloques personalizados) y proyectos persistentes con autoguardado e import/export `.bfai`.

> Estado de verificación: el código se escribió y revisó estáticamente en un entorno **sin Flutter, Dart, Java ni Android SDK**, así que `flutter analyze`, `flutter test` y `flutter build apk` **no se han ejecutado todavía**. No hay ningún binario APK precompilado en esta carpeta. La vía más rápida para obtener el APK instalable es el workflow de GitHub Actions incluido (ver §5).

---

## 1. Arquitectura y stack

- **Flutter (Dart)**, un solo código base para Android, iOS, Windows, macOS, Linux y Web.
- **Motor 2D propio** (`lib/engine/`): lienzo `CustomPaint` + bucle lógico de 16 ms (`Timer.periodic`) y un intérprete de bloques `async/await`. No usa Flame ni Blockly: el catálogo de bloques (`BlockDef`) es propio y sirve a la vez a la UI, al intérprete, al parser de la IA y al prompt del modelo.
- **Estado**: `ChangeNotifier` + `InheritedNotifier` (`EditorController` / `EditorScope`), sin paquetes de gestión de estado.
- **Persistencia**: archivo JSON por proyecto en el directorio de documentos de la app (IO) o `SharedPreferences` en Web (en IO también se usa `SharedPreferences` para el último proyecto abierto y los ajustes de IA).
- **Dependencias**: `http`, `path`, `path_provider`, `shared_preferences` (`flutter_lints` en dev). Requiere Flutter reciente (≥ 3.27, por `DialogThemeData`; el CI usa `channel: stable`) y Dart ≥ 3.4.
- **IA**: compatible con cualquier API estilo OpenAI. La clave se guarda en `SharedPreferences` o se omite si usas el proxy del backend (`backend/server.mjs`). La IA devuelve JSON que se valida con `CustomBlockParser` (hasta 2 reintentos con los errores de vuelta al modelo).
- **Exportación APK de juegos de usuario**: no se puede compilar un APK dentro de otro APK en el dispositivo; el proyecto `.bfai` se envía a un backend Node y de ahí a GitHub Actions, que empaqueta una plantilla Android WebView con el reproductor HTML5 y devuelve el APK firmado.

### Esquema de datos (resumen)

```jsonc
{
  "schema": "blockforge.project",
  "version": 1,
  "id": "prj_…",
  "name": "Atrapa al Slime",
  "createdAt": "2026-12-18T10:00:00.000",
  "updatedAt": "2026-12-18T10:00:00.000",
  "settings": {
    "stage": { "width": 480, "height": 270, "background": "#0B1220", "fencing": true },
    "soundsEnabled": true
  },
  "sprites": [
    { "id": "spr_hero", "name": "Caballero", "width": 12, "height": 12, "pngBase64": "iVBORw0KGgo…" }
  ],
  "scenes": [
    {
      "id": "scn_main",
      "name": "Escena principal",
      "variables": [ { "id": "var_puntos", "name": "puntos", "value": 0 } ],
      "actors": [
        {
          "id": "act_jugador", "name": "Jugador", "spriteId": "spr_hero",
          "x": 0.0, "y": -70.0, "direction": 90.0, "size": 34.0,
          "visible": true, "layer": 2, "tags": [],
          "scripts": [
            {
              "id": "scr_…",
              "blocks": [
                { "id": "b_…", "type": "event_when_started" },
                {
                  "id": "b_…", "type": "control_forever",
                  "inputs": {
                    "DO": [
                      {
                        "id": "b_…", "type": "motion_move_steps",
                        "inputs": { "STEPS": 4 }
                      },
                      {
                        "id": "b_…", "type": "data_change_var",
                        "fields": { "VAR": "puntos" },
                        "inputs": {
                          "VALUE": {
                            "id": "b_…", "type": "operator_add",
                            "inputs": { "A": { "id": "b_…", "type": "data_var", "fields": { "VAR": "puntos" } }, "B": 1 }
                          }
                        }
                      }
                    ]
                  }
                }
              ]
            }
          ]
        }
      ]
    }
  ],
  "customBlocks": [
    {
      "id": "cb_perseguir", "name": "perseguir jugador", "description": "…",
      "category": "custom", "createdBy": "starter", "createdAt": "…",
      "params": [ { "name": "velocidad", "default": 1.4 } ],
      "body": [
        { "id": "b_…", "type": "motion_point_towards", "fields": { "TARGET": "act_jugador" } },
        {
          "id": "b_…", "type": "motion_move_steps",
          "inputs": {
            "STEPS": { "id": "b_…", "type": "data_param", "fields": { "NAME": "velocidad" } }
          }
        }
      ]
    }
  ]
}
```

Convenciones de `BlockInstance`:

- `inputs`: literal (`num`/`String`/`bool`), reportero anidado (`BlockInstance`), `null` (condición vacía) o `List<BlockInstance>` (cuerpo `DO`/`ELSE`).
- `fields`: menús desplegables, siempre `String`. Los menús dinámicos (`source: actors | variables | messages | keys`) resuelven sus opciones contra el proyecto.
- **Coordenadas**: origen en el centro del escenario, `x` a la derecha, `y` hacia arriba; dirección 0 = arriba, 90 = derecha, 180 = abajo. El escenario por defecto es 480×270 con *fencing* activo.
- **Toque entre objetos**: distancia entre centros ≤ `0.42 × tamaño` de cada uno.
- **Hilos**: cada sombrero lanza un hilo `async`; `por siempre` y `repetir` ceden un fotograma lógico (60 fps) por iteración. `detener` tiene en cuenta la generación de ejecución para que hilos antiguos mueran al pulsar Stop.
- **`.bfai`**: es exactamente este JSON (con `schema: "blockforge.project"`), exportable/importable desde la pantalla de Proyectos.

### Catálogo de bloques (60+ tipos)

`event_when_started`, `event_when_key_pressed`, `event_when_clicked`, `event_when_receive`, `event_broadcast` · `motion_move_steps`, `motion_turn_right`, `motion_turn_left`, `motion_point_in_direction`, `motion_point_towards`, `motion_go_to_xy`, `motion_change_x`, `motion_change_y`, `motion_set_x`, `motion_set_y` · `looks_say`, `looks_show`, `looks_hide`, `looks_set_size`, `looks_change_size` · `sound_play` · `control_wait`, `control_repeat`, `control_forever`, `control_if`, `control_if_else`, `control_repeat_until`, `control_stop` · `sensing_key_pressed`, `sensing_mouse_x`, `sensing_mouse_y`, `sensing_mouse_down`, `sensing_touching_actor`, `sensing_touching_edge`, `sensing_timer` · `operator_add`, `operator_subtract`, `operator_multiply`, `operator_divide`, `operator_random`, `operator_gt`, `operator_lt`, `operator_equals`, `operator_and`, `operator_or`, `operator_not`, `operator_join` · `data_set_var`, `data_change_var`, `data_var` · bloques personalizados: `custom_call` (dinámico en la paleta) y `data_param` (oculto, solo dentro del cuerpo de un bloque personalizado).

### Formato que debe devolver la IA para un bloque personalizado

```json
{
  "name": "perseguir jugador",
  "description": "Apunta al jugador y avanza",
  "params": [ { "name": "velocidad", "default": 4 } ],
  "body": [
    { "type": "motion_point_towards", "fields": { "TARGET": "Jugador" } },
    { "type": "motion_move_steps", "inputs": { "STEPS": { "type": "data_param", "fields": { "NAME": "velocidad" } } } }
  ]
}
```

`CustomBlockParser` normaliza mayúsculas/minúsculas de claves, resuelve objetos por id o nombre, exige campos obligatorios y opciones válidas, prohíbe sombreros y reporteros sueltos en `body`, valida condiciones booleanas, parámetros declarados, referencias a bloques personalizados existentes (sin autorreferencia), máximo 60 bloques, profundidad 14 y 6 parámetros. Si algo falla lanza `BlockFormatException` con la lista de errores que `AiService` reenvía al modelo para corregir.

---

## 2. Estructura de carpetas

```
blockforge_ai/
├── pubspec.yaml
├── analysis_options.yaml
├── README.md                              # este archivo
├── lib/
│   ├── main.dart                          # arranque: crea EditorController y monta BlockForgeApp
│   ├── app/
│   │   ├── editor_scope.dart              # InheritedNotifier del EditorController
│   │   ├── editor_shell.dart              # barra superior (Probar/Detener, Guardar, Proyectos, IA) + rail/tabs
│   │   ├── snack.dart                     # SnackBar flotante
│   │   └── theme.dart                     # tema oscuro AppColors / buildAppTheme
│   ├── core/utils/
│   │   ├── json_utils.dart                # lectura defensiva de JSON (asMap, asInt, asDate…)
│   │   ├── png_codec.dart                 # encodeRgbaToPngBase64, decodePngBytes, downscalePngBase64
│   │   └── pixel_art.dart                 # arte ASCII → PNG base64 (sprites del proyecto starter)
│   ├── data/
│   │   ├── models/
│   │   │   ├── block.dart                 # BlockInstance + newId()
│   │   │   ├── custom_block.dart          # CustomBlockDef / CustomBlockParam
│   │   │   ├── project.dart               # Project, ProjectSettings, StageSettings, SpriteAsset
│   │   │   └── scene.dart                 # Scene, Actor, Script, VariableDef
│   │   ├── project_starter.dart           # proyecto de ejemplo "Atrapa al Slime"
│   │   ├── project_store.dart             # contrato ProjectStore + SharedPrefsProjectStore + InMemoryProjectStore
│   │   ├── project_store_io.dart          # FileProjectStore (archivos JSON en documentos)
│   │   ├── project_store_factory*.dart    # selección IO/Web por import condicional
│   │   ├── project_transfer*.dart         # exportar/importar .bfai (portapapeles, archivo local, Web)
│   ├── engine/
│   │   ├── blocks/
│   │   │   ├── block_definitions.dart     # BlockCatalog: categorías, formas, campos, entradas, plantillas
│   │   │   └── block_factory.dart         # creación con valores por defecto, opciones dinámicas, variables
│   │   └── runtime/
│   │       ├── values.dart                # asNum, truthy, valueToText, looseEquals
│   │       └── game_runtime.dart          # intérprete: hilos, ticks, eventos, sprites, fencing
│   └── features/
│       ├── editor/
│       │   ├── editor_controller.dart     # estado central, autoguardado, CRUD proyectos/actores/bloques
│       │   ├── editor_page.dart           # layout PC multipanel / móvil con pestañas
│       │   ├── block_text.dart            # render textual de un bloque (plantilla + entradas)
│       │   ├── block_drag_data.dart       # datos de arrastre paleta → lienzo y dentro del lienzo
│       │   └── widgets/
│       │       ├── palette_panel.dart     # paleta por categorías con colores y arrastre
│       │       ├── workspace_panel.dart   # scripts del objeto seleccionado, drag & drop, edición
│       │       ├── block_widget.dart      # render interactivo de bloques (sombrero, pila, C, reportero)
│       │       ├── stage_panel.dart       # panel del escenario + variables
│       │       ├── stage_view.dart        # CustomPaint en vivo, teclado/ratón/táctil, D-pad
│       │       ├── actors_panel.dart      # lista/creación/eliminación de objetos
│       │       └── properties_panel.dart  # nombre, sprite, posición, tamaño, visibilidad, capa
│       ├── projects/projects_page.dart    # crear/abrir/duplicar/renombrar/eliminar, import/export .bfai
│       ├── studio/
│       │   ├── studio_models.dart         # StudioDoc: capas, fotogramas, lápiz, borrador, balde, gotero, espejo
│       │   └── studio_page.dart           # estudio pixel art responsive + guardar sprite en el proyecto
│       └── ai/
│           ├── ai_settings.dart           # URL base, clave, modelo de chat/imagen (SharedPreferences)
│           ├── ai_settings_dialog.dart    # diálogo de ajustes de IA
│           ├── ai_prompts.dart            # prompts de sistema (catálogo de bloques + reglas del formato)
│           ├── custom_block_parser.dart   # valida/normaliza el JSON de bloque generado por la IA
│           ├── ai_service.dart            # chat completions + images generations + reintentos
│           └── ai_page.dart               # asistente: generar sprite / generar bloque personalizado
├── test/
│   └── engine_test.dart                   # 18 pruebas: roundtrip, catálogo, parser, runtime, controlador, estudio
├── backend/                               # pipeline de APK para JUEGOS del usuario (ver backend/README.md)
│   ├── server.mjs                         # API Node 18+ sin dependencias: cola de builds + proxy IA
│   ├── player/{index.html,runtime.js}     # reproductor HTML5 + intérprete JS del mismo esquema
│   ├── templates/android-webview/         # plantilla Android mínima (WebView a pantalla completa)
│   └── README.md                          # configuración, secrets, API y firma
└── .github/workflows/
    ├── build-apk.yml                      # compila la APP BlockForge AI → artifact `blockforge-ai-apk`
    └── game-builder.yml                   # compila un JUEGO del usuario → APK subido al backend
```

Tras ejecutar `flutter create … .` (ver §5) se añaden `android/`, `windows/`, `web/`, `.metadata`, `pubspec.lock` y `.gitignore` generados por Flutter; no forman parte del código escrito a mano.

---

## 3. Cómo funciona cada parte

- **Editor**: arrastra bloques de la paleta al lienzo o tócalos (se añaden al script seleccionado); dentro del lienzo se reordenan/anidan con `Draggable`/`DragTarget`; cada entrada tiene editor de literal o hueco para reporteros; los menús desplegables se resuelven con `BlockFactory.resolveOptions`.
- **Ejecución**: `GameRuntime` mantiene `ActorState` (x, y, dirección, escala, visibilidad, bocadillo) y variables; el escenario se repinta a 60 fps mientras corre. Teclado (`←↑→↓`, WASD, espacio, Enter), clic/táctil sobre el escenario y D-pad en pantalla (móvil) alimentan el runtime.
- **Estudio pixel art**: lienzo de 12/16/24/32 px escalado, paleta de 32 colores, entrada Hex, lápiz, borrador, balde (relleno por inundación 4-direcciones), gotero (compone capas), simetría espejo X, capas (añadir/duplicar/ocultar/reordenar/eliminar/limpiar) y fotogramas (nuevo/duplicar/eliminar). Al guardar, exporta el fotograma activo compuesto a PNG base64 y lo añade o actualiza en `project.sprites`.
- **IA**: en Ajustes de IA se configura URL base, clave y modelos (`/chat/completions` y `/images/generations`). El sprite generado se reduce a ≤128 px y se registra en el proyecto. El bloque personalizado se convierte en `CustomBlockDef` registrado en la paleta (categoría Personalizados) y sus variables se crean automáticamente.
- **Proyectos**: `FileProjectStore` guarda `projects/<id>.json` en documentos (con `SharedPrefsProjectStore` como respaldo en Web). Autoguardado a los 900 ms de cada cambio + botón Guardar. `.bfai` se exporta al portapapeles, se guarda en `exports/` (IO) y se importa desde texto pegado o archivo.

---

## 4. Probar en desarrollo (PC / móvil con Flutter instalado)

Requisitos: Flutter estable reciente (≥ 3.27; el CI usa `stable`) con Android SDK para Android. En Windows también puedes habilitar `windows` y `web`.

```powershell
cd "C:\Users\Usuario\Documents\Proyecto predeterminado\blockforge_ai"

# 1) Generar las carpetas de plataforma (solo la primera vez; no pisa lib/ ni pubspec.yaml).
#    Añade windows,web si quieres ejecutar también en PC/Web.
flutter create --org com.blockforge --project-name blockforge_ai --platforms=android,windows,web .
Remove-Item test\widget_test.dart -ErrorAction SilentlyContinue   # test de ejemplo que añade flutter create

# 2) Dependencias
flutter pub get

# 3) Análisis y pruebas (18 tests de motor, parser, controlador y estudio)
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test

# 4) Ejecutar en un móvil Android conectado (depuración USB) o en Windows/Chrome
flutter devices
flutter run
flutter run -d windows   # o: flutter run -d chrome
```

En Linux/macOS los pasos son los mismos; sustituye `Remove-Item` por `rm -f test/widget_test.dart`.

---

## 5. Obtener el APK de la app BlockForge AI

### Opción A (recomendada, sin instalar nada): GitHub Actions

`build-apk.yml` genera el proyecto Android, analiza, ejecuta los tests y compila los APK. Para usarlo:

```bash
cd "C:\Users\Usuario\Documents\Proyecto predeterminado\blockforge_ai"

git init
git add .
git commit -m "BlockForge AI MVP"
git branch -M main
git remote add origin https://github.com/TU_USUARIO/blockforge_ai.git
git push -u origin main
```

1. En GitHub abre el repo → pestaña **Actions** → workflow **Build BlockForge AI APK**.
2. Si no arrancó solo: **Run workflow** (rama `main`). Tarda ~5–10 min (la primera vez descarga Gradle/AGP).
3. Cuando termine en verde, entra en la ejecución → sección **Artifacts** → descarga `blockforge-ai-apk`.
4. Descomprime el ZIP: dentro están `blockforge-ai-universal-release.apk` y los APK por ABI (`blockforge-ai-arm64-v8a-release.apk`, `blockforge-ai-armeabi-v7a-release.apk`, `blockforge-ai-x86_64-release.apk`). Copia el universal (o el `arm64-v8a` para casi cualquier móvil actual) al teléfono e instálalo permitiendo "instalar apps desconocidas".
5. Alternativa: crea un tag `v1.0.0` y haz push; el workflow adjunta los APK a la Release de GitHub, con URL de descarga directa.

> Nota de firma: `flutter create` deja `signingConfig = signingConfigs.debug` para release, así que el APK es **instalable** pero no sirve para publicar en Google Play. Para Play, configura un keystore en `android/app/build.gradle(.kts)` y compila un `.aab` con `flutter build appbundle --release`.
>
> Nota de permisos: `build-apk.yml` añade `android.permission.INTERNET` y `android:usesCleartextTraffic="true"` al `AndroidManifest.xml` generado, porque el asistente de IA usa red y el manifest release de Flutter no declara `INTERNET` por defecto. Si compilas en local (Opción B), añade esas dos líneas a mano en `android/app/src/main/AndroidManifest.xml` después del `flutter create`; sin ellas la app funciona pero el asistente de IA no tendrá conexión.
>
> Si algún paso falla (por ejemplo un error de compilación que el análisis estático no detectó), el log de Actions indica archivo y línea; con ese log se corrige en un editor y se vuelve a hacer push.

### Opción B: compilar en tu PC

Con Flutter y Android SDK instalados (`flutter doctor` debe mostrar Android toolchain ✓):

```powershell
cd "C:\Users\Usuario\Documents\Proyecto predeterminado\blockforge_ai"
flutter create --org com.blockforge --project-name blockforge_ai --platforms=android .
Remove-Item test\widget_test.dart -ErrorAction SilentlyContinue
flutter pub get
flutter test
flutter build apk --release                  # → build\app\outputs\flutter-apk\app-release.apk (universal)
flutter build apk --release --split-per-abi  # → app-arm64-v8a-release.apk, app-armeabi-v7a-release.apk, app-x86_64-release.apk
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

---

## 6. APK independiente de los juegos creados por el usuario

Un dispositivo Android no puede compilar y firmar otro APK por sí mismo (haría falta `aapt2`, `d8`, `apksigner` y una JVM/Gradle). El pipeline real incluido funciona así:

1. La app exporta el proyecto (`.bfai` = `project.toJson()`) o lo envía con `POST /api/builds { name, project }`.
2. `backend/server.mjs` valida el proyecto, crea el job, guarda `project.json` y dispara `repository_dispatch` (`build-user-game`) en GitHub con un token aleatorio por job.
3. `.github/workflows/game-builder.yml` descarga `project.json`, copia `backend/templates/android-webview` + `backend/player/*`, incrusta `game-data.js`, ejecuta `gradle assembleRelease` (Java 17, Gradle 8.7, AGP 8.5.2) y sube el APK al backend.
4. La app consulta `GET /api/builds/:id` y descarga `GET /api/builds/:id/artifact`.

Detalles de configuración, variables de entorno, secrets de firma y API en [`backend/README.md`](backend/README.md). El servicio cliente `ApkBuildService` de ejemplo está documentado allí, pero **no está conectado a la UI del MVP** para no exigir un backend desplegado; el editor sí exporta el `.bfai` que consume el pipeline.

---

## 7. Estado de verificación y limitaciones honestas

- **No ejecutado aquí**: `flutter analyze`, `flutter test`, `flutter build apk` y `node backend/server.mjs` no se pudieron ejecutar (no hay Flutter/Dart/Java/Android SDK/Node en el entorno; la descarga del SDK de Flutter era inviable). El APK **no** está precompilado en esta carpeta.
- **Revisión estática realizada**: se comprobaron manualmente imports relativos y de paquete (0 faltantes), APIs entre archivos, catálogo vs. runtime vs. parser, el roundtrip JSON del proyecto starter y las 18 pruebas de `test/engine_test.dart` contra la implementación. Aun así, es posible que el analizador señale algún detalle de tipos o lint; el CI lo mostrará con archivo y línea.
- **MVP**: una sola escena por proyecto; sonido mediante sonidos del sistema (clic/alerta) en la app y no-op en el reproductor web de los juegos exportados; sprites con PNG base64 en el JSON del proyecto (adecuado para pixel art, no para imágenes grandes); el reproductor de los juegos exportados no incluye el D-pad en pantalla (usa toque/teclado); en Web el almacenamiento es `SharedPreferences` (límite de tamaño de localStorage).
- **CI**: `build-apk.yml` fue ajustado para generar `android/` con `flutter create` (el repo no incluye esa carpeta), eliminar el test de ejemplo generado, etiquetar la app como "BlockForge AI" y publicar los APK en `build/apk-out/`.
