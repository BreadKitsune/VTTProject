import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'skins/pf2e_skin.dart';
import 'skins/sf2e_skin.dart';

/// Cores da ficha. O padrão é o do app (escuro); Pathfinder e Starfinder
/// usam as cores das fichas oficiais (claras), cada um no seu arquivo em
/// `skins/`.
class SheetPalette {
  const SheetPalette({
    required this.dark,
    required this.bg,
    required this.surface,
    required this.field,
    required this.accent,
    required this.accentDeep,
    required this.header,
    required this.headerInk,
    required this.ink,
    required this.inkMuted,
    required this.danger,
    required this.highlight,
  });

  /// Ficha escura (tema do app) ou clara (fichas impressas).
  final bool dark;

  /// Fundo da ficha.
  final Color bg;

  /// Caixas (atributos, PV, valores).
  final Color surface;

  /// Campos de texto.
  final Color field;

  /// Cor principal: bordas, ícones, destaques (no app, o dourado).
  final Color accent;
  final Color accentDeep;

  /// Faixas e linhas dos títulos.
  final Color header;
  final Color headerInk;

  /// Texto.
  final Color ink;
  final Color inkMuted;

  /// Perigo: dano, condição, aviso.
  final Color danger;

  /// Segundo destaque (no app, o roxo).
  final Color highlight;

  static const hub = SheetPalette(
    dark: true,
    bg: HubColors.panel,
    surface: HubColors.panelLight,
    field: HubColors.panelLight,
    accent: HubColors.gold,
    accentDeep: HubColors.goldDeep,
    header: HubColors.gold,
    headerInk: HubColors.gold,
    ink: HubColors.text,
    inkMuted: HubColors.textMuted,
    danger: HubColors.ember,
    highlight: HubColors.arcane,
  );
}

/// Como os títulos de seção são desenhados.
enum SheetTitleStyle {
  /// Texto dourado em maiúsculas (padrão do app).
  plain,

  /// Faixa cheia com o texto claro (Pathfinder).
  band,

  /// Texto seguido de uma linha até o fim (Starfinder).
  rule,
}

/// Aparência da ficha de um sistema: cores, títulos e ícones próprios.
class SheetSkin {
  const SheetSkin({
    required this.id,
    required this.palette,
    this.titleStyle = SheetTitleStyle.plain,
    this.titleFont = headingFont,
    this.titleUpper = true,
    this.rankBoxes = false,
    this.acIcon = SheetAcIcon.shield,
    this.levelIcon = SheetLevelIcon.pill,
    this.dyingIcon = SheetDyingIcon.circle,
    this.speedArrow = false,
    this.strikeFrames = false,
    this.darkPalette,
  });

  final String id;
  final SheetPalette palette;
  final SheetTitleStyle titleStyle;
  final String? titleFont;
  final bool titleUpper;

  /// Proficiência como caixinhas T/E/M/L (fichas da Paizo) em vez de bolinhas.
  final bool rankBoxes;
  final SheetAcIcon acIcon;
  final SheetLevelIcon levelIcon;
  final SheetDyingIcon dyingIcon;

  /// Seta larga no deslocamento (Starfinder).
  final bool speedArrow;

  /// Seção de golpes com as molduras de corpo a corpo e à distância.
  final bool strikeFrames;

  /// Modo escuro da ficha (opção de cada jogador, só neste aparelho): as
  /// mesmas cores, com fundo escuro e as complementares trocando de papel.
  final SheetPalette? darkPalette;

  bool get isHub => id == 'hub';

  SheetSkin _withPalette(SheetPalette p) => SheetSkin(
        id: id,
        palette: p,
        titleStyle: titleStyle,
        titleFont: titleFont,
        titleUpper: titleUpper,
        rankBoxes: rankBoxes,
        acIcon: acIcon,
        levelIcon: levelIcon,
        dyingIcon: dyingIcon,
        speedArrow: speedArrow,
        strikeFrames: strikeFrames,
      );

  static const hub = SheetSkin(id: 'hub', palette: SheetPalette.hub);

  /// Aparência do sistema (as do app para os demais).
  static SheetSkin forSystem(String id, {bool dark = false}) {
    final skin = switch (id) {
      'pf2e' => pf2eSkin,
      'sf2e' => sf2eSkin,
      _ => hub,
    };
    return dark && skin.darkPalette != null ? skin._withPalette(skin.darkPalette!) : skin;
  }
}

enum SheetAcIcon { shield, shieldRibbon, shirt }

enum SheetLevelIcon { pill, banner, star }

enum SheetDyingIcon { circle, skull }

/// Leva a aparência da ficha a toda a árvore, inclusive aos diálogos e menus
/// abertos dela (por ser um InheritedTheme).
class SheetStyle extends InheritedTheme {
  const SheetStyle({super.key, required this.skin, required super.child});

  final SheetSkin skin;

  static SheetSkin of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SheetStyle>()?.skin ?? SheetSkin.hub;

  @override
  Widget wrap(BuildContext context, Widget child) => SheetStyle(skin: skin, child: child);

  @override
  bool updateShouldNotify(SheetStyle oldWidget) => oldWidget.skin.id != skin.id || oldWidget.skin.palette != skin.palette;

  /// Ficha com a aparência do sistema: troca também o tema do Material
  /// (campos, abas, menus) para as cores da ficha.
  static Widget apply(SheetSkin skin, Widget child) {
    final p = skin.palette;
    return SheetStyle(
      skin: skin,
      child: skin.isHub ? child : Builder(builder: (context) => Theme(data: sheetTheme(Theme.of(context), p), child: child)),
    );
  }
}

extension SheetPaletteContext on BuildContext {
  /// Cores da ficha em uso (as do app fora da ficha).
  SheetPalette get palette => SheetStyle.of(this).palette;
}

/// Tema a partir das cores da ficha (dicas continuam as do app).
ThemeData sheetTheme(ThemeData base, SheetPalette p) {
  final brightness = p.dark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: brightness,
    primary: p.accent,
    secondary: p.header,
    surface: p.surface,
    onSurface: p.ink,
    error: p.danger,
  );
  return base.copyWith(
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.surface,
    textTheme: (p.dark ? ThemeData.dark() : ThemeData.light()).textTheme.apply(bodyColor: p.ink, displayColor: p.ink),
    iconTheme: IconThemeData(color: p.ink),
    dividerColor: p.accent.withValues(alpha: 0.35),
    cardTheme: CardThemeData(
      color: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: p.accent.withValues(alpha: 0.5))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.accent, width: 1.5)),
    ),
    popupMenuTheme: PopupMenuThemeData(color: p.surface, textStyle: TextStyle(color: p.ink)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.field,
      labelStyle: TextStyle(color: p.inkMuted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: p.accent.withValues(alpha: 0.6))),
    ),
    tabBarTheme: TabBarThemeData(labelColor: p.accent, unselectedLabelColor: p.inkMuted, indicatorColor: p.accent),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent, linearTrackColor: p.accent.withValues(alpha: 0.15)),
  );
}
