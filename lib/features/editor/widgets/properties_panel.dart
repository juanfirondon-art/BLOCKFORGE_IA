import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../data/models/project.dart';
import '../../../data/models/scene.dart';
import '../../../engine/runtime/values.dart';
import '../editor_controller.dart';

const List<String> _kBackgrounds = [
  '#0B1220',
  '#0F2A1E',
  '#1E1B4B',
  '#2A1030',
  '#0B2545',
  '#3B1F0B',
  '#111827',
  '#1A1A2E',
];

/// Panel de propiedades: objeto seleccionado, variables de escena y ajustes
/// básicos del escenario.
class PropertiesPanel extends StatelessWidget {
  const PropertiesPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.project;
    final s = c.scene;
    if (p == null || s == null) return const SizedBox.shrink();
    final actor = c.selectedActor;
    final enabled = !c.runtime.running;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Icon(Icons.tune, size: 18, color: AppColors.textDim),
            SizedBox(width: 6),
            Text('Propiedades', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ],
        ),
        const SizedBox(height: 8),
        if (actor == null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _panelDecoration(),
            child: const Text(
              'Selecciona un objeto para editar su nombre, sprite, posición, dirección y tamaño.',
              style: TextStyle(color: AppColors.textDim, fontSize: 12, height: 1.35),
            ),
          )
        else
          _ActorCard(controller: c, project: p, actor: actor, enabled: enabled),
        const SizedBox(height: 12),
        _VariablesCard(controller: c, scene: s, enabled: enabled),
        const SizedBox(height: 12),
        _StageCard(controller: c, project: p, enabled: enabled),
      ],
    );
  }
}

BoxDecoration _panelDecoration() => BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    );

class _ActorCard extends StatelessWidget {
  const _ActorCard({required this.controller, required this.project, required this.actor, required this.enabled});

  final EditorController controller;
  final Project project;
  final Actor actor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final spriteOptions = <_Opt<String>>[
      for (final sp in project.sprites) _Opt<String>(sp.id, sp.name),
      if (project.sprites.every((sp) => sp.id != actor.spriteId))
        _Opt<String>(actor.spriteId, actor.spriteId.isEmpty ? '(sin sprite)' : 'Sprite no encontrado'),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 12),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.smart_toy_outlined, size: 16, color: AppColors.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(actor.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                tooltip: 'Eliminar objeto',
                color: AppColors.textDim,
                visualDensity: VisualDensity.compact,
                onPressed: enabled ? () => _confirmDelete(context) : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          TextFormField(
            key: ValueKey('act_${actor.id}_name'),
            initialValue: actor.name,
            enabled: enabled,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(labelText: 'Nombre'),
            onChanged: (v) => c.updateActor(actor.id, (a) => a.name = v),
          ),
          const SizedBox(height: 8),
          _DropdownField<String>(
            label: 'Sprite',
            value: actor.spriteId,
            items: spriteOptions,
            enabled: enabled,
            onChanged: (v) => c.updateActor(actor.id, (a) => a.spriteId = v),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _NumField(key: ValueKey('act_${actor.id}_x'), label: 'x', value: actor.x, enabled: enabled, onChanged: (v) => c.updateActor(actor.id, (a) => a.x = v))),
              const SizedBox(width: 6),
              Expanded(child: _NumField(key: ValueKey('act_${actor.id}_y'), label: 'y', value: actor.y, enabled: enabled, onChanged: (v) => c.updateActor(actor.id, (a) => a.y = v))),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _NumField(key: ValueKey('act_${actor.id}_dir'), label: 'dirección °', value: actor.direction, enabled: enabled, onChanged: (v) => c.updateActor(actor.id, (a) => a.direction = v))),
              const SizedBox(width: 6),
              Expanded(child: _NumField(key: ValueKey('act_${actor.id}_size'), label: 'tamaño', value: actor.size, enabled: enabled, onChanged: (v) => c.updateActor(actor.id, (a) => a.size = v.clamp(4, 400).toDouble()))),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Expanded(child: Text('Visible al iniciar', style: TextStyle(fontSize: 12.5))),
              Switch(
                value: actor.visible,
                onChanged: enabled ? (v) => c.updateActor(actor.id, (a) => a.visible = v) : null,
              ),
            ],
          ),
          Text(
            '${actor.scripts.length} ${actor.scripts.length == 1 ? 'script' : 'scripts'} · ${actor.tags.isEmpty ? 'sin etiquetas' : actor.tags.join(', ')}',
            style: const TextStyle(color: AppColors.textDim, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('¿Eliminar "${actor.name}"?'),
        content: Text(
          actor.scripts.isEmpty
              ? 'El objeto se quitará del escenario.'
              : 'Se quitará del escenario junto con sus ${actor.scripts.length} script(s) y las referencias hacia él.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true) controller.removeActor(actor.id);
  }
}

class _VariablesCard extends StatelessWidget {
  const _VariablesCard({required this.controller, required this.scene, required this.enabled});

  final EditorController controller;
  final Scene scene;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 10),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.data_object, size: 16, color: Color(0xFFFF8C1A)),
              const SizedBox(width: 6),
              const Expanded(
                child: Text('Variables de la escena', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ),
              TextButton.icon(
                onPressed: enabled ? () => c.addVariable() : null,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Añadir'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (scene.variables.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 4, right: 6),
              child: Text(
                'Sin variables. Añade una (por ejemplo "puntos") para llevar la puntuación.',
                style: TextStyle(color: AppColors.textDim, fontSize: 12, height: 1.3),
              ),
            )
          else
            for (final v in scene.variables)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(v.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 92,
                      child: _VarValueField(
                        key: ValueKey('var_${v.id}'),
                        value: v.value,
                        enabled: enabled,
                        onChanged: (val) => c.setVariableValue(v.id, val),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      tooltip: 'Eliminar variable',
                      color: AppColors.textDim,
                      visualDensity: VisualDensity.compact,
                      onPressed: enabled ? () => c.removeVariable(v.id) : null,
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({required this.controller, required this.project, required this.enabled});

  final EditorController controller;
  final Project project;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final stage = project.settings.stage;
    final current = stage.background.toUpperCase();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.landscape_outlined, size: 16, color: AppColors.textDim),
              const SizedBox(width: 6),
              const Expanded(child: Text('Escenario', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
              Text('${valueToText(stage.width)} × ${valueToText(stage.height)}', style: const TextStyle(color: AppColors.textDim, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('Fondo', style: TextStyle(color: AppColors.textDim, fontSize: 12)),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final hex in _kBackgrounds)
                      GestureDetector(
                        onTap: enabled
                            ? () {
                                stage.background = hex;
                                c.markDirty(refreshRuntime: true);
                              }
                            : null,
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: AppColors.fromHex(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: current == hex ? AppColors.accent : AppColors.border,
                              width: current == hex ? 3 : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Limitar objetos al escenario', style: TextStyle(fontSize: 13)),
            value: stage.fencing,
            onChanged: enabled
                ? (v) {
                    stage.fencing = v;
                    c.markDirty(refreshRuntime: true);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

class _Opt<T> {
  const _Opt(this.value, this.label);
  final T value;
  final String label;
}

class _DropdownField<T> extends StatelessWidget {
  const _DropdownField({
    required this.label,
    required this.value,
    required this.items,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<_Opt<T>> items;
  final bool enabled;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    var currentLabel = '—';
    for (final o in items) {
      if (o.value == value) {
        currentLabel = o.label;
        break;
      }
    }
    return PopupMenuButton<T>(
      enabled: enabled && items.isNotEmpty,
      tooltip: 'Cambiar $label',
      position: PopupMenuPosition.under,
      color: const Color(0xFF1B2740),
      onSelected: onChanged,
      itemBuilder: (ctx) => [
        for (final o in items)
          PopupMenuItem<T>(
            value: o.value,
            height: 38,
            child: Text(o.label, style: const TextStyle(color: AppColors.text, fontSize: 13)),
          ),
      ],
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: enabled,
          suffixIcon: const Icon(Icons.arrow_drop_down, size: 20),
          suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        ),
        child: Text(currentLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _NumField extends StatelessWidget {
  const _NumField({super.key, required this.label, required this.value, required this.enabled, required this.onChanged});

  final String label;
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = value == value.roundToDouble() ? value.round().toString() : value.toStringAsFixed(2);
    return TextFormField(
      initialValue: text,
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9\-\.,]'))],
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(labelText: label),
      onChanged: (raw) {
        final v = double.tryParse(raw.trim().replaceAll(',', '.'));
        if (v != null && v.isFinite) onChanged(v);
      },
    );
  }
}

class _VarValueField extends StatelessWidget {
  const _VarValueField({super.key, required this.value, required this.enabled, required this.onChanged});

  final dynamic value;
  final bool enabled;
  final ValueChanged<dynamic> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      initialValue: valueToText(value),
      enabled: enabled,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      decoration: const InputDecoration(labelText: 'valor'),
      onChanged: (raw) {
        final t = raw.trim();
        final n = num.tryParse(t);
        if (n != null) {
          onChanged(n);
        } else {
          onChanged(raw);
        }
      },
    );
  }
}
