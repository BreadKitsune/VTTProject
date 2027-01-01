import 'package:material_ui/material_ui.dart';

import '../../combat/capability.dart' show HotbarModePolicy;
import '../theme.dart' show headingFont;
import 'hotbar_skin.dart';

/// Hotbar do Pathfinder 2e: um pergaminho com as cores da ficha oficial
/// (papel envelhecido, tinta marrom, faixas azul-marinho e lacre vinho) e
/// os rolos de madeira nas pontas.
///
/// Modos de jogo: a política padrão do PF2e (exploração sem magias e
/// consumíveis; turnos sem consumíveis; combate com tudo).

const _paper = Color(0xFFF1E6C8);
const _paperMid = Color(0xFFE6D5AA);
const _paperDeep = Color(0xFFD5BE8A);
const _ink = Color(0xFF2B1D14);
const _inkMuted = Color(0xFF6E5A44);
const _wine = Color(0xFF964E42);
const _wineDeep = Color(0xFF6E2A22);
const _navy = Color(0xFF062A66);
const _wood = Color(0xFF6B4423);
const _woodLight = Color(0xFFA0703F);

final pf2eHotbarSkin = HotbarSkin(
  id: 'pf2e',
  accent: _wine,
  ink: _ink,
  muted: _inkMuted,
  divider: _wineDeep,
  // Barra de rolagem vermelha como as varas do pergaminho (José, 31/12).
  scrollThumb: _wineDeep,
  creatureAccent: const Color(0xFFB3261E),
  font: headingFont,
  policy: const HotbarModePolicy(),
  panel: BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [_paper, _paperMid, _paperDeep],
      stops: [0, 0.6, 1],
    ),
    borderRadius: BorderRadius.circular(4),
    border: Border.all(color: _wineDeep.withValues(alpha: 0.8), width: 1.6),
    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 3))],
  ),
  chip: BoxDecoration(
    color: _paperDeep.withValues(alpha: 0.6),
    borderRadius: BorderRadius.circular(4),
    border: Border.all(color: _wine.withValues(alpha: 0.4)),
  ),
  chipOn: BoxDecoration(
    color: _wine.withValues(alpha: 0.25),
    borderRadius: BorderRadius.circular(4),
    border: Border.all(color: _wineDeep, width: 1.4),
  ),
  tab: BoxDecoration(
    color: _paperMid,
    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6)),
    border: Border.all(color: _wine.withValues(alpha: 0.5)),
  ),
  tabOn: const BoxDecoration(
    color: _navy,
    borderRadius: BorderRadius.vertical(bottom: Radius.circular(6)),
    border: Border.fromBorderSide(BorderSide(color: _navy)),
  ),
  tabInk: _ink,
  tabInkOn: Colors.white,
  frame: (child) => Stack(children: [
    Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: child),
    const Positioned(left: 0, top: 0, bottom: 0, child: _Roller()),
    const Positioned(right: 0, top: 0, bottom: 0, child: _Roller()),
  ]),
);

/// Rolo de madeira na ponta do pergaminho.
class _Roller extends StatelessWidget {
  const _Roller();

  @override
  Widget build(BuildContext context) => Container(
        width: 12,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: const LinearGradient(colors: [_wood, _woodLight, _wood]),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 4)],
        ),
      );
}
