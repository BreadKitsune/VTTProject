import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import '../sheet_style.dart';

/// Ficha do Pathfinder 2e: cores da ficha oficial (pergaminho, painéis
/// marrom-avermelhados, faixas azul-marinho), CA no escudo com fita e
/// proficiência em caixinhas T/E/M/L.
const pf2eSkin = SheetSkin(
  id: 'pf2e',
  palette: SheetPalette(
    dark: false,
    bg: Color(0xFFEAEADE),
    surface: Color(0xFFF7F5EC),
    field: Colors.white,
    accent: Color(0xFF964E42),
    accentDeep: Color(0xFF6E2A22),
    header: Color(0xFF062A66),
    headerInk: Colors.white,
    ink: Color(0xFF221C18),
    inkMuted: Color(0xFF6A5F55),
    danger: Color(0xFFB3261E),
    highlight: Color(0xFF062A66),
  ),
  // Modo escuro: o azul-marinho (complementar do marrom-avermelhado) vira o
  // fundo, o pergaminho vira o texto e as faixas passam a ser vinho.
  darkPalette: SheetPalette(
    dark: true,
    bg: Color(0xFF0A1428),
    surface: Color(0xFF14213D),
    field: Color(0xFF1B2A4A),
    accent: Color(0xFFE0957F),
    accentDeep: Color(0xFF8E3A2E),
    header: Color(0xFF7A2F25),
    headerInk: Color(0xFFEAEADE),
    ink: Color(0xFFEAEADE),
    inkMuted: Color(0xFFA9B0C2),
    danger: Color(0xFFFF6B5B),
    highlight: Color(0xFF8FB2F0),
  ),
  titleStyle: SheetTitleStyle.band,
  titleFont: headingFont,
  rankBoxes: true,
  acIcon: SheetAcIcon.shieldRibbon,
  levelIcon: SheetLevelIcon.banner,
  strikeFrames: true,
);
