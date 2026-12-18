import 'project_transfer_io.dart' if (dart.library.js_interop) 'project_transfer_web.dart' as impl;

/// En escritorio/móvil guarda [jsonText] como archivo `.bfai` en la carpeta de
/// documentos y devuelve la ruta. En web devuelve `null` (usar el portapapeles).
Future<String?> saveProjectFile(String name, String jsonText) => impl.saveProjectFile(name, jsonText);

/// Lee un archivo de texto (para importar un `.bfai`) en escritorio/móvil.
/// En web devuelve `null`.
Future<String?> readTextFile(String path) => impl.readTextFile(path);

/// `true` si la plataforma permite leer/escribir archivos locales.
bool get supportsLocalFiles => impl.supportsLocalFiles;
