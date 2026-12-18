import 'package:flutter/material.dart';

import '../features/ai/ai_page.dart';
import '../features/ai/ai_settings_dialog.dart';
import '../features/editor/editor_controller.dart';
import '../features/editor/editor_page.dart';
import '../features/projects/projects_page.dart';
import '../features/studio/studio_page.dart';
import 'snack.dart';
import 'theme.dart';

/// Estructura principal de la app: barra superior con Probar/Detener, guardado,
/// proyectos y ajustes de IA; navegación entre Editor, Estudio y Asistente IA
/// (rail en escritorio, barra inferior en móvil).
class EditorShell extends StatefulWidget {
  const EditorShell({super.key, required this.controller});

  final EditorController controller;

  @override
  State<EditorShell> createState() => _EditorShellState();
}

class _EditorShellState extends State<EditorShell> {
  int _index = 0;

  void _go(int i) {
    if (_index == i) return;
    setState(() => _index = i);
  }

  Future<void> _toggleRun(EditorController c) async {
    if (c.runtime.running) {
      c.runtime.stop();
      return;
    }
    final actors = c.scene?.actors ?? const [];
    if (actors.isEmpty) {
      showAppSnack(context, 'Añade al menos un objeto en la pestaña Escenario antes de probar.');
      _go(0);
      return;
    }
    if (c.hasUnsavedChanges) await c.saveNow();
    c.runtime.start();
  }

  Future<void> _openProjects(EditorController c) async {
    if (c.runtime.running) c.runtime.stop();
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProjectsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final width = MediaQuery.sizeOf(context).width;
        final wide = width >= 900;
        final running = c.runtime.running;
        final project = c.project;

        final body = IndexedStack(
          index: _index,
          children: [
            const EditorPage(),
            StudioPage(key: ValueKey('studio_${project?.id ?? 'none'}')),
            const AiPage(),
          ],
        );

        return Scaffold(
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            leadingWidth: 52,
            leading: Center(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF4C97FF), Color(0xFF9966FF)]),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(Icons.extension_rounded, color: Colors.white, size: 20),
              ),
            ),
            titleSpacing: 4,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('BlockForge AI', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, letterSpacing: 0.1)),
                Row(
                  children: [
                    Icon(
                      c.hasUnsavedChanges ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
                      size: 12,
                      color: c.hasUnsavedChanges ? AppColors.warning : AppColors.success,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${project?.name ?? 'Sin proyecto'} · ${c.statusMessage}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.textDim, fontSize: 11, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FilledButton.icon(
                  onPressed: () => _toggleRun(c),
                  icon: Icon(running ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 19),
                  label: Text(running ? 'Detener' : 'Probar', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                  style: FilledButton.styleFrom(
                    backgroundColor: running ? AppColors.danger : AppColors.success,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ),
              IconButton(
                tooltip: c.hasUnsavedChanges ? 'Guardar ahora' : 'Guardado (${c.statusMessage})',
                icon: Icon(
                  c.hasUnsavedChanges ? Icons.save_outlined : Icons.check_circle_outline,
                  color: c.hasUnsavedChanges ? AppColors.warning : AppColors.success,
                ),
                onPressed: () async {
                  await c.saveNow();
                  if (context.mounted) showAppSnack(context, 'Proyecto guardado');
                },
              ),
              IconButton(
                tooltip: 'Proyectos',
                icon: const Icon(Icons.folder_open_outlined),
                onPressed: () => _openProjects(c),
              ),
              IconButton(
                tooltip: 'Ajustes de IA',
                icon: Icon(Icons.key_outlined, color: c.aiSettings.isConfigured ? AppColors.text : AppColors.textDim),
                onPressed: () => showAiSettingsDialog(context, c),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NavigationRail(
                      selectedIndex: _index,
                      onDestinationSelected: _go,
                      backgroundColor: AppColors.surface,
                      indicatorColor: AppColors.accent.withAlpha(60),
                      selectedIconTheme: const IconThemeData(color: AppColors.accent),
                      unselectedIconTheme: const IconThemeData(color: AppColors.textDim),
                      selectedLabelTextStyle: const TextStyle(color: AppColors.accent, fontSize: 11.5, fontWeight: FontWeight.w800),
                      unselectedLabelTextStyle: const TextStyle(color: AppColors.textDim, fontSize: 11.5, fontWeight: FontWeight.w600),
                      labelType: width >= 1120 ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                      extended: width >= 1120,
                      minWidth: 72,
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.dashboard_customize_outlined),
                          selectedIcon: Icon(Icons.dashboard_customize),
                          label: Text('Editor'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.brush_outlined),
                          selectedIcon: Icon(Icons.brush),
                          label: Text('Estudio'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.auto_awesome_outlined),
                          selectedIcon: Icon(Icons.auto_awesome),
                          label: Text('IA'),
                        ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                )
              : body,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: _go,
                  height: 64,
                  backgroundColor: AppColors.surface,
                  indicatorColor: AppColors.accent.withAlpha(60),
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.dashboard_customize_outlined), selectedIcon: Icon(Icons.dashboard_customize, color: AppColors.accent), label: 'Editor'),
                    NavigationDestination(icon: Icon(Icons.brush_outlined), selectedIcon: Icon(Icons.brush, color: AppColors.accent), label: 'Estudio'),
                    NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), selectedIcon: Icon(Icons.auto_awesome, color: AppColors.accent), label: 'IA'),
                  ],
                ),
        );
      },
    );
  }
}
