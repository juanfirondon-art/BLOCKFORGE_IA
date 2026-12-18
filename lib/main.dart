import 'package:flutter/material.dart';

import 'app/editor_scope.dart';
import 'app/editor_shell.dart';
import 'app/theme.dart';
import 'data/project_store_factory.dart';
import 'features/editor/editor_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = EditorController(store: createProjectStore());
  runApp(BlockForgeApp(controller: controller));
}

class BlockForgeApp extends StatefulWidget {
  const BlockForgeApp({super.key, required this.controller});

  final EditorController controller;

  @override
  State<BlockForgeApp> createState() => _BlockForgeAppState();
}

class _BlockForgeAppState extends State<BlockForgeApp> {
  @override
  void initState() {
    super.initState();
    widget.controller.init();
  }

  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return EditorScope(
      controller: widget.controller,
      child: MaterialApp(
        title: 'BlockForge AI',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: const _RootGate(),
      ),
    );
  }
}

class _RootGate extends StatelessWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context) {
    final c = EditorScope.of(context);
    if (!c.ready) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFF4C97FF), Color(0xFF9966FF)]),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(Icons.extension_rounded, color: Colors.white, size: 36),
              ),
              const SizedBox(height: 18),
              const Text('BlockForge AI', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 0.2)),
              const SizedBox(height: 6),
              const Text('Cargando tus proyectos…', style: TextStyle(color: AppColors.textDim, fontSize: 13)),
              const SizedBox(height: 20),
              const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
            ],
          ),
        ),
      );
    }
    return EditorShell(controller: c);
  }
}
