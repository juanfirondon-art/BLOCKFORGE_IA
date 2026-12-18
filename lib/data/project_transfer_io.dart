import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

bool get supportsLocalFiles => true;

String _safeName(String name) {
  final cleaned = name.trim().replaceAll(RegExp(r'[^A-Za-z0-9_\-áéíóúñÁÉÍÓÚÑ ]'), '').replaceAll(RegExp(r'\s+'), '_');
  return cleaned.isEmpty ? 'proyecto' : cleaned;
}

Future<String?> saveProjectFile(String name, String jsonText) async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'BlockForgeAI', 'exports'));
  if (!await dir.exists()) await dir.create(recursive: true);
  var fileName = '${_safeName(name)}.bfai';
  var file = File(p.join(dir.path, fileName));
  var i = 2;
  while (await file.exists()) {
    fileName = '${_safeName(name)}_$i.bfai';
    file = File(p.join(dir.path, fileName));
    i++;
  }
  await file.writeAsString(jsonText, flush: true);
  return file.path;
}

Future<String?> readTextFile(String path) async {
  final file = File(path.trim());
  if (!await file.exists()) return null;
  return file.readAsString();
}
