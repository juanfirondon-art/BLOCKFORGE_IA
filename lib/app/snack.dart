import 'package:flutter/material.dart';

/// Muestra un SnackBar flotante y silencioso con el mensaje indicado.
void showAppSnack(BuildContext context, String message) {
  if (message.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
    ),
  );
}
