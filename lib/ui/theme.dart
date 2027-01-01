import 'package:material_ui/material_ui.dart';

import '../core/platform.dart' show phoneLayout;

/// Paleta do hub: preto profundo, roxo arcano e dourado.
class HubColors {
  static const background = Color(0xFF07050D);
  static const panel = Color(0xFF15101F);
  static const panelLight = Color(0xFF231A33);
  static const gold = Color(0xFFE8C26A);
  static const goldDeep = Color(0xFFB0812F);
  static const arcane = Color(0xFF7B4DFF);
  static const ember = Color(0xFFFF5A3C);
  static const text = Color(0xFFF1EADB);
  static const textMuted = Color(0xFFA79FB5);
}

const titleFont = 'CinzelDecorative';
const headingFont = 'Cinzel';

ThemeData buildHubTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: HubColors.arcane,
    brightness: Brightness.dark,
    primary: HubColors.gold,
    secondary: HubColors.arcane,
    surface: HubColors.panel,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: HubColors.background,
    // Celular (José, 30/12): botões e campos no menor tamanho que ainda se toca bem.
    visualDensity: phoneLayout ? VisualDensity.compact : null,
    materialTapTargetSize: phoneLayout ? MaterialTapTargetSize.shrinkWrap : null,
    textTheme: ThemeData.dark().textTheme.apply(
          bodyColor: HubColors.text,
          displayColor: HubColors.text,
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontFamily: headingFont,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: HubColors.gold,
        letterSpacing: 1.2,
      ),
    ),
    cardTheme: CardThemeData(
      color: HubColors.panel.withValues(alpha: 0.92),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: HubColors.gold.withValues(alpha: 0.25)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: HubColors.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: HubColors.gold.withValues(alpha: 0.35)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: HubColors.panelLight.withValues(alpha: 0.6),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 900),
      decoration: BoxDecoration(
        color: HubColors.panelLight,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.4)),
      ),
      textStyle: const TextStyle(color: HubColors.text, fontSize: 13),
    ),
  );
}
