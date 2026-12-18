import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/editor_scope.dart';
import '../../app/snack.dart';
import '../../app/theme.dart';
import '../../data/models/project.dart';
import '../../data/project_transfer.dart';
import '../editor/editor_controller.dart';

/// Gestor de proyectos: abrir, crear, duplicar, renombrar, eliminar e
/// importar/exportar archivos `.bfai` (JSON de BlockForge).
class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key});

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) EditorScope.of(context).refreshProjects();
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showAppSnack(context, 'Error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = EditorScope.of(context);
    final projects = c.projects;
    final currentId = c.project?.id;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Proyectos', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton.icon(
            onPressed: _busy ? null : () => _importDialog(context, c),
            icon: const Icon(Icons.file_download_outlined, size: 18),
            label: const Text('Importar'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _newDialog(context, c),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nuevo'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _run(c.refreshProjects),
              child: projects.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.all(24),
                      children: const [
                        SizedBox(height: 80),
                        Icon(Icons.folder_off_outlined, size: 46, color: AppColors.textDim),
                        SizedBox(height: 10),
                        Text('No hay proyectos todavía', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                      itemCount: projects.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _ProjectTile(
                        project: projects[i],
                        isCurrent: projects[i].id == currentId,
                        onOpen: () => _run(() async {
                          await c.openProject(projects[i].id);
                          if (context.mounted) Navigator.of(context).pop();
                        }),
                        onDuplicate: () => _run(() => c.duplicateProject(projects[i].id)),
                        onRename: () => _renameDialog(context, c, projects[i]),
                        onDelete: () => _deleteDialog(context, c, projects[i]),
                        onExport: () => _exportDialog(context, c, projects[i]),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _newDialog(BuildContext context, EditorController c) async {
    final name = await _askText(
      context,
      title: 'Nuevo proyecto',
      hint: 'Nombre del proyecto',
      initial: 'Mi juego',
      confirmLabel: 'Crear',
    );
    if (name == null || !context.mounted) return;
    await _run(() async {
      final p = await c.createProject(name);
      if (p != null && context.mounted) {
        Navigator.of(context).pop();
        showAppSnack(context, 'Proyecto "${p.name}" creado');
      }
    });
  }

  Future<void> _renameDialog(BuildContext context, EditorController c, Project p) async {
    final name = await _askText(
      context,
      title: 'Renombrar proyecto',
      hint: 'Nombre',
      initial: p.name,
      confirmLabel: 'Guardar',
    );
    if (name == null) return;
    await _run(() => c.renameProject(p.id, name));
  }

  Future<void> _deleteDialog(BuildContext context, EditorController c, Project p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Eliminar "${p.name}"?'),
        content: const Text('Esta acción borra el proyecto y no se puede deshacer.'),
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
    if (ok == true) await _run(() => c.deleteProject(p.id));
  }

  Future<void> _exportDialog(BuildContext context, EditorController c, Project p) async {
    final json = p.toJsonString();
    final sizeKb = (json.length / 1024).toStringAsFixed(1);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Exportar "${p.name}"'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Formato .bfai (JSON de BlockForge, $sizeKb KB). Incluye sprites, scripts, variables y bloques personalizados en un solo archivo.',
                  style: const TextStyle(color: AppColors.textDim, fontSize: 12.5, height: 1.35)),
              if (supportsLocalFiles) ...[
                const SizedBox(height: 10),
                const Text('Se guardará en Documentos/BlockForgeAI/exports/ y se copiará la ruta al portapapeles.',
                    style: TextStyle(fontSize: 12, color: AppColors.textDim)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: json));
              if (ctx.mounted) showAppSnack(ctx, 'JSON del proyecto copiado al portapapeles');
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copiar JSON'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final path = await saveProjectFile(p.name, json);
              if (ctx.mounted) {
                if (path == null) {
                  await Clipboard.setData(ClipboardData(text: json));
                  showAppSnack(ctx, 'Este navegador no guarda archivos: el .bfai se copió al portapapeles.');
                } else {
                  await Clipboard.setData(ClipboardData(text: path));
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  showAppSnack(context, 'Exportado a $path (ruta copiada al portapapeles)');
                }
              }
            },
            icon: const Icon(Icons.save_alt, size: 16),
            label: Text(supportsLocalFiles ? 'Guardar .bfai' : 'Copiar .bfai'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar')),
        ],
      ),
    );
  }

  Future<void> _importDialog(BuildContext context, EditorController c) async {
    final textCtrl = TextEditingController();
    final pathCtrl = TextEditingController();
    String? error;
    var working = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          Future<void> importText(String raw) async {
            if (working) return;
            setLocal(() {
              working = true;
              error = null;
            });
            final err = await c.importProjectJson(raw);
            if (!ctx.mounted) return;
            if (err != null) {
              setLocal(() {
                working = false;
                error = err;
              });
              return;
            }
            Navigator.pop(ctx);
            Navigator.of(context).pop();
            showAppSnack(context, 'Proyecto importado correctamente');
          }

          return AlertDialog(
            title: const Text('Importar proyecto (.bfai)'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (supportsLocalFiles) ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: pathCtrl,
                              decoration: const InputDecoration(labelText: 'Ruta de archivo .bfai / .json', hintText: r'C:\...\juego.bfai'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: () async {
                              final raw = await readTextFile(pathCtrl.text);
                              if (raw == null) {
                                setLocal(() => error = 'No se pudo leer el archivo indicado.');
                              } else {
                                await importText(raw);
                              }
                            },
                            child: const Text('Leer'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Row(children: [
                        Expanded(child: Divider()),
                        Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('o pega el JSON', style: TextStyle(color: AppColors.textDim, fontSize: 12))),
                        Expanded(child: Divider()),
                      ]),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: textCtrl,
                      minLines: 6,
                      maxLines: 10,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                      decoration: const InputDecoration(labelText: 'Contenido JSON del proyecto', hintText: '{"schema": "blockforge.project", ...}'),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Text(error!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: working ? null : () => Navigator.pop(ctx), child: const Text('Cancelar')),
              FilledButton.icon(
                onPressed: working ? null : () => importText(textCtrl.text),
                icon: working
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.file_upload_outlined, size: 16),
                label: const Text('Importar'),
              ),
            ],
          );
        },
      ),
    );
    textCtrl.dispose();
    pathCtrl.dispose();
  }
}

class _ProjectTile extends StatelessWidget {
  const _ProjectTile({
    required this.project,
    required this.isCurrent,
    required this.onOpen,
    required this.onDuplicate,
    required this.onRename,
    required this.onDelete,
    required this.onExport,
  });

  final Project project;
  final bool isCurrent;
  final VoidCallback onOpen;
  final VoidCallback onDuplicate;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback onExport;

  String _formatDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final scene = project.scenes.isEmpty ? null : project.scenes.first;
    final actors = scene?.actors.length ?? 0;
    final blocks = scene?.actors.fold<int>(0, (acc, a) => acc + a.scripts.fold<int>(0, (x, s) => x + s.blocks.length)) ?? 0;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isCurrent ? AppColors.accent : AppColors.border, width: isCurrent ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.accent.withAlpha(40),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.videogame_asset_outlined, color: AppColors.accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(project.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(6)),
                            child: const Text('ABIERTO', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.5)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$actors ${actors == 1 ? 'objeto' : 'objetos'} · $blocks bloques · ${project.sprites.length} sprites · ${project.customBlocks.length} bloques IA · ${_formatDate(project.updatedAt)}',
                      style: const TextStyle(color: AppColors.textDim, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Acciones',
                onSelected: (v) {
                  switch (v) {
                    case 'open':
                      onOpen();
                    case 'dup':
                      onDuplicate();
                    case 'rename':
                      onRename();
                    case 'export':
                      onExport();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'open', height: 38, child: Text('Abrir')),
                  PopupMenuItem(value: 'dup', height: 38, child: Text('Duplicar')),
                  PopupMenuItem(value: 'rename', height: 38, child: Text('Renombrar')),
                  PopupMenuItem(value: 'export', height: 38, child: Text('Exportar .bfai')),
                  PopupMenuItem(value: 'delete', height: 38, child: Text('Eliminar', style: TextStyle(color: AppColors.danger))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> _askText(
  BuildContext context, {
  required String title,
  required String hint,
  String initial = '',
  String confirmLabel = 'Aceptar',
}) async {
  final ctrl = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: hint),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(confirmLabel)),
      ],
    ),
  );
  ctrl.dispose();
  if (result == null || result.trim().isEmpty) return null;
  return result.trim();
}
