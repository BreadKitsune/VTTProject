import 'package:material_ui/material_ui.dart';

import 'system_sidebar.dart';

/// Barra lateral do Pathfinder 2e. Mudar aqui não mexe no outro sistema.
const pf2eSidebar = SystemSidebar(
  panels: ['sheets', 'rules', 'house', 'docs', 'notes', 'quests', 'rest', 'dice', 'bestiary', 'itemc', 'spellc', 'stash', 'help', 'settings', 'maps', 'map', 'world', 'music'],
  dmPanels: {'maps', 'map', 'world', 'music'},
  compactable: {'bestiary', 'itemc'},
  portraitPanels: {'sheets', 'rules', 'house', 'docs', 'notes', 'quests', 'dice', 'bestiary', 'itemc', 'spellc', 'stash', 'help', 'maps', 'music', 'settings'},
  icons: {
    'sheets': Icons.badge_outlined,
    'inventory': Icons.backpack_outlined,
    'rules': Icons.menu_book_outlined,
    'house': Icons.gavel,
    'docs': Icons.picture_as_pdf_outlined,
    'notes': Icons.sticky_note_2_outlined,
    'quests': Icons.checklist,
    'rest': Icons.bedtime_outlined,
    'dice': Icons.casino_outlined,
    'map': Icons.palette_outlined,
    'settings': Icons.tune,
    'maps': Icons.collections_outlined,
    'music': Icons.queue_music,
    'bestiary': Icons.pest_control_outlined,
    'itemc': Icons.inventory_2_outlined,
    'spellc': Icons.auto_stories_outlined,
    'stash': Icons.inventory_outlined,
    'help': Icons.help_outline,
  },
  worldIcon: Icons.travel_explore,
  // Compêndios: janela larga com os filtros ao lado (José, 24/12).
  sizes: {
    'sheets': (340, null),
    'rules': (820, null),
    'bestiary': (860, 680),
    'itemc': (860, 680),
    'spellc': (860, 680),
    'world': (400, null),
    'music': (420, null),
  },
);
