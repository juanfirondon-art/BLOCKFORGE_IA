import 'package:shared_preferences/shared_preferences.dart';

/// Configuración del proveedor de IA compatible con la API de OpenAI
/// (`/chat/completions` y `/images/generations`).
///
/// En producción la clave NO debe viajar en el cliente: apunta [baseUrl] a tu
/// propio backend proxy (ver `backend/`), que es quien guarda la clave.
class AiSettings {
  AiSettings({
    this.baseUrl = 'https://api.openai.com/v1',
    this.apiKey = '',
    this.chatModel = 'gpt-4o-mini',
    this.imageModel = 'gpt-image-1',
  });

  String baseUrl;
  String apiKey;
  String chatModel;
  String imageModel;

  bool get isConfigured => apiKey.trim().isNotEmpty && baseUrl.trim().isNotEmpty;

  AiSettings copyWith({String? baseUrl, String? apiKey, String? chatModel, String? imageModel}) => AiSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        chatModel: chatModel ?? this.chatModel,
        imageModel: imageModel ?? this.imageModel,
      );

  static const String _kBaseUrl = 'bf.ai.baseUrl';
  static const String _kApiKey = 'bf.ai.apiKey';
  static const String _kChatModel = 'bf.ai.chatModel';
  static const String _kImageModel = 'bf.ai.imageModel';

  static Future<AiSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final defaults = AiSettings();
    return AiSettings(
      baseUrl: prefs.getString(_kBaseUrl) ?? defaults.baseUrl,
      apiKey: prefs.getString(_kApiKey) ?? '',
      chatModel: prefs.getString(_kChatModel) ?? defaults.chatModel,
      imageModel: prefs.getString(_kImageModel) ?? defaults.imageModel,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBaseUrl, baseUrl.trim());
    await prefs.setString(_kApiKey, apiKey.trim());
    await prefs.setString(_kChatModel, chatModel.trim());
    await prefs.setString(_kImageModel, imageModel.trim());
  }
}
