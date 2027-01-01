import 'package:material_ui/material_ui.dart';

import '../../combat/capability.dart' show HotbarModePolicy;
import '../theme.dart';

/// Aparência e regras de modo da hotbar de um sistema. Cada sistema tem o
/// seu arquivo (`pf2e_hotbar.dart`, `sf2e_hotbar.dart`...) com a sua
/// [HotbarSkin]; a lógica (capacidades, custos, sub-abas) é a mesma de
/// `game_hotbar.dart`. Sistema novo: crie o arquivo dele e registre em
/// `hotbarSkinFor` (`hotbar_systems.dart`).
class HotbarSkin {
  const HotbarSkin({
    required this.id,
    required this.accent,
    required this.ink,
    required this.muted,
    required this.divider,
    required this.panel,
    required this.chip,
    required this.chipOn,
    required this.tab,
    required this.tabOn,
    this.tabInk,
    this.tabInkOn,
    this.scrollThumb,
    this.creatureAccent = HubColors.ember,
    this.font,
    this.policy = const HotbarModePolicy(),
    this.frame,
    this.screen,
  });

  final String id;

  /// Destaque (bordas ativas, atalho ligado, grupo escolhido).
  final Color accent;

  /// Texto e texto apagado dentro da barra.
  final Color ink;
  final Color muted;

  /// Linha entre as regiões.
  final Color divider;

  /// Fundo do painel (o de criatura troca a borda por [creatureAccent]).
  final BoxDecoration panel;
  final Color creatureAccent;

  /// Botões da barra de recursos (desligado/ligado).
  final BoxDecoration chip;
  final BoxDecoration chipOn;

  /// Abas da navegação embaixo (desligada/ligada).
  final BoxDecoration tab;
  final BoxDecoration tabOn;

  /// Texto das abas (padrão: [ink] e [accent]).
  final Color? tabInk;
  final Color? tabInkOn;

  /// Cor da barra de rolagem da hotbar (null: a do tema).
  final Color? scrollThumb;
  final String? font;

  /// O que cada modo de jogo mostra.
  final HotbarModePolicy policy;

  /// Moldura em volta do painel inteiro (aço do SF2e, rolo do pergaminho).
  final Widget Function(Widget child)? frame;

  /// Efeito por cima da área dos atalhos (linhas de varredura do monitor).
  final Widget Function(Widget child)? screen;

  TextStyle text(double size, {FontWeight? weight, Color? color}) =>
      TextStyle(fontSize: size, fontWeight: weight, color: color ?? ink, fontFamily: font);

  /// Painel com a borda de criatura (mestre controlando um monstro).
  BoxDecoration panelFor({required bool creature}) =>
      creature ? panel.copyWith(border: Border.all(color: creatureAccent.withValues(alpha: 0.7), width: 1.6)) : panel;

  /// Padrão do app (sistemas sem hotbar própria).
  static final hub = HotbarSkin(
    id: 'hub',
    accent: HubColors.gold,
    ink: HubColors.text,
    muted: HubColors.textMuted,
    divider: const Color(0xFFB3262B),
    panel: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [HubColors.panelLight.withValues(alpha: 0.95), HubColors.panel.withValues(alpha: 0.98)],
      ),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: HubColors.gold.withValues(alpha: 0.55), width: 1.4),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 18)],
    ),
    chip: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.3),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: HubColors.gold.withValues(alpha: 0.25)),
    ),
    chipOn: BoxDecoration(
      color: HubColors.gold.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: HubColors.gold.withValues(alpha: 0.9)),
    ),
    tab: BoxDecoration(
      color: HubColors.panel.withValues(alpha: 0.9),
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
      border: Border.all(color: HubColors.gold.withValues(alpha: 0.35)),
    ),
    tabOn: BoxDecoration(
      color: HubColors.panelLight,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
      border: Border.all(color: HubColors.gold.withValues(alpha: 0.9)),
    ),
  );
}
