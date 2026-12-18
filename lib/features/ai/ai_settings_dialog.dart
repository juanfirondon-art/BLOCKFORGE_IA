import 'package:flutter/material.dart';

import '../../app/snack.dart';
import '../../app/theme.dart';
import '../editor/editor_controller.dart';
import 'ai_settings.dart';

/// Diálogo de configuración del proveedor de IA (compatible con OpenAI).
Future<void> showAiSettingsDialog(BuildContext context, EditorController controller) async {
  final current = controller.aiSettings;
  final baseCtrl = TextEditingController(text: current.baseUrl);
  final keyCtrl = TextEditingController(text: current.apiKey);
  final chatCtrl = TextEditingController(text: current.chatModel);
  final imageCtrl = TextEditingController(text: current.imageModel);
  var obscure = true;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.key_outlined, color: AppColors.accent),
            SizedBox(width: 8),
            Expanded(child: Text('Ajustes de IA')),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'BlockForge usa una API compatible con OpenAI: Chat Completions para crear bloques y Images Generations para sprites.',
                  style: TextStyle(color: AppColors.textDim, fontSize: 12.5, height: 1.35),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: baseCtrl,
                  decoration: const InputDecoration(
                    labelText: 'URL base',
                    hintText: 'https://api.openai.com/v1',
                    helperText: 'En producción apunta a tu backend proxy (backend/)',
                  ),
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: keyCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Clave API',
                    hintText: 'sk-…',
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 19),
                      tooltip: obscure ? 'Mostrar clave' : 'Ocultar clave',
                      onPressed: () => setLocal(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: chatCtrl,
                  decoration: const InputDecoration(labelText: 'Modelo de chat (bloques)', hintText: 'gpt-4o-mini'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: imageCtrl,
                  decoration: const InputDecoration(labelText: 'Modelo de imágenes (sprites)', hintText: 'gpt-image-1'),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2A220F),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF7A5B16)),
                  ),
                  child: const Text(
                    'Aviso: en el MVP la clave se guarda en el dispositivo. Para publicar la app usa el proxy incluido en backend/ y deja la clave solo en el servidor.',
                    style: TextStyle(color: Color(0xFFFDE68A), fontSize: 11.5, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton.icon(
            icon: const Icon(Icons.save_outlined, size: 17),
            label: const Text('Guardar'),
            onPressed: () async {
              await controller.updateAiSettings(AiSettings(
                baseUrl: baseCtrl.text.trim(),
                apiKey: keyCtrl.text.trim(),
                chatModel: chatCtrl.text.trim(),
                imageModel: imageCtrl.text.trim(),
              ));
              if (ctx.mounted) {
                Navigator.pop(ctx);
                showAppSnack(context, controller.aiSettings.isConfigured ? 'Ajustes de IA guardados' : 'Ajustes guardados (falta la clave API)');
              }
            },
          ),
        ],
      ),
    ),
  );
  baseCtrl.dispose();
  keyCtrl.dispose();
  chatCtrl.dispose();
  imageCtrl.dispose();
}
