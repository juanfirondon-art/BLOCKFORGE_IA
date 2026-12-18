import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../data/models/project.dart';
import '../../../data/models/scene.dart';
import '../editor_controller.dart';

/// Lista de objetos (actores) de la escena con selector y botón para añadir.
class ActorsPanel extends StatelessWidget {
  const ActorsPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.project;
    final scene = c.scene;
    if (p == null || scene == null) return const SizedBox.shrink();
    final running = c.runtime.running;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.groups_2_outlined, size: 18, color: AppColors.textDim),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Objetos (${scene.actors.length})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ),
            FilledButton.tonalIcon(
              onPressed: running ? null : () => _showAddActor(context, c, p),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Objeto'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 34),
                textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (scene.actors.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: const Text(
              'Aún no hay objetos. Pulsa "+ Objeto" para añadir un sprite del proyecto al escenario.',
              style: TextStyle(color: AppColors.textDim, fontSize: 12, height: 1.35),
            ),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final actor in scene.actors)
                _ActorChip(controller: c, actor: actor, selected: actor.id == c.selectedActorId),
            ],
          ),
      ],
    );
  }

  Future<void> _showAddActor(BuildContext context, EditorController c, Project p) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Añadir objeto', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text(
                  'Elige el sprite que usará el nuevo objeto. Después podrás programarlo en la pestaña Bloques.',
                  style: TextStyle(color: AppColors.textDim, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                if (p.sprites.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'No hay sprites todavía. Crea uno en la pestaña Estudio o pídele uno a la IA.',
                      style: TextStyle(color: AppColors.textDim, fontSize: 13),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: p.sprites.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final sp = p.sprites[i];
                        return ListTile(
                          tileColor: AppColors.surfaceHigh,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          leading: const Icon(Icons.image_outlined, color: AppColors.accent),
                          title: Text(sp.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          subtitle: Text('${sp.width} × ${sp.height} px', style: const TextStyle(color: AppColors.textDim, fontSize: 11.5)),
                          trailing: const Icon(Icons.add_circle_outline),
                          onTap: () {
                            c.addActor(spriteId: sp.id);
                            Navigator.pop(ctx);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ActorChip extends StatelessWidget {
  const _ActorChip({required this.controller, required this.actor, required this.selected});

  final EditorController controller;
  final Actor actor;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => controller.selectActor(actor.id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent.withAlpha(52) : AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? AppColors.accent : AppColors.border, width: selected ? 1.5 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.smart_toy_outlined, size: 16, color: selected ? AppColors.accent : AppColors.textDim),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: Text(
                actor.name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: selected ? AppColors.text : AppColors.textDim),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
