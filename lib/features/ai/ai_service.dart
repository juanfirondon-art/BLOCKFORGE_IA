import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/utils/json_utils.dart';
import '../../core/utils/png_codec.dart';
import '../../data/models/block.dart';
import '../../data/models/custom_block.dart';
import '../../data/models/project.dart';
import 'ai_prompts.dart';
import 'ai_settings.dart';
import 'custom_block_parser.dart';

class AiException implements Exception {
  AiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class GeneratedSprite {
  GeneratedSprite({required this.pngBase64, required this.width, required this.height});

  final String pngBase64;
  final int width;
  final int height;
}

/// Cliente de IA compatible con la API de OpenAI:
/// - Chat Completions con `response_format: json_object` → bloques JSON.
/// - Images Generations → sprites PNG en base64.
///
/// La clave se envía desde el cliente solo para el MVP. En producción usa un
/// backend proxy (ver `backend/`) poniendo aquí su URL base.
class AiService {
  AiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const int _maxAttempts = 2;

  // ───────────────────────── Bloques personalizados ─────────────────────────

  Future<CustomBlockDef> generateCustomBlock({
    required String description,
    required Project project,
    required AiSettings settings,
    void Function(String status)? onStatus,
  }) async {
    if (!settings.isConfigured) {
      throw AiException('Configura el proveedor de IA en Ajustes (clave API y URL base).');
    }
    final messages = AiPrompts.buildCustomBlockMessages(description: description, project: project);
    var lastErrors = <String>[];

    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      onStatus?.call(attempt == 0
          ? 'La IA está diseñando el bloque…'
          : 'Corrigiendo la propuesta con los errores detectados…');
      final content = await _chat(messages, settings);
      final json = _extractJsonObject(content);
      if (json == null) {
        lastErrors = ['La respuesta no contenía un objeto JSON válido.'];
        messages.add({'role': 'assistant', 'content': content});
        messages.add({
          'role': 'user',
          'content': 'Tu respuesta no era un objeto JSON válido. Devuelve SOLO el objeto JSON del bloque.',
        });
        continue;
      }
      try {
        final id = newId('cb');
        final parsed = CustomBlockParser.parse(project, json, selfId: id);
        return CustomBlockDef(
          id: id,
          name: _uniqueName(project, parsed.name),
          description: parsed.description.isEmpty
              ? 'Bloque creado por IA: ${description.trim()}'
              : parsed.description,
          params: parsed.params,
          body: parsed.body,
          createdBy: 'ai',
        );
      } on BlockFormatException catch (e) {
        lastErrors = e.errors;
        messages.add({'role': 'assistant', 'content': content});
        messages.add({
          'role': 'user',
          'content': 'Tu propuesta tenía estos errores:\n- ${e.errors.join('\n- ')}\n'
              'Corrige TODO y devuelve únicamente el objeto JSON completo y válido.',
        });
      }
    }
    throw AiException('La IA no generó un bloque válido.\n- ${lastErrors.join('\n- ')}');
  }

  // ───────────────────────── Sprites ─────────────────────────

  Future<GeneratedSprite> generateSprite({
    required String description,
    required AiSettings settings,
    void Function(String status)? onStatus,
  }) async {
    if (!settings.isConfigured) {
      throw AiException('Configura el proveedor de IA en Ajustes (clave API y URL base).');
    }
    onStatus?.call('Generando sprite con IA…');
    final model = settings.imageModel.trim().isEmpty ? 'gpt-image-1' : settings.imageModel.trim();
    final payload = <String, dynamic>{
      'model': model,
      'prompt': AiPrompts.spritePrompt(description),
      'n': 1,
    };
    if (model.startsWith('gpt-image')) {
      payload.addAll({'size': '1024x1024', 'background': 'transparent', 'output_format': 'png'});
    } else if (model.startsWith('dall-e')) {
      payload.addAll({'size': '1024x1024', 'response_format': 'b64_json'});
    }

    http.Response res;
    try {
      res = await _client
          .post(_endpoint(settings, '/images/generations'), headers: _headers(settings), body: jsonEncode(payload))
          .timeout(const Duration(seconds: 180));
    } on TimeoutException {
      throw AiException('La generación de la imagen tardó demasiado (timeout).');
    } on AiException {
      rethrow;
    } catch (e) {
      throw AiException('No se pudo conectar con el generador de imágenes: $e');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AiException('Error del generador de imágenes (${res.statusCode}): ${_errorMessage(res)}');
    }

    Map<String, dynamic> decoded;
    try {
      decoded = asMap(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (_) {
      throw AiException('El generador de imágenes devolvió una respuesta ilegible.');
    }
    final data = asList(decoded['data']);
    if (data.isEmpty) throw AiException('El generador no devolvió ninguna imagen.');
    final first = asMap(data.first);

    String? b64;
    if (first['b64_json'] is String && (first['b64_json'] as String).isNotEmpty) {
      b64 = first['b64_json'] as String;
    } else if (first['url'] is String && (first['url'] as String).isNotEmpty) {
      b64 = await _downloadAsBase64(first['url'] as String);
    }
    if (b64 == null || b64.isEmpty) {
      throw AiException('El generador no devolvió datos de imagen (b64_json o url).');
    }

    onStatus?.call('Optimizando el sprite…');
    final small = await downscalePngBase64(b64, maxSide: 128);
    var width = 64;
    var height = 64;
    try {
      final img = await decodePngBytes(base64Decode(small));
      width = img.width;
      height = img.height;
      img.dispose();
    } catch (_) {
      // Si no se puede medir, se conservan dimensiones por defecto.
    }
    return GeneratedSprite(pngBase64: small, width: width, height: height);
  }

  // ───────────────────────── HTTP ─────────────────────────

  Future<String> _chat(List<Map<String, String>> messages, AiSettings settings, {bool jsonMode = true}) async {
    final payload = <String, dynamic>{
      'model': settings.chatModel.trim().isEmpty ? 'gpt-4o-mini' : settings.chatModel.trim(),
      'messages': messages,
      'temperature': 0.2,
    };
    if (jsonMode) payload['response_format'] = {'type': 'json_object'};

    http.Response res;
    try {
      res = await _client
          .post(_endpoint(settings, '/chat/completions'), headers: _headers(settings), body: jsonEncode(payload))
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      throw AiException('Tiempo de espera agotado al llamar al modelo de chat.');
    } on AiException {
      rethrow;
    } catch (e) {
      throw AiException('No se pudo conectar con el proveedor de IA: $e');
    }
    if (res.statusCode == 400 && jsonMode && _bodyText(res).contains('response_format')) {
      // Algunos proveedores compatibles no soportan JSON mode: se reintenta sin él.
      return _chat(messages, settings, jsonMode: false);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AiException('Error del proveedor de IA (${res.statusCode}): ${_errorMessage(res)}');
    }
    Map<String, dynamic> decoded;
    try {
      decoded = asMap(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (_) {
      throw AiException('El proveedor devolvió una respuesta ilegible.');
    }
    final choices = asList(decoded['choices']);
    if (choices.isEmpty) throw AiException('El proveedor no devolvió opciones de respuesta.');
    final message = asMap(asMap(choices.first)['message']);
    return _contentToText(message['content']);
  }

  Future<String> _downloadAsBase64(String url) async {
    try {
      final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 90));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw AiException('No se pudo descargar la imagen generada (${res.statusCode}).');
      }
      return base64Encode(res.bodyBytes);
    } on TimeoutException {
      throw AiException('Tiempo de espera agotado al descargar la imagen.');
    }
  }

  Uri _endpoint(AiSettings settings, String path) {
    final base = settings.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base$path');
  }

  Map<String, String> _headers(AiSettings settings) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${settings.apiKey.trim()}',
      };

  String _bodyText(http.Response res) {
    try {
      return utf8.decode(res.bodyBytes, allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  String _errorMessage(http.Response res) {
    final text = _bodyText(res);
    try {
      final decoded = asMap(jsonDecode(text));
      final err = decoded['error'];
      if (err is Map && err['message'] != null) return err['message'].toString();
      if (err is String) return err;
    } catch (_) {
      // No es JSON: se usa el texto plano.
    }
    return text.length > 300 ? '${text.substring(0, 300)}…' : (text.isEmpty ? 'sin detalle' : text);
  }

  static String _contentToText(dynamic content) {
    if (content == null) return '';
    if (content is String) return content;
    if (content is List) {
      final buffer = StringBuffer();
      for (final part in content) {
        if (part is String) {
          buffer.write(part);
        } else if (part is Map) {
          final t = part['text'];
          if (t is String) {
            buffer.write(t);
          } else if (t is Map) {
            buffer.write(asString(t['value']));
          }
        }
      }
      return buffer.toString();
    }
    return content.toString();
  }

  static Map<String, dynamic>? _extractJsonObject(String content) {
    var text = content.trim();
    if (text.startsWith('```')) {
      text = text.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      if (text.endsWith('```')) text = text.substring(0, text.length - 3);
      text = text.trim();
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return asMap(decoded);
    } catch (_) {
      // Se intenta extraer el objeto contenido entre llaves.
    }
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        final decoded = jsonDecode(text.substring(start, end + 1));
        if (decoded is Map) return asMap(decoded);
      } catch (_) {
        // JSON inválido.
      }
    }
    return null;
  }

  static String _uniqueName(Project project, String base) {
    bool taken(String n) => project.customBlocks.any((c) => c.name.toLowerCase() == n.toLowerCase());
    if (!taken(base)) return base;
    for (var i = 2; i < 100; i++) {
      final candidate = '$base $i';
      if (!taken(candidate)) return candidate;
    }
    return base;
  }
}
