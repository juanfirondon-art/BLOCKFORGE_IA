import 'package:flutter/material.dart';

import '../../../app/snack.dart';
import '../../../app/theme.dart';
import '../../../data/models/block.dart';
import '../../../data/models/project.dart';
import '../../../data/models/scene.dart';
import '../../../engine/blocks/block_factory.dart';
import '../block_drag_data.dart';
import '../editor_controller.dart';
import 'block_widget.dart';

/// Lienzo de scripts del objeto seleccionado. Acepta bloques arrastrados desde
/// la paleta (raíz: añade al script seleccionado o crea uno nuevo).
class WorkspacePanel extends StatelessWidget {
  const WorkspacePanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final actor = c.selectedActor;
    final running = c.runtime.running;
    final count = actor?.scripts.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          color: AppColors.surface,
          child: Row(
            children: [
              const Icon(Icons.account_tree_outlined, size: 18, color: AppColors.textDim),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  actor == null ? 'Scripts' : 'Scripts de ${actor.name}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ),
              if (actor != null) Text('$count ${count == 1 ? 'script' : 'scripts'}', style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
            ],
          ),
        ),
        if (running)
          Container(
            width: double.infinity,
            color: const Color(0xFF3B2F12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: const Row(
              children: [
                Icon(Icons.play_circle_outline, size: 16, color: Color(0xFFFBBF24)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ejecutando… pulsa Detener para editar los bloques.',
                    style: TextStyle(color: Color(0xFFFDE68A), fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        Expanded(child: _buildCanvas(context, c, actor)),
      ],
    );
  }

  Widget _buildCanvas(BuildContext context, EditorController c, Actor? actor) {
    final project = c.project;
    if (project == null) return const SizedBox.shrink();
    final running = c.runtime.running;

    return DragTarget<PaletteDragData>(
      onWillAcceptWithDetails: (d) => !running && isStackDrop(project, d.data),
      onAcceptWithDetails: (d) {
        final msg = c.dropOnWorkspace(d.data.type, customId: d.data.customId);
        if (msg != null) showAppSnack(context, msg);
      },
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        if (actor == null) {
          return _placeholder(
            Icons.touch_app_outlined,
            'Sin objeto seleccionado',
            'Añade o selecciona un objeto en la pestaña Escenario para programarlo.',
          );
        }
        if (actor.scripts.isEmpty) {
          return Container(
            decoration: active ? BoxDecoration(border: Border.all(color: AppColors.accent, width: 2)) : null,
            child: _placeholder(
              Icons.drag_indicator_rounded,
              'Arrastra bloques aquí',
              'Arrastra un bloque desde la paleta (o tócalo) y se creará el primer script de "${actor.name}".',
            ),
          );
        }
        return Container(
          decoration: active
              ? BoxDecoration(border: Border.all(color: AppColors.accent.withAlpha(160), width: 2))
              : null,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < actor.scripts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: _ScriptCard(
                      key: ValueKey('script_${actor.id}_${actor.scripts[i].id}'),
                      controller: c,
                      actor: actor,
                      script: actor.scripts[i],
                      index: i,
                      selected: actor.scripts[i].id == c.selectedScriptId,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _placeholder(IconData icon, String title, String subtitle) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: AppColors.textDim),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textDim, fontSize: 12.5, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScriptCard extends StatelessWidget {
  const _ScriptCard({
    super.key,
    required this.controller,
    required this.actor,
    required this.script,
    required this.index,
    required this.selected,
  });

  final EditorController controller;
  final Actor actor;
  final Script script;
  final int index;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final running = c.runtime.running;
    final project = c.project;

    return DragTarget<PaletteDragData>(
      onWillAcceptWithDetails: (d) => !running && project != null && isStackDrop(project, d.data),
      onAcceptWithDetails: (d) {
        if (running || project == null) return;
        script.blocks.add(BlockFactory.create(project, d.data.type, customId: d.data.customId));
        c.selectScript(script.id);
        c.markDirty();
      },
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface.withAlpha(active ? 255 : 215),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? AppColors.accent : (selected ? AppColors.accent.withAlpha(170) : AppColors.border),
              width: active ? 2 : (selected ? 1.5 : 1),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                onTap: () => c.selectScript(script.id),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                  child: Row(
                    children: [
                      Icon(
                        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        size: 14,
                        color: selected ? AppColors.accent : AppColors.textDim,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Script ${index + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selected ? AppColors.text : AppColors.textDim,
                        ),
                      ),
                      const Spacer(),
                      if (script.blocks.length > 1)
                        Text('${script.blocks.length} bloques', style: const TextStyle(fontSize: 11, color: AppColors.textDim)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        tooltip: 'Eliminar script',
                        color: AppColors.textDim,
                        visualDensity: VisualDensity.compact,
                        onPressed: running ? null : () => c.removeScript(actor.id, script.id),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(10),
                child: BlockListEditor(blocks: script.blocks, controller: c),
              ),
            ],
          ),
        );
      },
    );
  }
}
