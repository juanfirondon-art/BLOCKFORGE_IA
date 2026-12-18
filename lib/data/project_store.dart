import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/json_utils.dart';
import 'models/project.dart';

/// Contrato de persistencia de proyectos. La app usa [FileProjectStore] en
/// Android/iOS/escritorio y [SharedPrefsProjectStore] en web (o como respaldo).
abstract class ProjectStore {
  Future<List<Project>> listProjects();
  Future<Project?> loadProject(String id);
  Future<void> saveProject(Project project);
  Future<void> deleteProject(String id);
  Future<String?> lastOpenedId();
  Future<void> setLastOpenedId(String? id);
}

/// Implementación usando SharedPreferences: funciona en todas las plataformas
/// (en web se respalda en localStorage). Adecuada para proyectos pequeños.
class SharedPrefsProjectStore implements ProjectStore {
  static const String _idsKey = 'bf.projectIds';
  static const String _lastKey = 'bf.lastOpened';
  static String _projectKey(String id) => 'bf.project.$id';

  @override
  Future<List<Project>> listProjects() async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_idsKey) ?? const <String>[];
    final result = <Project>[];
    for (final id in ids) {
      final raw = prefs.getString(_projectKey(id));
      if (raw == null) continue;
      try {
        result.add(Project.fromJson(asMap(jsonDecode(raw))));
      } catch (_) {
        // Proyecto corrupto: se omite de la lista.
      }
    }
    result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  @override
  Future<Project?> loadProject(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_projectKey(id));
    if (raw == null) return null;
    try {
      return Project.fromJson(asMap(jsonDecode(raw)));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveProject(Project project) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_idsKey) ?? <String>[];
    if (!ids.contains(project.id)) {
      ids.add(project.id);
      await prefs.setStringList(_idsKey, ids);
    }
    await prefs.setString(_projectKey(project.id), jsonEncode(project.toJson()));
  }

  @override
  Future<void> deleteProject(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_idsKey) ?? <String>[];
    ids.remove(id);
    await prefs.setStringList(_idsKey, ids);
    await prefs.remove(_projectKey(id));
    if (prefs.getString(_lastKey) == id) await prefs.remove(_lastKey);
  }

  @override
  Future<String?> lastOpenedId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastKey);
  }

  @override
  Future<void> setLastOpenedId(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove(_lastKey);
    } else {
      await prefs.setString(_lastKey, id);
    }
  }
}

/// Implementación en memoria (tests).
class InMemoryProjectStore implements ProjectStore {
  final Map<String, String> _projects = <String, String>{};
  String? _last;

  @override
  Future<List<Project>> listProjects() async {
    final result = <Project>[];
    for (final raw in _projects.values) {
      result.add(Project.fromJson(asMap(jsonDecode(raw))));
    }
    result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  @override
  Future<Project?> loadProject(String id) async {
    final raw = _projects[id];
    if (raw == null) return null;
    return Project.fromJson(asMap(jsonDecode(raw)));
  }

  @override
  Future<void> saveProject(Project project) async {
    _projects[project.id] = jsonEncode(project.toJson());
  }

  @override
  Future<void> deleteProject(String id) async {
    _projects.remove(id);
    if (_last == id) _last = null;
  }

  @override
  Future<String?> lastOpenedId() async => _last;

  @override
  Future<void> setLastOpenedId(String? id) async => _last = id;
}
