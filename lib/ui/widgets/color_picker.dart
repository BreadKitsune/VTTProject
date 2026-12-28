import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';

/// Paleta ampliada que todo seletor de cor oferece além das cores próprias
/// (José, 28/12): escuro, médio e claro de cada tom, mais preto/cinza/branco.
const hubPalette = [
  0xFFB71C1C, 0xFFE53935, 0xFFFF8A80, // vermelho
  0xFFE65100, 0xFFFB8C00, 0xFFFFCC80, // laranja
  0xFFF9A825, 0xFFFFEB3B, 0xFFFFF59D, // amarelo
  0xFF1B5E20, 0xFF43A047, 0xFFA5D6A7, // verde
  0xFF004D40, 0xFF00897B, 0xFF80CBC4, // verde-azulado
  0xFF0D47A1, 0xFF1E88E5, 0xFF90CAF9, // azul
  0xFF311B92, 0xFF5E35B1, 0xFFB39DDB, // roxo
  0xFF880E4F, 0xFFD81B60, 0xFFF48FB1, // rosa
  0xFF3E2723, 0xFF795548, 0xFFD7CCC8, // marrom
  0xFF000000, 0xFF616161, 0xFFFFFFFF, // neutros
];

/// Bolinhas de cor (as próprias do seletor + [hubPalette]) e um botão que
/// abre a roda de cores para qualquer cor. Uma cor escolhida na roda
/// aparece como bolinha selecionada no começo.
class ColorSwatchPicker extends StatelessWidget {
  const ColorSwatchPicker({
    super.key,
    required this.colors,
    required this.value,
    required this.onChanged,
    this.dot = 24,
    this.ring = HubColors.gold,
    this.keyPrefix = 'color',
  });

  final List<int> colors;
  final int? value;
  final ValueChanged<int> onChanged;
  final double dot;
  final Color ring;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final all = <int>{...colors, ...hubPalette}.toList();
    final custom = value != null && !all.contains(value) ? value : null;
    Widget swatch(int c) => InkWell(
          key: ValueKey('$keyPrefix-${c.toRadixString(16)}'),
          customBorder: const CircleBorder(),
          onTap: () => onChanged(c),
          child: Container(
            width: dot,
            height: dot,
            decoration: BoxDecoration(
              color: Color(c),
              shape: BoxShape.circle,
              border: Border.all(color: value == c ? ring : Colors.white24, width: value == c ? 3 : 1),
            ),
          ),
        );
    return Wrap(spacing: 5, runSpacing: 5, children: [
      ?custom == null ? null : swatch(custom),
      for (final c in all) swatch(c),
      Tooltip(
        message: context.strings.t('color.custom'),
        child: InkWell(
          key: ValueKey('$keyPrefix-wheel'),
          customBorder: const CircleBorder(),
          onTap: () async {
            final c = await showColorWheel(context, value ?? colors.firstOrNull ?? 0xFFFFFFFF);
            if (c != null) onChanged(c);
          },
          child: Container(
            width: dot,
            height: dot,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(colors: [Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.red]),
            ),
            child: Icon(Icons.colorize, size: dot * 0.6, color: Colors.white),
          ),
        ),
      ),
    ]);
  }
}

/// Roda de cores (matiz em volta, saturação do centro para fora), brilho e
/// código hexadecimal. Devolve a cor (ARGB) ou null se cancelar.
Future<int?> showColorWheel(BuildContext context, int initial) => showDialog<int>(context: context, builder: (_) => _WheelDialog(initial));

class _WheelDialog extends StatefulWidget {
  const _WheelDialog(this.initial);
  final int initial;

  @override
  State<_WheelDialog> createState() => _WheelDialogState();
}

class _WheelDialogState extends State<_WheelDialog> {
  late HSVColor _hsv = HSVColor.fromColor(Color(widget.initial));
  late final _hex = TextEditingController(text: _hexOf(_color));

  Color get _color => _hsv.toColor();
  static String _hexOf(Color c) => (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(HSVColor v) => setState(() {
        _hsv = v;
        _hex.text = _hexOf(_color);
      });

  void _pick(Offset local, double size) {
    final r = size / 2;
    final d = local - Offset(r, r);
    final hue = (atan2(d.dy, d.dx) * 180 / pi + 360) % 360;
    _set(_hsv.withHue(hue).withSaturation((d.distance / r).clamp(0.0, 1.0)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    const size = 220.0;
    final r = size / 2;
    final angle = _hsv.hue * pi / 180;
    final knob = Offset(r + cos(angle) * _hsv.saturation * r, r + sin(angle) * _hsv.saturation * r);
    return AlertDialog(
      key: const ValueKey('color-wheel'),
      title: Text(s.t('color.wheelTitle')),
      content: SizedBox(
        width: size + 20,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          GestureDetector(
            key: const ValueKey('color-wheel-disc'),
            onPanDown: (d) => _pick(d.localPosition, size),
            onPanUpdate: (d) => _pick(d.localPosition, size),
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(children: [
                Opacity(
                  opacity: 0.25 + 0.75 * _hsv.value,
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(colors: [
                        Color(0xFFFF0000), Color(0xFFFFFF00), Color(0xFF00FF00), Color(0xFF00FFFF), //
                        Color(0xFF0000FF), Color(0xFFFF00FF), Color(0xFFFF0000),
                      ]),
                    ),
                    foregroundDecoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [Colors.white, Color(0x00FFFFFF)]),
                    ),
                  ),
                ),
                Positioned(
                  left: knob.dx - 9,
                  top: knob.dy - 9,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(color: _color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Text(s.t('color.brightness')),
            Expanded(
              child: Slider(
                key: const ValueKey('color-wheel-value'),
                value: _hsv.value,
                onChanged: (v) => _set(_hsv.withValue(v)),
              ),
            ),
          ]),
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: _color, borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.white24)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const ValueKey('color-wheel-hex'),
                controller: _hex,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]'))],
                decoration: const InputDecoration(prefixText: '#', counterText: '', isDense: true),
                onChanged: (t) {
                  if (t.length != 6) return;
                  setState(() => _hsv = HSVColor.fromColor(Color(0xFF000000 | int.parse(t, radix: 16))));
                },
              ),
            ),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          key: const ValueKey('color-wheel-apply'),
          onPressed: () => Navigator.pop(context, _color.toARGB32() | 0xFF000000),
          child: Text(s.t('color.apply')),
        ),
      ],
    );
  }
}
