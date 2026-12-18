import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../data/models/project.dart';
import '../../../data/models/scene.dart';
import '../../../engine/runtime/game_runtime.dart';
import '../editor_controller.dart';

/// Vista del escenario en tiempo real. Repinta el estado del [GameRuntime]
/// (60 fps mientras se ejecuta), captura teclado/ratón/táctil y muestra un
/// D-pad en pantalla cuando el juego está en marcha.
class StageView extends StatefulWidget {
  const StageView({super.key, required this.controller});

  final EditorController controller;

  @override
  State<StageView> createState() => _StageViewState();
}

class _StageViewState extends State<StageView> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'BlockForgeStage');
  GameRuntime? _runtime;
  bool _wasRunning = false;

  GameRuntime get _rt => widget.controller.runtime;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(covariant StageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller.runtime != widget.controller.runtime) {
      _detach();
      _attach();
    }
  }

  void _attach() {
    _runtime = widget.controller.runtime;
    _wasRunning = _runtime!.running;
    _runtime!.addListener(_onRuntime);
  }

  void _detach() {
    _runtime?.removeListener(_onRuntime);
    _runtime = null;
  }

  void _onRuntime() {
    final r = _runtime;
    if (r == null) return;
    if (r.running != _wasRunning) {
      _wasRunning = r.running;
      if (mounted) setState(() {});
      if (r.running) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusNode.requestFocus();
        });
      }
    }
  }

  @override
  void dispose() {
    _detach();
    _focusNode.dispose();
    super.dispose();
  }

  String? _keyName(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowUp) return 'up';
    if (key == LogicalKeyboardKey.arrowDown) return 'down';
    if (key == LogicalKeyboardKey.arrowLeft) return 'left';
    if (key == LogicalKeyboardKey.arrowRight) return 'right';
    if (key == LogicalKeyboardKey.space) return 'space';
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) return 'enter';
    if (key == LogicalKeyboardKey.keyW) return 'w';
    if (key == LogicalKeyboardKey.keyA) return 'a';
    if (key == LogicalKeyboardKey.keyS) return 's';
    if (key == LogicalKeyboardKey.keyD) return 'd';
    return null;
  }

  void _onKey(KeyEvent event) {
    final name = _keyName(event.logicalKey);
    if (name == null) return;
    final runtime = _rt;
    // Evita que las flechas/espacio desplacen la interfaz mientras se juega.
    if (runtime.running) {
      if (event is KeyDownEvent) {
        runtime.setKey(name, true);
      } else if (event is KeyUpEvent) {
        runtime.setKey(name, false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final runtime = c.runtime;
    final project = c.project;
    final stage = project?.settings.stage ?? StageSettings();
    final running = runtime.running;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0 ? constraints.maxWidth : stage.width;
        final height = width * stage.height / stage.width;

        Offset toWorld(Offset local) => Offset(
              local.dx / width * stage.width - stage.width / 2,
              stage.height / 2 - local.dy / height * stage.height,
            );

        return SizedBox(
          width: width,
          height: height,
          child: KeyboardListener(
            focusNode: _focusNode,
            onKeyEvent: _onKey,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                _focusNode.requestFocus();
                final p = toWorld(e.localPosition);
                runtime.setPointer(p.dx, p.dy, down: true);
              },
              onPointerMove: (e) {
                final p = toWorld(e.localPosition);
                runtime.setPointer(p.dx, p.dy);
              },
              onPointerUp: (e) {
                final p = toWorld(e.localPosition);
                runtime.setPointer(p.dx, p.dy, down: false);
              },
              onPointerCancel: (_) => runtime.setPointer(runtime.mouseX, runtime.mouseY, down: false),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedBuilder(
                      animation: runtime,
                      builder: (context, _) => CustomPaint(
                        painter: StagePainter(
                          runtime: runtime,
                          project: project,
                          selectedActorId: running || project == null ? null : c.selectedActorId,
                        ),
                      ),
                    ),
                    if (running) ...[
                      Positioned(left: 8, bottom: 8, child: _TouchPad(runtime: runtime)),
                      Positioned(
                        right: 10,
                        bottom: 16,
                        child: _HoldButton(keyName: 'space', icon: Icons.space_bar, runtime: runtime, size: 46),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TouchPad extends StatelessWidget {
  const _TouchPad({required this.runtime});

  final GameRuntime runtime;

  @override
  Widget build(BuildContext context) {
    const cell = 38.0;
    Widget empty() => const SizedBox(width: cell, height: cell);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          empty(),
          _HoldButton(keyName: 'up', icon: Icons.keyboard_arrow_up, runtime: runtime, size: cell),
          empty(),
        ]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          _HoldButton(keyName: 'left', icon: Icons.keyboard_arrow_left, runtime: runtime, size: cell),
          empty(),
          _HoldButton(keyName: 'right', icon: Icons.keyboard_arrow_right, runtime: runtime, size: cell),
        ]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          empty(),
          _HoldButton(keyName: 'down', icon: Icons.keyboard_arrow_down, runtime: runtime, size: cell),
          empty(),
        ]),
      ],
    );
  }
}

class _HoldButton extends StatelessWidget {
  const _HoldButton({
    required this.keyName,
    required this.runtime,
    required this.size,
    this.icon,
  });

  final String keyName;
  final GameRuntime runtime;
  final double size;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => runtime.setKey(keyName, true),
      onPointerUp: (_) => runtime.setKey(keyName, false),
      onPointerCancel: (_) => runtime.setKey(keyName, false),
      child: Container(
        width: size,
        height: size,
        margin: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: Colors.black.withAlpha(110),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withAlpha(120), width: 1.2),
        ),
        child: Icon(icon ?? Icons.circle, color: Colors.white.withAlpha(230), size: size * 0.62),
      ),
    );
  }
}

/// Pintor del escenario: fondo, rejilla, actores con sprite (rotados según su
/// dirección), marcador de selección y globos de "decir".
class StagePainter extends CustomPainter {
  StagePainter({required this.runtime, required this.project, this.selectedActorId});

  final GameRuntime runtime;
  final Project? project;
  final String? selectedActorId;

  @override
  void paint(Canvas canvas, Size size) {
    final p = project;
    if (p == null) return;
    final stage = p.settings.stage;
    final sx = size.width / stage.width;
    final sy = size.height / stage.height;

    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.fromHex(stage.background));

    // Rejilla sutil cada 60 unidades (el escenario por defecto es 480x270).
    final grid = Paint()
      ..color = Colors.white.withAlpha(12)
      ..strokeWidth = 1;
    const step = 60.0;
    for (var gx = -stage.width / 2 + step; gx < stage.width / 2 - 0.01; gx += step) {
      final x = size.width / 2 + gx * sx;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var gy = -stage.height / 2 + step; gy < stage.height / 2 - 0.01; gy += step) {
      final y = size.height / 2 - gy * sy;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final actors = List<Actor>.from(p.mainScene.actors)..sort((a, b) => a.layer.compareTo(b.layer));
    for (final actor in actors) {
      final st = runtime.stateOf(actor.id) ?? ActorState.fromActor(actor);
      if (!st.visible) continue;

      final drawW = math.max(2.0, actor.size * st.sizeScale * sx);
      final drawH = math.max(2.0, actor.size * st.sizeScale * sy);
      final center = Offset(size.width / 2 + st.x * sx, size.height / 2 - st.y * sy);
      final image = runtime.imageFor(actor.spriteId);

      if (image != null) {
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate((st.direction - 90) * math.pi / 180.0);
        final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
        final dst = Rect.fromCenter(center: Offset.zero, width: drawW, height: drawH);
        canvas.drawImageRect(
          image,
          src,
          dst,
          Paint()
            ..filterQuality = FilterQuality.none
            ..isAntiAlias = false,
        );
        canvas.restore();
      } else {
        final color = Colors.primaries[actor.id.hashCode.abs() % Colors.primaries.length];
        final rect = Rect.fromCenter(center: center, width: drawW, height: drawH);
        final rrect = RRect.fromRectAndRadius(rect, Radius.circular(math.min(drawW, drawH) * 0.18));
        canvas.drawRRect(rrect, Paint()..color = color);
        final label = actor.name.trim().isEmpty ? '?' : actor.name.trim()[0].toUpperCase();
        final tp = TextPainter(
          text: TextSpan(text: label, style: TextStyle(color: Colors.white, fontSize: math.max(9, drawW * 0.4), fontWeight: FontWeight.w800)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
      }

      if (selectedActorId == actor.id) {
        canvas.drawCircle(
          center,
          math.max(drawW, drawH) * 0.64,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = Colors.white.withAlpha(180),
        );
      }

      if (st.isSaying) {
        _paintSayBubble(canvas, size, center, drawW, drawH, st.sayText ?? '');
      }
    }
  }

  void _paintSayBubble(Canvas canvas, Size size, Offset center, double drawW, double drawH, String text) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(color: Color(0xFF0F172A), fontSize: 12, fontWeight: FontWeight.w700, height: 1.15),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 3,
      ellipsis: '…',
    )..layout(maxWidth: math.max(70, size.width * 0.42));
    const padX = 8.0;
    const padY = 5.0;
    final bw = tp.width + padX * 2;
    final bh = tp.height + padY * 2;
    var left = center.dx + drawW * 0.25;
    var top = center.dy - drawH * 0.5 - bh - 6;
    if (left + bw > size.width - 4) left = size.width - bw - 4;
    if (left < 4) left = 4;
    if (top < 4) top = center.dy + drawH * 0.5 + 6;
    if (top + bh > size.height - 4) top = size.height - bh - 4;
    final rect = RRect.fromRectAndRadius(Rect.fromLTWH(left, top, bw, bh), const Radius.circular(8));
    canvas.drawRRect(rect, Paint()..color = Colors.white.withAlpha(242));
    canvas.drawRRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF0F172A),
    );
    tp.paint(canvas, Offset(left + padX, top + padY));
  }

  @override
  bool shouldRepaint(covariant StagePainter oldDelegate) => true;
}
