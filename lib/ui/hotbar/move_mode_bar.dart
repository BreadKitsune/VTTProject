import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../combat/movement_modes.dart' show moveModeIcons;

/// Botões redondos dos modos de movimento na hotbar (José, 28/12): o modo
/// escolhido pisca com uma luz em volta; o ícone escurece em sentido
/// horário conforme o movimento do turno é gasto; passar o mouse mostra o
/// que resta.
class MoveModeBar extends StatelessWidget {
  const MoveModeBar({
    super.key,
    required this.modes,
    required this.current,
    required this.left,
    required this.got,
    required this.tip,
    required this.onPick,
    this.showSpent = true,
  });

  /// Modos na ordem em que aparecem.
  final List<String> modes;
  final String current;
  final int Function(String mode) left;
  final int Function(String mode) got;
  final String Function(String mode) tip;
  final ValueChanged<String> onPick;

  /// Em turnos, escurece o que foi gasto (exploração não conta casas).
  final bool showSpent;

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.center, children: [
      for (final m in modes)
        MoveModeButton(
          key: ValueKey('hotbar-mode-$m'),
          mode: m,
          selected: m == current,
          spent: !showSpent
              ? 0
              : got(m) <= 0
                  ? (left(m) > 0 ? 0 : 1)
                  : (1 - left(m) / got(m)).clamp(0.0, 1.0),
          tip: tip(m),
          onTap: () => onPick(m),
        ),
    ]);
  }
}

class MoveModeButton extends StatefulWidget {
  /// Pisca o modo escolhido (desligado nos testes, que esperam a tela parar).
  static bool animate = !Platform.environment.containsKey('FLUTTER_TEST');

  const MoveModeButton(
      {super.key, required this.mode, required this.selected, required this.spent, required this.tip, required this.onTap, this.onLongPress, this.size = 30});
  final String mode;
  final bool selected;

  /// 0 = nada gasto, 1 = tudo gasto (ou nada a gastar).
  final double spent;
  final String tip;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double size;

  @override
  State<MoveModeButton> createState() => _MoveModeButtonState();
}

class _MoveModeButtonState extends State<MoveModeButton> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MoveModeButton old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _sync();
  }

  void _sync() {
    if (widget.selected && MoveModeButton.animate) {
      _blink.repeat(reverse: true);
    } else {
      _blink
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.size;
    const glow = Color(0xFF6FE38A);
    return Tooltip(
      message: widget.tip,
      waitDuration: const Duration(milliseconds: 250),
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedBuilder(
            animation: _blink,
            builder: (context, child) => Container(
              width: d,
              height: d,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF14141C),
                border: Border.all(color: widget.selected ? glow : const Color(0xFF8A7A50), width: widget.selected ? 2 : 1),
                boxShadow: widget.selected
                    ? [BoxShadow(color: glow.withValues(alpha: 0.25 + 0.55 * _blink.value), blurRadius: 4 + 8 * _blink.value, spreadRadius: 1 + 2 * _blink.value)]
                    : null,
              ),
              child: child,
            ),
            child: ClipOval(
              child: Stack(fit: StackFit.expand, children: [
                Padding(
                  padding: EdgeInsets.all(d * 0.14),
                  child: Image.asset('assets/icons/${moveModeIcons[widget.mode]}.png',
                      filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => const Icon(Icons.directions_walk, size: 16)),
                ),
                if (widget.spent > 0) CustomPaint(painter: _SpentPainter(widget.spent)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Celular (José, 30/12): segurar o botão de movimento abre os modos em
/// botões redondos no meio da tela. Devolve o modo tocado (ou null).
Future<String?> showMoveModeWheel(BuildContext context,
    {required List<String> modes, required String current, required double Function(String mode) spent, required String Function(String mode) tip}) {
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black54,
    builder: (ctx) {
      const d = 64.0;
      final r = modes.length <= 1 ? 0.0 : max(70.0, modes.length * 22.0);
      final box = 2 * r + d + 8;
      return Center(
        child: SizedBox(
          width: box,
          height: box,
          child: Stack(children: [
            for (var i = 0; i < modes.length; i++)
              Positioned(
                left: box / 2 - d / 2 + r * cos(-pi / 2 + 2 * pi * i / modes.length),
                top: box / 2 - d / 2 + r * sin(-pi / 2 + 2 * pi * i / modes.length),
                child: MoveModeButton(
                  key: ValueKey('wheel-mode-${modes[i]}'),
                  mode: modes[i],
                  selected: modes[i] == current,
                  spent: spent(modes[i]),
                  tip: tip(modes[i]),
                  size: d,
                  onTap: () => Navigator.pop(ctx, modes[i]),
                ),
              ),
          ]),
        ),
      );
    },
  );
}

/// Fatia escura do que foi gasto, do topo em sentido horário.
class _SpentPainter extends CustomPainter {
  _SpentPainter(this.spent);
  final double spent;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawArc(r.inflate(2), -pi / 2, 2 * pi * spent, true, Paint()..color = const Color(0xB0000000));
  }

  @override
  bool shouldRepaint(_SpentPainter old) => old.spent != spent;
}
