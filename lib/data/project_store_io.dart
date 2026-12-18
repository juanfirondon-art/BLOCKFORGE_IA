import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/json_utils.dart';
import 'models/project.dart';
import 'project_store.dart';

/// Guarda cada proyecto como archivo JSON estructurado dentro de la carpeta de
/// documentos de la app:
///   <documentos>/BlockForgeAI/projects/<id>.json
///   <documentos>/BlockForgeAI/projects/last_opened.txt
class FileProjectStore implements ProjectStore {
  Directory? _cachedDir;

  Future<Directory> _dir() async {
    if (_cachedDir != null) return _cachedDir!;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'BlockForgeAI', 'projects'));
    if (!await dir.exists()) await dir.create(recursive: true);
    _cachedDir = dir;
    return dir;
  }

  String _safeId(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');

  Future<File> _fileFor(String id) async => File(p.join((await _dir()).path, '${_safeId(id)}.json'));
  Future<File> _lastFile() async => File(p.join((await _dir()).path, 'last_opened.txt'));

  @override
  Future<List<Project>> listProjects() async {
    final dir = await _dir();
    final result = <Project>[];
    try {
      await for (final entity in dir.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        try {
          final project = Project.fromJson(asMap(jsonDecode(await entity.readAsString())));
          result.add(project);
        } catch (_) {
          // Archivo corrupto o de otro tipo: se ignora.
        }
      }
    } catch (_) {
      // Carpeta ilegible.
    }
    result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  @override
  Future<Project?> loadProject(String id) async {
    final file = await _fileFor(id);
    if (!await file.exists()) return null;
    try {
      return Project.fromJson(asMap(jsonDecode(await file.readAsString())));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveProject(Project project) async {
    final file = await _fileFor(project.id);
    await file.writeAsString(jsonEncode(project.toJson()), flush: true);
  }

  @override
  Future<void> deleteProject(String id) async {
    final file = await _fileFor(id);
    if (await file.exists()) await file.delete();
    if (await lastOpenedId() == id) await setLastOpenedId(null);
  }

  @override
  Future<String?> lastOpenedId() async {
    final file = await _lastFile();
    if (!await file.exists()) return null;
    final id = (await file.readAsString()).trim();
    return id.isEmpty ? null : id;
  }

  @override
  Future<void> setLastOpenedId(String? id) async {
    final file = await _lastFile();
    if (id == null) {
      if (await file.exists()) await file.delete();
    } else {
      await file.writeAsString(id, flush: true);
    }
  }
}
