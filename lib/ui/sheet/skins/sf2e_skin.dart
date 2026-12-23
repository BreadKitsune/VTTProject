import 'package:material_ui/material_ui.dart';

import '../sheet_style.dart';

/// Ficha do Starfinder 2e: cores da ficha oficial (fundo branco, bordas
/// roxas, linhas azul-petróleo, detalhes em magenta), nível na estrela,
/// CA na camiseta, seta no deslocamento, caveiras em Morrendo e
/// proficiência em caixinhas T/E/M/L.
const sf2eSkin = SheetSkin(
  id: 'sf2e',
  palette: SheetPalette(
    dark: false,
    bg: Color(0xFFF7F7FA),
    surface: Colors.white,
    field: Colors.white,
    accent: Color(0xFF5A3696),
    accentDeep: Color(0xFF3E2270),
    header: Color(0xFF2A4E66),
    headerInk: Color(0xFF5A3696),
    ink: Color(0xFF1E1E1E),
    inkMuted: Color(0xFF5B5866),
    danger: Color(0xFFC2185B),
    highlight: Color(0xFFB0287E),
  ),
  // Modo escuro: fundo quase preto puxado para o roxo, roxo e azul-petróleo
  // clareados, e o destaque passa ao complementar do roxo (verde-limão).
  darkPalette: SheetPalette(
    dark: true,
    bg: Color(0xFF0F0D18),
    surface: Color(0xFF1A1628),
    field: Color(0xFF221D34),
    accent: Color(0xFFB59BF0),
    accentDeep: Color(0xFF6E4BC2),
    header: Color(0xFF4FA3C7),
    headerInk: Color(0xFFC9B6FF),
    ink: Color(0xFFEEEAF7),
    inkMuted: Color(0xFFA39DB5),
    danger: Color(0xFFFF5C9A),
    highlight: Color(0xFFC8E06B),
  ),
  titleStyle: SheetTitleStyle.rule,
  titleFont: null,
  titleUpper: false,
  rankBoxes: true,
  acIcon: SheetAcIcon.shirt,
  levelIcon: SheetLevelIcon.star,
  dyingIcon: SheetDyingIcon.skull,
  speedArrow: true,
  strikeFrames: true,
);
