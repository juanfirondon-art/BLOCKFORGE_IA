import 'package:flutter/widgets.dart';

import '../features/editor/editor_controller.dart';

/// Expone el [EditorController] por el árbol de widgets. Quien llama a [of]
/// se reconstruye automáticamente cuando el controlador notifica cambios.
class EditorScope extends InheritedNotifier<EditorController> {
  const EditorScope({super.key, required EditorController controller, required super.child})
      : super(notifier: controller);

  static EditorController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<EditorScope>();
    assert(scope != null, 'EditorScope no encontrado en el árbol de widgets');
    return scope!.notifier!;
  }
}
