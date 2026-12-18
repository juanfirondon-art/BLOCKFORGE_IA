import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../data/models/scene.dart';
import '../../../engine/runtime/values.dart';
import '../editor_controller.dart';
import 'stage_view.dart';

/// Panel del escenario: vista previa en vivo + variables de la escena.
class StagePanel extends StatelessWidget {
  const StagePanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final running = c.runtime.running;
    final vars = c.scene?.variables ?? const <VariableDef>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.smart_display_outlined, size: 18, color: AppColors.textDim),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                running ? 'Escenario · en vivo' : 'Escenario',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
            if (running)
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: AppColors.success),
                  SizedBox(width: 5),
                  Text('EN EJECUCIÓN', style: TextStyle(color: AppColors.success, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: running ? AppColors.success.withAlpha(170) : AppColors.border, width: running ? 1.6 : 1),
          ),
          child: StageView(controller: c),
        ),
        const SizedBox(height: 8),
        if (vars.isNotEmpty)
          AnimatedBuilder(
            animation: c.runtime,
            builder: (context, _) => Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in vars)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${v.name}: ', style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
                        Text(
                          valueToText(running ? (c.runtime.variables[v.name] ?? v.value) : v.value),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFFFFB020)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Text(
          running
              ? 'Controles: flechas / WASD, D-pad en pantalla y barra espaciadora como acción.'
              : 'Pulsa ▶ Probar para ejecutar. El escenario usa origen en el centro: x hacia la derecha, y hacia arriba.',
          style: const TextStyle(color: AppColors.textDim, fontSize: 11.5, height: 1.3),
        ),
      ],
    );
  }
}
