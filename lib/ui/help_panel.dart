import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import 'theme.dart';

/// Ajuda na barra lateral: como usar o app, para jogadores e para o mestre.
class HelpPanel extends StatelessWidget {
  const HelpPanel({super.key, required this.isDm});
  final bool isDm;

  static const _player = <(String, String, String, String, IconData)>[
    ('Sua ficha', 'Your sheet',
        'Abra "Fichas" na barra lateral. A aba Geral tem atributos, perícias, salvaguardas e PV; Classe mostra habilidades e talentos; Magias, os espaços e as magias; Inventário, a mochila em grade e os espaços de equipamento. Toque num valor para rolar.',
        'Open "Sheets" in the sidebar. General has attributes, skills, saves and HP; Class shows features and feats; Spells, slots and spells; Inventory, the grid backpack and equipment slots. Tap a value to roll.',
        Icons.badge_outlined),
    ('Hotbar', 'Hotbar',
        'A barra de baixo tem os atalhos do seu personagem: Testes (atributos, perícias, salvaguardas), ataques com a mão principal e a secundária, ações básicas (Caminhar, Esconder-se...), magias e ações que os itens dão. Em combate, cada atalho gasta as ações do turno; "Encerrar turno" devolve tudo. No celular ela abre pela seta.',
        'The bottom bar holds your shortcuts: Checks (attributes, skills, saves), main and off-hand attacks, basic actions (Stride, Hide...), spells and item actions. In combat each shortcut spends turn actions; "End turn" restores them. On phones it opens with the arrow.',
        Icons.view_week_outlined),
    ('Mover o token', 'Moving your token',
        'Arraste o seu token no mapa. A régua mostra a distância e, em combate, o limite do seu deslocamento. Paredes e casas intransitáveis bloqueiam o caminho.',
        'Drag your token on the map. The ruler shows distance and, in combat, your speed limit. Walls and impassable cells block the way.',
        Icons.open_with),
    ('Luz e névoa', 'Light and fog',
        'Você só vê o que o seu personagem vê. No escuro, só a luz das tochas e a visão no escuro revelam o mapa; o meio sol no token indica penumbra.',
        'You only see what your character sees. In the dark, only torchlight and darkvision reveal the map; the half sun on a token means dim light.',
        Icons.wb_twilight),
    ('Itens e dinheiro', 'Items and money',
        'O Compêndio de itens mostra todos os itens, preços e graus. Quem entrega itens é o mestre. Itens de cura têm o botão "Usar" no inventário. O dinheiro fica no topo do inventário.',
        'The Item compendium lists every item, price and grade. The GM hands out items. Healing items have a "Use" button in the inventory. Money sits at the top of the inventory.',
        Icons.inventory_2_outlined),
    ('Subir de nível', 'Leveling up',
        'O mestre dá XP ou marcos. Quando houver nível novo, o assistente mostra as habilidades, as escolhas (como estilo de luta), os talentos com busca e os aumentos de atributo com + e -.',
        'The GM awards XP or milestones. When a level is ready, the wizard shows features, choices (like fighting style), searchable feats and attribute increases with + and -.',
        Icons.upgrade),
    ('Dados', 'Dice',
        'O painel de dados rola qualquer expressão (2d6+3, 4d6kh3...) e guarda o histórico para todos verem.',
        'The dice panel rolls any expression (2d6+3, 4d6kh3...) and keeps a shared history.',
        Icons.casino_outlined),
  ];

  static const _dm = <(String, String, String, String, IconData)>[
    ('Pôr tokens no mapa', 'Placing tokens',
        'Arraste a ficha de um jogador da barra lateral para o mapa para criar o token dele. Arraste uma criatura do Compêndio de monstros para criar o token com PV e ficha. Ctrl+C / Ctrl+V copia o token selecionado para a casa sob o mouse.',
        'Drag a player sheet from the sidebar onto the map to create their token. Drag a creature from the Monster compendium to create a token with HP and stat block. Ctrl+C / Ctrl+V copies the selected token to the cell under the mouse.',
        Icons.person_pin_circle_outlined),
    ('Criaturas e NPCs', 'Creatures and NPCs',
        'Duplo clique numa criatura abre o menu: ficha, disposição (Amigável, Neutro, Hostil), forçar no combate e caminho programado. Monstros do compêndio entram hostis e NPCs, neutros. No compêndio há as abas Existentes, NPCs e Customizadas, com criação pelas regras de criaturas.',
        'Double-click a creature to open its menu: stat block, disposition (Friendly, Neutral, Hostile), force into combat and programmed path. Compendium monsters start hostile and NPCs neutral. The compendium has Existing, NPCs and Custom tabs, with creature-building rules.',
        Icons.pest_control_outlined),
    ('Caminhos', 'Paths',
        'No menu do duplo clique, mova o token para cada ponto e toque em "Adicionar caminho". Na exploração ele anda sozinho a cada 6 segundos; em turnos, um passo por "Avançar turno"; em combate, um passo no turno dele.',
        'In the double-click menu, move the token to each point and tap "Add path". In exploration it walks every 6 seconds; in turns, one step per "Advance turn"; in combat, one step on its turn.',
        Icons.route),
    ('Combate', 'Combat',
        'O combate só começa com tokens de jogadores no mapa. Entram jogadores, aliados, hostis a até 12 casas de algum jogador e neutros que você forçar. Na iniciativa, aliados aparecem com contorno verde, hostis vermelho e neutros amarelo.',
        'Combat only starts with player tokens on the map. Players, allies, hostiles within 12 cells of a player and neutrals you force join. In the initiative list, allies have a green outline, hostiles red and neutrals yellow.',
        Icons.sports_kabaddi),
    ('Editor de mapas', 'Map editor',
        'Pinte tiles, apague, coloque luzes (valor 15, que cai 1 por casa) e escolha a iluminação: sol (claro), meio sol (penumbra) ou sol apagado (escuro). Tiles podem emitir luz com a tag "luz:X", como a lava. O vidro barra a passagem mas deixa ver. "Gerar masmorra" cria salas e corredores com o chão e os muros que você escolher.',
        'Paint tiles, erase, place lights (value 15, dropping 1 per cell) and pick lighting: sun (bright), half sun (dim) or dark sun (dark). Tiles can emit light with the "light:X" tag, like lava. Glass blocks movement but not sight. "Generate dungeon" builds rooms and corridors with the floor and walls you choose.',
        Icons.edit_location_alt_outlined),
    ('Mapa-mundi e estelar', 'World and star map',
        'Importe a imagem do mundo e contorne regiões, ou monte o mapa estelar com planetas, nebulosas, buracos negros e de minhoca. Marque onde o grupo está e mostre aos jogadores quando quiser.',
        'Import the world image and outline regions, or build the star map with planets, nebulas, black holes and wormholes. Mark where the party is and show it to players whenever you like.',
        Icons.public),
    ('Itens, XP e música', 'Items, XP and music',
        'Entregue itens pelo Compêndio de itens ou crie itens próprios no Criador de itens. Só o mestre dá XP e marcos. A playlist toca para todos e pode trocar sozinha conforme o clima do mapa e o combate.',
        'Hand out items from the Item compendium or make your own in the Item creator. Only the GM awards XP and milestones. The playlist plays for everyone and can switch automatically with map mood and combat.',
        Icons.auto_fix_high),
    ('Multiplayer', 'Multiplayer',
        'Você hospeda a sala; os jogadores entram pelo código e senha na rede local (ou pelo IP:porta na internet). Todos precisam estar na mesma versão do app.',
        'You host the room; players join with the code and password on the local network (or IP:port over the internet). Everyone needs the same app version.',
        Icons.wifi),
  ];

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final pt = s.language == AppLanguage.pt;
    Widget section(String title, List<(String, String, String, String, IconData)> items) =>
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
            child: Text(title, style: const TextStyle(fontFamily: headingFont, fontSize: 18, color: HubColors.gold)),
          ),
          for (final (tPt, tEn, bPt, bEn, icon) in items)
            Card(
              child: ExpansionTile(
                leading: Icon(icon, color: HubColors.gold),
                title: Text(pt ? tPt : tEn),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [Align(alignment: Alignment.centerLeft, child: Text(pt ? bPt : bEn))],
              ),
            ),
        ]);
    return ListView(padding: const EdgeInsets.all(12), children: [
      section(s.t('help.players'), _player),
      if (isDm) section(s.t('help.dm'), _dm),
    ]);
  }
}
