import 'package:material_ui/material_ui.dart';

import '../../combat/capability.dart' show HotbarModePolicy;
import 'hotbar_skin.dart';

/// Hotbar do Starfinder 2e: um console sci-fi de aço (placas com rebites e
/// chanfro) com uma tela de fósforo verde antiga no centro, com linhas de
/// varredura. Os detalhes usam o roxo e o magenta da ficha oficial.
///
/// Modos de jogo: a política padrão (exploração sem magias e consumíveis;
/// turnos sem consumíveis; combate com tudo).

const _steelLight = Color(0xFF9AA1AB);
const _steel = Color(0xFF5C636D);
const _steelDark = Color(0xFF2C3036);
const _screen = Color(0xFF04140D);
const _phosphor = Color(0xFF7CFFB0);
const _phosphorDim = Color(0xFF3E9C6A);
const _purple = Color(0xFFB59BF0);
const _magenta = Color(0xFFFF5C9A);

final sf2eHotbarSkin = HotbarSkin(
  id: 'sf2e',
  accent: _phosphor,
  ink: _phosphor,
  muted: _phosphorDim,
  divider: _phosphorDim,
  creatureAccent: _magenta,
  policy: const HotbarModePolicy(),
  // A tela: fundo quase preto esverdeado com brilho interno.
  panel: BoxDecoration(
    color: _screen,
    borderRadius: BorderRadius.circular(10),
    border: Border.all(color: Colors.black, width: 2),
    boxShadow: [BoxShadow(color: _phosphor.withValues(alpha: 0.18), blurRadius: 12, spreadRadius: -2)],
  ),
  chip: BoxDecoration(
    color: _phosphor.withValues(alpha: 0.06),
    borderRadius: BorderRadius.circular(3),
    border: Border.all(color: _phosphorDim.withValues(alpha: 0.6)),
  ),
  chipOn: BoxDecoration(
    color: _phosphor.withValues(alpha: 0.22),
    borderRadius: BorderRadius.circular(3),
    border: Border.all(color: _phosphor, width: 1.4),
  ),
  // Abas: placas de aço; a escolhida acende em roxo (cor da ficha).
  tab: BoxDecoration(
    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_steel, _steelDark]),
    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(3)),
    border: Border.all(color: Colors.black87),
  ),
  tabOn: BoxDecoration(
    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3B2A63), Color(0xFF1C1430)]),
    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(3)),
    border: Border.all(color: _purple, width: 1.2),
  ),
  tabInk: const Color(0xFFE2E6EC),
  tabInkOn: _purple,
  frame: (child) => _SteelFrame(child: child),
  screen: (child) => Stack(children: [
    child,
    const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ScanLines()))),
  ]),
);

/// Moldura de aço do console: chanfro claro em cima, escuro embaixo, e
/// rebites nos cantos.
class _SteelFrame extends StatelessWidget {
  const _SteelFrame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget rivet() => Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [_steelLight, _steelDark], center: Alignment(-0.3, -0.3)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_steelLight, _steel, _steelDark],
          stops: [0, 0.45, 1],
        ),
        // Chanfro: o degradê faz a luz (claro em cima à esquerda, escuro
        // embaixo à direita); a borda arredondada pede uma cor só.
        border: Border.all(color: Colors.black87, width: 1.4),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Stack(children: [
        Padding(padding: const EdgeInsets.all(3), child: child),
        Positioned(left: 0, top: 0, child: rivet()),
        Positioned(right: 0, top: 0, child: rivet()),
        Positioned(left: 0, bottom: 0, child: rivet()),
        Positioned(right: 0, bottom: 0, child: rivet()),
      ]),
    );
  }
}

/// Linhas de varredura de um monitor antigo.
class _ScanLines extends CustomPainter {
  const _ScanLines();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    for (var y = 0.0; y < size.height; y += 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _ScanLines old) => false;
}
