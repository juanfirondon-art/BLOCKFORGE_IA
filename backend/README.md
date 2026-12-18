# BlockForge Backend + Pipeline de APK de juegos de usuario

Este directorio contiene todo lo necesario para convertir un proyecto de BlockForge
(`project.json` / `.bfai`) en un **APK Android independiente e instalable**, además de un
proxy opcional para la IA.

```
backend/
├── server.mjs                      # API Node 18+ sin dependencias: cola de builds + proxy IA
├── player/                         # Reproductor HTML5 del juego (Canvas 2D, JS puro)
│   ├── index.html
│   └── runtime.js                  # Intérprete de bloques (misma semántica que el motor Dart)
├── templates/android-webview/      # Proyecto Android mínimo (WebView a pantalla completa)
│   ├── settings.gradle
│   ├── build.gradle                # AGP 8.5.2
│   ├── gradle.properties
│   └── app/
│       ├── build.gradle            # Firma, applicationId y nombre del juego por variables de entorno
│       └── src/main/
│           ├── AndroidManifest.xml # Sin permisos (juego 100% offline)
│           ├── java/com/blockforge/player/MainActivity.java
│           └── res/…               # Icono adaptativo + colores
├── .github/workflows/game-builder.yml   (en la raíz del repo, no aquí)
└── README.md
```

## ¿Por qué un backend en la nube?

Android no permite compilar y firmar un APK dentro de otro APK/dispositivo Android: harían
falta `aapt2`, `d8`, `apksigner`, empaquetar recursos y ejecutar Gradle (JVM) en el
dispositivo. La solución real y práctica es:

```
App BlockForge (móvil/PC)
   │  1. POST /api/builds  { name, project }
   ▼
backend/server.mjs ──(2. repository_dispatch)──► GitHub Actions: game-builder.yml
   ▲                                                  │ 3. descarga project.json (token)
   │                                                  │ 4. copia plantilla + player + assets
   │                                                  │ 5. gradle assembleRelease (firma opcional)
   │  6. POST /api/builds/:id/artifact  (APK)  ◄──────┘
   │
   └─ 7. La app consulta GET /api/builds/:id y descarga /api/builds/:id/artifact
```

Cada compilación es un job aislado en un runner Ubuntu de GitHub (Java 17 + Android SDK ya
instalados). No necesitas servidor de build propio ni mantener imágenes de Android SDK.

## 1. Configurar el backend

Requisitos: Node.js 18+ (usa `fetch` global) y un repo GitHub con este código subido.

Variables de entorno:

| Variable | Obligatoria | Descripción |
|---|---|---|
| `PORT` | no | Puerto (por defecto `8787`). |
| `PUBLIC_URL` | sí en producción | URL pública HTTPS del backend, p. ej. `https://blockforge-api.example.com`. |
| `GITHUB_REPO` | sí para APKs | `usuario/blockforge_ai` (repo que contiene `backend/` y `.github/workflows/game-builder.yml`). |
| `GITHUB_TOKEN` | sí para APKs | Token con permiso de **Actions: write** y **Contents: read/write** (fine-grained PAT) o un PAT clásico con `repo`. Solo lo usa el backend para `repository_dispatch`. |
| `GITHUB_EVENT_TYPE` | no | `build-user-game` (debe coincidir con `types:` del workflow). |
| `AI_API_KEY` | no | Clave del proveedor de IA si quieres usar el proxy (`/api/ai/v1/...`). |
| `AI_UPSTREAM_URL` | no | Por defecto `https://api.openai.com/v1`. |
| `DATA_DIR` | no | Carpeta de trabajos (por defecto `backend/data`). |
| `ALLOWED_ORIGIN` | no | CORS (por defecto `*`; en producción pon la origin de tu web). |
| `MAX_PROJECT_BYTES` | no | Límite del JSON del proyecto (8 MB por defecto). |

Arranque local:

```bash
cd backend
GITHUB_REPO="tu-usuario/blockforge_ai" GITHUB_TOKEN="ghp_…" PUBLIC_URL="https://tu-servidor" node server.mjs
```

En producción expón `server.mjs` detrás de HTTPS (Render, Railway, Fly.io, VPS con Nginx +
systemd o Docker). El proceso guarda los jobs en `DATA_DIR/jobs.json` y los archivos en
`DATA_DIR/jobs/<jobId>/`.

> El runner de GitHub debe poder alcanzar `PUBLIC_URL` para descargar el proyecto y subir el
> APK. Si tu backend está en localhost, usa un túnel (Cloudflare Tunnel/ngrok) solo para
> pruebas.

## 2. Firmar los APKs de los juegos

El workflow `game-builder.yml` usa estos **secrets** del repositorio (Settings → Secrets and
variables → Actions):

| Secret | Contenido |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 release.keystore` (keystore PKCS12/JKS con tu clave de firma). |
| `ANDROID_KEYSTORE_PASSWORD` | Contraseña del keystore. |
| `ANDROID_KEY_ALIAS` | Alias de la clave. |
| `ANDROID_KEY_PASSWORD` | Contraseña de la clave. |

Si no defines estos secrets, el APK se firma con la clave de depuración del runner: es
instalable en cualquier móvil (`adb install juego.apk`) pero **no** sirve para publicarlo en
Google Play. Para publicar en Play, usa tu propia clave y sube un `.aab` (cambia
`assembleRelease` por `bundleRelease` y descarga `app-release.aab`).

Crear un keystore de ejemplo:

```bash
keytool -genkeypair -v -keystore release.keystore -alias blockforge -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 release.keystore   # pegar como ANDROID_KEYSTORE_BASE64
```

## 3. API

### Compilaciones

```http
POST /api/builds
Content-Type: application/json

{ "name": "Mi juego", "project": { "schema": "blockforge.project", "version": 1, ... } }
```

Respuesta `202`:

```json
{ "ok": true, "id": "9f2c…", "name": "Mi juego", "status": "queued", "downloadUrl": null }
```

- `GET /api/builds/:id` → `{ ok, id, name, status, error, sizeBytes, downloadUrl, createdAt, updatedAt }`
  con `status` ∈ `queued | done | failed`.
- `GET /api/builds/:id/artifact` → APK (`application/vnd.android.package-archive`) cuando
  `status == "done"`.
- Endpoints internos usados por el workflow, protegidos con la cabecera `X-Build-Token`
  (token aleatorio por job que solo viaja en el `client_payload` de GitHub):
  - `GET /api/builds/:id/project`
  - `POST /api/builds/:id/artifact` (cuerpo binario = APK)
  - `POST /api/builds/:id/fail` (`{ "error": "..." }`)

Validaciones del backend: schema `blockforge.project`, versión ≤ 1, 1..40 objetos, al menos
un bloque, máx. 4000 bloques, 50 sprites, 30 bloques personalizados, 8 MB de JSON y límite
de 10 compilaciones/hora por IP.

### Proxy de IA

Con `AI_API_KEY` configurada, el backend expone:

- `POST /api/ai/v1/chat/completions`
- `POST /api/ai/v1/images/generations`

Reenvía el JSON al proveedor añadiendo `Authorization: Bearer <AI_API_KEY>`. En la app,
abre **Ajustes de IA** y pon:

- **URL base**: `https://tu-backend/api/ai/v1`
- **Clave API**: cualquier texto no vacío (p. ej. `proxy`) — la clave real vive solo en el servidor.

Límite: 80 peticiones/hora por IP.

## 4. Flujo completo de exportación a APK (lo que haría la app)

1. La app comprime/serializa el proyecto con `project.toJson()` y hace `POST /api/builds`.
2. El backend valida, crea el job (`/api/builds/<id>/project.json`) y dispara
   `repository_dispatch` con `jobId`, `token`, `projectUrl`, `callbackUrl`, `gameName` y
   `packageSlug`.
3. GitHub Actions (`game-builder.yml`) descarga el proyecto con el token, copia
   `backend/templates/android-webview` y `backend/player/*` a `app/src/main/assets/www/`,
   incrusta `game-data.js` y ejecuta `gradle assembleRelease`.
4. El APK resultante (`app-release.apk`) se sube con `POST /api/builds/:id/artifact`.
5. La app hace sondeo de `GET /api/builds/:id` cada 5–10 s; al pasar a `done` descarga
   `downloadUrl` y lo guarda/abre con el instalador de Android.

### Integración en Flutter (cliente)

Añade un servicio pequeño en la app (o usa `package:http`, ya presente):

```dart
class ApkBuildService {
  ApkBuildService(this.baseUrl, {http.Client? client}) : _client = client ?? http.Client();
  final String baseUrl;
  final http.Client _client;

  Future<String> start(Project project) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/builds'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'name': project.name, 'project': project.toJson()}),
    );
    if (res.statusCode != 202) throw Exception('Build rechazado: ${res.body}');
    return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as String;
  }

  Future<Map<String, dynamic>> status(String id) async {
    final res = await _client.get(Uri.parse('$baseUrl/api/builds/$id'));
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}
```

Este servicio no está conectado en la UI del MVP para no exigir un backend desplegado; la
app ya exporta el `.bfai` que consume el pipeline.

## 5. Juegos de usuario: cómo se ejecutan

`backend/player/runtime.js` es un intérprete del mismo esquema de bloques que
`lib/engine/runtime/game_runtime.dart`:

- Coordenadas: origen en el centro, `x` a la derecha, `y` hacia arriba, dirección 0 = arriba,
  90 = derecha, 180 = abajo.
- Hilos `async/await` con un fotograma lógico por `requestAnimationFrame` (60 fps).
- Todas las categorías del catálogo: Eventos, Movimiento, Apariencia, Sonido, Control,
  Sensores, Operadores, Variables y bloques personalizados (`custom_call` + `data_param`).
- Entrada táctil/ratón (clic sobre objetos, x/y del puntero) y teclado (flechas, WASD,
  espacio, Enter).
- El escenario se escala con `image-rendering: pixelated` manteniendo la relación de aspecto.

Limitaciones conocidas del reproductor web: no reproduce audio (`sound_play` es no-op) y no
incluye el D-pad superpuesto del editor (el juego usa clic/táctil directo sobre el escenario y
teclado).

## 6. Seguridad y costes

- Los APKs se generan en runners efímeros; el token de cada job solo permite descargar su
  proyecto y subir su APK.
- Rota `GITHUB_TOKEN` y `AI_API_KEY` periódicamente; no las pongas nunca en la app.
- Coste: minutos de Actions (repos públicos gratis; privados dentro de la cuota) y el hosting
  mínimo del backend. Un build típico de este proyecto tarda 2–5 minutos.
- Para volúmenes altos: cola real (Redis/BullMQ o SQS) + workers autoescalados con la misma
  plantilla, o runners self-hosted de GitHub.
