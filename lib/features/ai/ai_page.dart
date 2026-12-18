import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app/editor_scope.dart';
import '../../app/snack.dart';
import '../../app/theme.dart';
import '../../data/models/block.dart';
import '../../data/models/custom_block.dart';
import '../../data/models/project.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets/block_widget.dart';
import 'ai_service.dart';
import 'ai_settings_dialog.dart';

/// Asistente de IA: genera sprites (imágenes) y bloques personalizados
/// reutilizables a partir de una descripción en lenguaje natural.
class AiPage extends StatefulWidget {
  const AiPage({super.key});

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  int _mode = 0; // 0 = sprite, 1 = bloque personalizado
  final TextEditingController _prompt = TextEditingController();
  final TextEditingController _spriteName = TextEditingController();

  bool _busy = false;
  String _status = '';
  String? _error;

  GeneratedSprite? _generated;
  SpriteAsset? _savedSprite;
  CustomBlockDef? _lastBlock;
  int _spriteCounter = 1;

  static const List<String> _spriteIdeas = [
    'Caballero pixel art con espada, vista lateral derecha',
    'Slime verde sonriente, estilo retro 16 bits',
    'Nave espacial azul con motores brillantes',
    'Gato naranja pixelado, fondo transparente',
  ];
  static const List<String> _blockIdeas = [
    'Cuando recibo "golpe", pierdo 1 de vida y digo "¡Ay!"',
    'Mover al objeto 10 pasos hacia arriba y luego volver',
    'Si la variable puntos es mayor que 10, decir "¡Ganaste!"',
    'Perseguir al jugador a velocidad 2 durante 30 pasos',
  ];

  @override
  void dispose() {
    _prompt.dispose();
    _spriteName.dispose();
    super.dispose();
  }

  EditorController get _c => EditorScope.of(context);

  String _defaultSpriteName(String description) {
    final words = description
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase() + (w.length > 1 ? w.substring(1) : ''))
        .join(' ');
    final base = words.isEmpty ? 'Sprite IA' : 'Sprite $words';
    return base.length > 28 ? '${base.substring(0, 28)}…' : base;
  }

  Future<void> _generate(EditorController c) async {
    final desc = _prompt.text.trim();
    if (desc.isEmpty) {
      setState(() => _error = 'Describe lo que quieres generar.');
      return;
    }
    if (!c.aiSettings.isConfigured) {
      setState(() => _error = 'Primero configura la URL base y la clave API en Ajustes de IA.');
      return;
    }
    if (c.project == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _status = '';
      _generated = null;
      _savedSprite = null;
    });

    try {
      if (_mode == 0) {
        final result = await c.ai.generateSprite(
          description: desc,
          settings: c.aiSettings,
          onStatus: (s) {
            if (mounted) setState(() => _status = s);
          },
        );
        if (!mounted) return;
        _spriteName.text = _defaultSpriteName(desc);
        setState(() {
          _generated = result;
          _savedSprite = null;
          _status = 'Sprite listo';
        });
      } else {
        final def = await c.ai.generateCustomBlock(
          description: desc,
          project: c.project!,
          settings: c.aiSettings,
          onStatus: (s) {
            if (mounted) setState(() => _status = s);
          },
        );
        if (!mounted) return;
        c.registerCustomBlock(def);
        setState(() {
          _lastBlock = def;
          _status = 'Bloque "${def.name}" creado y añadido a la paleta (categoría Personalizados)';
        });
      }
    } on AiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Error inesperado: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _saveSprite(EditorController c) {
    final g = _generated;
    if (g == null) return;
    final name = _spriteName.text.trim().isEmpty ? _defaultSpriteName(_prompt.text) : _spriteName.text.trim();
    final sprite = c.addOrUpdateSprite(name: name, width: g.width, height: g.height, pngBase64: g.pngBase64);
    if (sprite == null) return;
    setState(() {
      _savedSprite = sprite;
      _error = null;
    });
    showAppSnack(context, 'Sprite "${sprite.name}" guardado en el proyecto (${g.width}×${g.height} px)');
  }

  void _addSavedAsActor(EditorController c) {
    final sprite = _savedSprite;
    if (sprite == null) return;
    final actor = c.addActor(spriteId: sprite.id);
    if (actor != null) {
      setState(() => _savedSprite = c.project?.spriteById(sprite.id));
      showAppSnack(context, 'Objeto "${actor.name}" añadido al escenario');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = EditorScope.of(context);
    final settings = c.aiSettings;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 18, wide ? 28 : 14, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(c, wide),
                const SizedBox(height: 16),
                _configBanner(context, c, settings.isConfigured),
                const SizedBox(height: 16),
                _modeSelector(),
                const SizedBox(height: 14),
                _promptCard(c),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  _errorCard(context, c),
                ],
                if (_mode == 0 && _generated != null) ...[
                  const SizedBox(height: 16),
                  _spriteResult(c),
                ],
                if (_mode == 1 && _lastBlock != null) ...[
                  const SizedBox(height: 16),
                  _blockResult(c, _lastBlock!),
                ],
                const SizedBox(height: 18),
                const _HowItWorks(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(EditorController c, bool wide) {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF4C97FF), Color(0xFF14B8A6)]),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.auto_awesome, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Asistente de IA', style: TextStyle(fontWeight: FontWeight.w800, fontSize: wide ? 22 : 19)),
              const Text(
                'Genera sprites pixel art y bloques personalizados reutilizables con lenguaje natural.',
                style: TextStyle(color: AppColors.textDim, fontSize: 12.5, height: 1.3),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _configBanner(BuildContext context, EditorController c, bool configured) {
    final ok = configured;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: ok ? const Color(0xFF0F2A1E) : const Color(0xFF2A220F),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ok ? const Color(0xFF1F6B45) : const Color(0xFF7A5B16)),
      ),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle_outline : Icons.warning_amber_rounded, size: 18, color: ok ? AppColors.success : AppColors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              ok ? 'Proveedor configurado: ${c.aiSettings.baseUrl}' : 'IA sin configurar: añade tu URL base y clave API para empezar.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: ok ? const Color(0xFFBBF7D0) : const Color(0xFFFDE68A), fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton.icon(
            onPressed: () => showAiSettingsDialog(context, c),
            icon: const Icon(Icons.key_outlined, size: 16),
            label: Text(ok ? 'Cambiar' : 'Configurar'),
          ),
        ],
      ),
    );
  }

  Widget _modeSelector() {
    return SegmentedButton<int>(
      segments: const [
        ButtonSegment<int>(value: 0, icon: Icon(Icons.image_outlined, size: 18), label: Text('Generar sprite')),
        ButtonSegment<int>(value: 1, icon: Icon(Icons.extension_outlined, size: 18), label: Text('Crear bloque')),
      ],
      selected: {_mode},
      onSelectionChanged: _busy
          ? null
          : (s) => setState(() {
                _mode = s.first;
                _error = null;
              }),
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.comfortable,
        textStyle: WidgetStateProperty.all(const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }

  Widget _promptCard(EditorController c) {
    final ideas = _mode == 0 ? _spriteIdeas : _blockIdeas;
    final p = c.project;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _mode == 0 ? 'Describe el sprite que quieres crear' : 'Describe el bloque (comportamiento) que quieres crear',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _prompt,
            enabled: !_busy,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: _mode == 0
                  ? 'Ej.: caballero pixel art con armadura azul y espada, vista lateral'
                  : 'Ej.: cuando recibo "golpe", pierdo 1 de vida y digo "¡Ay!"',
              hintMaxLines: 2,
            ),
          ),
          const SizedBox(height: 10),
          const Text('Ideas rápidas', style: TextStyle(color: AppColors.textDim, fontSize: 11.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final idea in ideas)
                ActionChip(
                  label: Text(idea, style: const TextStyle(fontSize: 11.5)),
                  onPressed: _busy
                      ? null
                      : () {
                          _prompt.text = idea;
                          _prompt.selection = TextSelection.collapsed(offset: idea.length);
                        },
                  backgroundColor: AppColors.surfaceHigh,
                  side: const BorderSide(color: AppColors.border),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          ),
          if (_mode == 1 && p != null && p.mainScene.actors.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Contexto disponible: objetos ${p.mainScene.actors.map((a) => a.name).join(', ')}'
              '${p.mainScene.variables.isEmpty ? '' : ' · variables ${p.mainScene.variables.map((v) => v.name).join(', ')}'}'
              '${p.customBlocks.isEmpty ? '' : ' · bloques ${p.customBlocks.map((v) => v.name).join(', ')}'}.',
              style: const TextStyle(color: AppColors.textDim, fontSize: 11.5, height: 1.3),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _generate(c),
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                  : const Icon(Icons.auto_awesome, size: 19),
              label: Text(
                _busy
                    ? 'Generando…'
                    : _mode == 0
                        ? 'Generar sprite'
                        : 'Crear bloque personalizado',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (_busy || _status.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (_busy) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                if (_busy) const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _status.isEmpty ? 'Conectando con la IA…' : _status,
                    style: const TextStyle(color: AppColors.textDim, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _errorCard(BuildContext context, EditorController c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF2A1215),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF7F1D1D)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, size: 18, color: Color(0xFFFCA5A5)),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              _error!,
              style: const TextStyle(color: Color(0xFFFECACA), fontSize: 12.5, height: 1.35),
            ),
          ),
          if (!c.aiSettings.isConfigured)
            TextButton(
              onPressed: () => showAiSettingsDialog(context, c),
              child: const Text('Configurar'),
            ),
        ],
      ),
    );
  }

  Widget _spriteResult(EditorController c) {
    final g = _generated!;
    final saved = _savedSprite;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: saved != null ? AppColors.success.withAlpha(160) : AppColors.accent.withAlpha(140)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(saved != null ? Icons.check_circle : Icons.image_outlined, size: 18, color: saved != null ? AppColors.success : AppColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  saved != null ? 'Sprite guardado en el proyecto' : 'Vista previa del sprite generado (${g.width}×${g.height} px)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CheckerBox(
                size: 170,
                child: Image.memory(
                  base64Decode(g.pngBase64),
                  filterQuality: FilterQuality.none,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _spriteName,
                      enabled: saved == null,
                      decoration: const InputDecoration(labelText: 'Nombre del sprite'),
                    ),
                    const SizedBox(height: 10),
                    if (saved == null)
                      FilledButton.icon(
                        onPressed: () => _saveSprite(c),
                        icon: const Icon(Icons.save_outlined, size: 17),
                        label: const Text('Guardar sprite en el proyecto'),
                      )
                    else ...[
                      const Text(
                        'Ya está disponible para los objetos y para el Estudio. Puedes añadirlo al escenario ahora mismo:',
                        style: TextStyle(color: AppColors.textDim, fontSize: 12, height: 1.3),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: () => _addSavedAsActor(c),
                        icon: const Icon(Icons.add_circle_outline, size: 17),
                        label: Text('Añadir "${saved.name}" como objeto'),
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Text(
                      'El PNG se reduce a 128 px como máximo y viaja en base64 dentro del proyecto.',
                      style: TextStyle(color: AppColors.textDim, fontSize: 11, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _blockResult(EditorController c, CustomBlockDef def) {
    final p = c.project;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF14B8A6).withAlpha(170)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle, size: 18, color: Color(0xFF14B8A6)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Bloque "${def.name}" añadido a la paleta', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
              ),
            ],
          ),
          if (def.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(def.description, style: const TextStyle(color: AppColors.textDim, fontSize: 12.5, height: 1.35)),
          ],
          if (def.params.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final prm in def.params)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFF14B8A6).withAlpha(40), borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      '${prm.name} = ${prm.defaultValue}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF99F6E4)),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0A1322),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: p == null || def.body.isEmpty
                ? const Text('(bloque sin cuerpo)', style: TextStyle(color: AppColors.textDim, fontSize: 12))
                : AbsorbPointer(
                    child: BlockListEditor(
                      key: ValueKey('preview_${def.id}'),
                      blocks: List<BlockInstance>.from(def.body),
                      controller: c,
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Ya puedes arrastrarlo (o tocarlo) desde la paleta → Personalizados, o desde la pestaña Bloques del editor.',
            style: TextStyle(color: AppColors.textDim, fontSize: 11.5, height: 1.3),
          ),
        ],
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    Widget step(String n, String title, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.accent.withAlpha(45), shape: BoxShape.circle),
                child: Text(n, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5, color: AppColors.accent)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textDim, height: 1.4),
                    children: [
                      TextSpan(text: '$title: ', style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w700)),
                      TextSpan(text: text),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.surface.withAlpha(140), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border.withAlpha(160))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Cómo funciona por dentro', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          const SizedBox(height: 10),
          step('1', 'Sprites', 'se pide una imagen al modelo (fondo transparente), se reduce y se guarda como PNG base64 en el proyecto.'),
          step('2', 'Bloques', 'la IA recibe el catálogo real de bloques y devuelve JSON; un validador estricto lo corrige hasta 2 veces antes de aceptarlo.'),
          step('3', 'Reutilización', 'los bloques creados se ejecutan con los mismos parámetros y el motor de bloques del proyecto.'),
        ],
      ),
    );
  }
}

/// Recuadro con tablero de ajedrez para mostrar transparencias.
class _CheckerBox extends StatelessWidget {
  const _CheckerBox({required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
        color: const Color(0xFF111827),
      ),
      child: CustomPaint(
        painter: _CheckerPainter(),
        child: child,
      ),
    );
  }
}

class _CheckerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const cell = 8.0;
    final a = Paint()..color = const Color(0xFF1E293B);
    final b = Paint()..color = const Color(0xFF111827);
    canvas.clipRect(Offset.zero & size);
    for (var y = 0.0, row = 0; y < size.height; y += cell, row++) {
      for (var x = 0.0, col = 0; x < size.width; x += cell, col++) {
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), (row + col).isEven ? a : b);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckerPainter oldDelegate) => false;
}
