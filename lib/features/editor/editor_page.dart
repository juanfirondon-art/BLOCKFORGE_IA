import 'package:flutter/material.dart';

import '../../app/editor_scope.dart';
import '../../app/theme.dart';
import 'editor_controller.dart';
import 'widgets/actors_panel.dart';
import 'widgets/palette_panel.dart';
import 'widgets/properties_panel.dart';
import 'widgets/stage_panel.dart';
import 'widgets/workspace_panel.dart';

/// Editor principal. En pantallas anchas (PC) muestra todos los paneles a la
/// vez; en móvil usa pestañas deslizables con controles grandes.
class EditorPage extends StatelessWidget {
  const EditorPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = EditorScope.of(context);
    if (c.project == null) {
      return const Center(child: Text('No hay ningún proyecto abierto.'));
    }
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    return wide ? _DesktopEditor(controller: c) : _MobileEditor(controller: c);
  }
}

class _DesktopEditor extends StatelessWidget {
  const _DesktopEditor({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 380,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StagePanel(controller: controller),
                const SizedBox(height: 16),
                ActorsPanel(controller: controller),
                const SizedBox(height: 16),
                PropertiesPanel(controller: controller),
              ],
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Container(
          width: 232,
          color: AppColors.surface,
          child: PalettePanel(controller: controller),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: WorkspacePanel(controller: controller)),
      ],
    );
  }
}

class _MobileEditor extends StatefulWidget {
  const _MobileEditor({required this.controller});

  final EditorController controller;

  @override
  State<_MobileEditor> createState() => _MobileEditorState();
}

class _MobileEditorState extends State<_MobileEditor> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Column(
      children: [
        Material(
          color: AppColors.surface,
          child: TabBar(
            controller: _tabs,
            labelColor: AppColors.text,
            unselectedLabelColor: AppColors.textDim,
            indicatorColor: AppColors.accent,
            indicatorWeight: 3,
            labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            tabs: const [
              Tab(height: 48, icon: Icon(Icons.smart_display_outlined, size: 20), text: 'Escenario'),
              Tab(height: 48, icon: Icon(Icons.extension_outlined, size: 20), text: 'Bloques'),
              Tab(height: 48, icon: Icon(Icons.tune, size: 20), text: 'Propiedades'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StagePanel(controller: c),
                    const SizedBox(height: 16),
                    ActorsPanel(controller: c),
                    const SizedBox(height: 12),
                    const Text(
                      'Consejo: toca un objeto para seleccionarlo. En la pestaña Bloques lo programas; en Propiedades ajustas su posición, tamaño y variables.',
                      style: TextStyle(color: AppColors.textDim, fontSize: 11.5, height: 1.35),
                    ),
                  ],
                ),
              ),
              Column(
                children: [
                  _MobileActorStrip(controller: c),
                  const Divider(height: 1),
                  SizedBox(
                    height: 186,
                    child: PalettePanel(controller: c, horizontal: true),
                  ),
                  const Divider(height: 1),
                  Expanded(child: WorkspacePanel(controller: c)),
                ],
              ),
              SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                child: PropertiesPanel(controller: c),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MobileActorStrip extends StatelessWidget {
  const _MobileActorStrip({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final actors = controller.scene?.actors ?? const [];
    return Container(
      height: 50,
      color: AppColors.surface,
      child: actors.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Sin objetos: añádelos en la pestaña Escenario.', style: TextStyle(color: AppColors.textDim, fontSize: 12)),
              ),
            )
          : ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              itemCount: actors.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final a = actors[i];
                final selected = a.id == controller.selectedActorId;
                return ChoiceChip(
                  label: Text(a.name),
                  selected: selected,
                  showCheckmark: false,
                  onSelected: (_) => controller.selectActor(a.id),
                  selectedColor: AppColors.accent,
                  backgroundColor: AppColors.surfaceHigh,
                  side: BorderSide(color: selected ? AppColors.accent : AppColors.border),
                  labelStyle: TextStyle(color: selected ? Colors.white : AppColors.textDim, fontSize: 12.5, fontWeight: FontWeight.w700),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                );
              },
            ),
    );
  }
}
