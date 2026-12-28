import 'package:material_ui/material_ui.dart';

import 'pf2e_sidebar.dart';
import 'sf2e_sidebar.dart';

/// Barra lateral da campanha de um sistema: quais painéis, em que ordem,
/// ícones, tamanho das janelas e quais giram o celular para retrato. Cada
/// sistema tem o próprio arquivo (José, 28/12) para ser editado sozinho.
class SystemSidebar {
  const SystemSidebar({
    required this.panels,
    required this.dmPanels,
    required this.compactable,
    required this.portraitPanels,
    required this.icons,
    required this.worldIcon,
    required this.sizes,
  });

  /// Painéis na ordem em que aparecem.
  final List<String> panels;

  /// Só o mestre vê.
  final Set<String> dmPanels;

  /// Janelas que podem ser reduzidas (semiabertas).
  final Set<String> compactable;

  /// No celular, giram a tela para retrato.
  final Set<String> portraitPanels;
  final Map<String, IconData> icons;

  /// Ícone do mapa-múndi (estrelas ou terras).
  final IconData worldIcon;

  /// Tamanho da janela no computador (largura, altura; null = padrão).
  final Map<String, (double?, double?)> sizes;

  IconData icon(String id) => id == 'world' ? worldIcon : icons[id] ?? Icons.circle;
}

/// A barra lateral do sistema (sistema sem arquivo próprio usa a do PF2e).
SystemSidebar sidebarFor(String systemId) => switch (systemId) {
      'sf2e' => sf2eSidebar,
      _ => pf2eSidebar,
    };
