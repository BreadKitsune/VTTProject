import 'dart:convert';

import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';

import '../../combat/targeting.dart';
import '../../table/table_map.dart';

enum TableTool { move, paint, erase, light, draw }

/// Camada do editor de mapas (paleta).
enum EditLayer { floor, liquid, relief, wall, object }

/// Ferramentas de cada camada.
const layerTools = {
  EditLayer.floor: ['brush', 'line', 'rect', 'circle', 'poly', 'erase'],
  EditLayer.liquid: ['brush', 'river', 'rect', 'circle', 'poly', 'erase'],
  // "Relevo" agora é só das rampas; o nível vem junto com o chão.
  EditLayer.relief: ['brush', 'rect', 'circle', 'poly', 'ramp', 'erase'],
  EditLayer.wall: ['line', 'rect', 'circle', 'poly', 'curve', 'erase'],
  EditLayer.object: ['door', 'chest', 'furniture', 'tree', 'treeBrush', 'select', 'erase'],
};

/// Estado compartilhado da mesa: mapas, mapa ativo e ferramentas do editor.
/// A mesa e o painel "Editor de mapas" da barra lateral usam o mesmo controle.
class TableController extends ChangeNotifier {
  TableController(this.campaign, {required this.onSaved, this.isClient = false}) {
    reload();
  }

  /// Jogador: vê sempre o mapa ativo para os jogadores (escolhido pelo mestre).
  final bool isClient;

  /// Mapa que os jogadores estão vendo. O mestre pode olhar/editar outro
  /// mapa sem trocar o dos jogadores.
  late String playerMapId;

  /// Estado da campanha (save.campaign).
  Map<String, dynamic> campaign;

  /// Chamado depois de gravar os mapas no estado da campanha.
  final VoidCallback onSaved;

  final List<TableMap> maps = [];
  late String activeId;
  TableTool tool = TableTool.move;
  String paint = 'stone';
  bool playerView = false;

  // ---------- Editor de mapas por camadas
  EditLayer layer = EditLayer.floor;
  String shapeTool = 'brush';
  String floorTile = 'floor/green_grass';
  String wallTile = 'wall/stone_brick';
  String doorTile = 'door/wooden';
  String chestTile = objectCatalog.first.id;

  // Mobília: peça, giro (quartos de volta) e se bloqueia a passagem.
  String furnitureTile = furnitureCatalog.first.id;
  int furnitureRot = 0;
  bool furnitureSolid = furnitureCatalog.first.solid;

  /// Escolhe a peça de mobília (o bloqueio volta ao padrão dela).
  void pickFurniture(String id) {
    furnitureTile = id;
    furnitureSolid = furnitureDef(id)?.solid ?? false;
    setShapeTool('furniture');
  }

  // Árvores: estilo da copa e do tronco, copa (casas), tronco sólido e
  // densidade do pincel (árvores por casa dentro do pincel).
  String treeTop = 'oak_forest';
  String treeBottom = 'oak_forest';
  double treeCanopy = 3;
  bool treeSolid = true;
  bool treeVary = true;
  double treeDensity = 0.12;
  String liquidTile = 'liquid/shallow_water';
  String reliefTile = 'relief/rock';

  /// Relevo pintado agora ([TableMap.minLevel] a [TableMap.maxLevel];
  /// [TableMap.abyssLevel] = abismo; [TableMap.bridgeBrush] = ponte).
  int? reliefLevel = 0; // null = manter o relevo ao pintar o chão

  /// Trapaças do mestre: mover tokens para qualquer lugar sem gastar
  /// movimento nem turno (empurrões, magias). Empurrado para abismo ou
  /// tile de morte, o token cai.
  bool cheats = false;

  /// Modo de edição (editor de mapas aberto): o mestre não mexe nos tokens
  /// e o tempo da mesa fica parado.
  bool editMode = false;

  /// Mestre: quando mexeu pelo anel do token em PV, condições, bônus ou
  /// movimento de cada ficha. A cópia que o jogador manda logo depois ainda
  /// não tem a mudança e não pode desfazê-la (ver [dmOwns]).
  final Map<String, DateTime> dmTouched = {};

  void touchByDm(String characterId) => dmTouched[characterId] = DateTime.now();

  /// A mudança do mestre nesta ficha ainda pode estar a caminho do jogador.
  bool dmOwns(String characterId) {
    final t = dmTouched[characterId];
    return t != null && DateTime.now().difference(t) < const Duration(seconds: 4);
  }

  /// Régua de distância ligada pelo botão da barra lateral (ou Alt segurado).
  bool ruler = false;

  /// Alerta num ponto do mapa (régua): a tela da campanha manda para todos.
  void Function(Map<String, dynamic> ping)? onPing;

  /// Raio do pincel em pixels do mapa (24 = meia casa).
  double brush = 24;

  /// Pincel e linha do chão com borda suave (transição de terreno).
  bool softBrush = true;

  /// Escala da espessura dos muros (1 = 1/4 de casa).
  double wallThickness = 1;

  /// Muros novos vão até o teto (barram quem voa)?
  bool wallBlocksFly = false;

  /// Encaixar na grade (meia casa; retângulo na casa inteira).
  bool snap = true;
  bool doubleDoor = false;
  bool doorOpenable = true;

  // Desfazer do editor (até 5 passos), por mapa.
  final List<(String, String)> _undo = [];
  bool get canUndo => _undo.any((u) => u.$1 == activeId);

  /// Guarda o estado das camadas antes de uma mudança.
  void pushUndo() {
    final m = map;
    _undo.add((m.id, jsonEncode({...m.toJson(), 'tokens': const [], 'explored': const []})));
    while (_undo.length > 5) {
      _undo.removeAt(0);
    }
  }

  void undo() {
    final i = _undo.lastIndexWhere((u) => u.$1 == activeId);
    if (i < 0) return;
    final old = TableMap.fromJson(jsonDecode(_undo.removeAt(i).$2) as Map<String, dynamic>);
    final m = map;
    if (old.width != m.width || old.height != m.height) return;
    m.floors
      ..clear()
      ..addAll(old.floors);
    m.drawLayers
      ..clear()
      ..addAll(old.drawLayers);
    m.walls
      ..clear()
      ..addAll(old.walls);
    m.doors
      ..clear()
      ..addAll(old.doors);
    // Baús voltam ao lugar/textura do passo desfeito; o conteúdo atual fica
    // (itens já pegos não reaparecem).
    final now = {for (final c in m.chests) c.id: c};
    m.chests
      ..clear()
      ..addAll([
        for (final c in old.chests)
          if (now[c.id] case final cur?)
            ChestObj(id: c.id, tile: c.tile, x: c.x, y: c.y, name: c.name, items: cur.items, money: cur.money, rev: cur.rev, locked: cur.locked)
          else
            c,
      ]);
    m.trees
      ..clear()
      ..addAll(old.trees);
    m.furniture
      ..clear()
      ..addAll(old.furniture);
    m.liquids
      ..clear()
      ..addAll(old.liquids);
    m.elev = old.elev;
    m.reliefShapes
      ..clear()
      ..addAll(old.reliefShapes);
    m.cliffTiles
      ..clear()
      ..addAll(old.cliffTiles);
    m.bridges
      ..clear()
      ..addAll(old.bridges);
    m.bridgeLevels
      ..clear()
      ..addAll(old.bridgeLevels);
    m.ramps
      ..clear()
      ..addAll(old.ramps);
    m.tints
      ..clear()
      ..addAll(old.tints);
    m.layersChanged();
    save();
  }

  void setLayer(EditLayer l) {
    layer = l;
    shapeTool = layerTools[l]!.first;
    tool = TableTool.draw;
    notifyListeners();
  }

  void setShapeTool(String t) {
    shapeTool = t;
    tool = TableTool.draw;
    notifyListeners();
  }

  /// Portas que o jogador abriu/fechou (vão para o mestre no próximo envio).
  final List<Map<String, dynamic>> doorRequests = [];

  /// Abre/fecha uma porta. Jogador: muda na hora e pede ao mestre.
  void toggleDoor(DoorObj d) {
    d.open = !d.open;
    map.layersChanged();
    if (isClient) doorRequests.add({'mapId': activeId, 'id': d.id, 'open': d.open});
    save();
  }

  /// Muda a cada alteração; névoa e camada do mapa só recalculam quando muda.
  int version = 0;

  /// Alvo sendo escolhido para um ataque/magia (null = nenhum).
  TargetRequest? targeting;

  /// A mesa passa a vez (o mestre registra; a tela da campanha usa quando um
  /// jogador encerra o próprio turno).
  VoidCallback? requestNextTurn;

  /// Token empurrado para abismo ou tile de morte: cai (a mesa decide).
  void Function(MapToken t)? fallCheck;

  /// Em turnos/combate, [mover] saiu do alcance corpo a corpo de
  /// [reactors] sem se desengajar (gatilho do ataque de oportunidade).
  void Function(MapToken mover, List<MapToken> reactors)? onLeaveReach;

  /// Mestre moveu um token pela trapaça e ele caiu [levels] níveis (4+).
  void Function(MapToken token, int levels)? onFall;

  /// Começo do turno de um token (auras e gatilhos das habilidades).
  void Function(MapToken token)? onTurnStart;

  /// Fim do turno de um token (auras e gatilhos "no fim do turno").
  void Function(MapToken token)? onTurnEnd;

  /// O token andou uma casa (gatilho "ao andar").
  void Function(MapToken token)? onStep;

  /// Exploração: passou uma rodada (6 s) no relógio do mestre.
  VoidCallback? onClockTick;

  /// O combate começou com estes tokens (dispara as passivas de início).
  void Function(List<MapToken> fighters)? onCombatStart;

  /// Mestre: chamado antes de passar a vez (ponto para desfazer o turno).
  VoidCallback? beforeTurn;

  /// Mestre: desfazer a última ação / o último turno (null = nada a desfazer).
  VoidCallback? undoAction;
  VoidCallback? undoTurn;

  void startTargeting(TargetRequest r) {
    targeting?.onCancel?.call(); // trocar de ação devolve a anterior
    targeting = r;
    notifyListeners();
  }

  /// Celular (José, 30/12): token escolhido para pôr no mapa com o próximo
  /// toque (BlankTokenDrag, CharacterDrag ou CreatureDrag).
  Object? placing;
  void setPlacing(Object? p) {
    placing = p;
    notifyListeners();
  }

  /// Textos flutuantes novos no estado da campanha: redesenha a mesa.
  void floatsChanged() => notifyListeners();

  /// Cancela sem fazer a ação: o que ela gastou volta.
  void cancelTargeting() {
    final r = targeting;
    targeting = null;
    r?.onCancel?.call();
    notifyListeners();
  }

  /// Ação confirmada: só fecha a escolha de alvo (o gasto fica).
  void finishTargeting() {
    targeting = null;
    notifyListeners();
  }

  TableMap get map => maps.firstWhere((m) => m.id == activeId);

  /// Relê os mapas do estado da campanha (ex.: atualização vinda do mestre).
  void reload([Map<String, dynamic>? newCampaign]) {
    if (newCampaign != null) campaign = newCampaign;
    maps
      ..clear()
      ..addAll(((campaign['maps'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => TableMap.fromJson(Map<String, dynamic>.from(m))));
    if (maps.isEmpty) maps.add(blankMap('Mapa 1'));
    final wanted = campaign['activeMap'] as String?;
    final dmView = maps.any((m) => m.id == wanted) ? wanted! : maps.first.id;
    final pm = campaign['playerMap'] as String?;
    playerMapId = maps.any((m) => m.id == pm) ? pm! : dmView;
    activeId = isClient ? playerMapId : (_dmViewKept(dmView));
    version++;
    notifyListeners();
  }

  // O mestre mantém o mapa que estava olhando ao receber atualizações.
  String _dmViewKept(String fromSave) {
    try {
      if (maps.any((m) => m.id == activeId)) return activeId;
    } catch (_) {}
    return fromSave;
  }

  /// O mapa que o mestre está olhando é o dos jogadores?
  bool get viewingPlayerMap => activeId == playerMapId;

  /// Mestre: torna [id] o mapa ativo para os jogadores.
  void setPlayerMap(String id) {
    playerMapId = id;
    save();
  }

  /// Mapa novo: começa pequeno (8×8) para entrar rápido; o mestre aumenta
  /// em "Configurar mapa" se quiser.
  TableMap blankMap(String name, {String fill = '', int width = 8, int height = 8}) {
    final m = TableMap(id: TableMap.newId(), name: name, width: width, height: height);
    // Começa "vazio" (blank); com [fill], o chão todo dessa textura.
    if (fill.isNotEmpty) {
      m.floors.add(FloorShape(
          id: TableMap.newId(), tile: fill, kind: 'rect', pts: [Offset.zero, Offset(m.pixelSize.width, m.pixelSize.height)]));
    }
    return m;
  }

  /// Seleção manual do grid sobre a imagem (caixa de uma casa, px do mapa).
  Rect? gridPick;

  /// Resposta de "Centralizar o grid no desenho?" ao desenhar a casa do grid
  /// (calibrar ou selecionar à mão): true = a casa desenhada vira uma casa
  /// do grid; false = o grid parte do canto superior esquerdo da imagem.
  bool gridCenter = true;

  /// Altura da ponte do pincel de ponte (null = a das bordas, automática).
  int? bridgeHeight;

  /// Mestre: altura de onde olha o mapa (pontes acima dela ficam só como
  /// sombra). Null = vê tudo.
  int? viewLevel;

  /// Filtro de visão do mestre: 'manual' (o seletor de altitude), 'ground'
  /// (sempre o solo), 'top' (sempre o ponto mais alto) ou 'players' (o ponto
  /// mais alto onde há jogadores).
  String viewMode = 'manual';

  /// Mestre vê dentro das copas das árvores (folhagem semitransparente).
  bool seeCanopies = false;

  /// Turnos/combate: a altitude acompanha o token da vez (para todos).
  bool followTurn = true;

  /// Camada de desenho ativa ('' = Base): o chão novo vai para ela.
  String drawLayer = '';

  /// Jogador vai abrir/fechar uma porta com [token]: false cancela (sem
  /// ação sobrando no turno). A tela da campanha gasta a ação.
  bool Function(MapToken token)? onDoorAction;

  /// Fecha o editor de mapas (a hotbar de desenho pede; a tela da campanha decide).
  VoidCallback? onExitEditor;

  /// Grava os mapas no estado da campanha e avisa quem estiver ouvindo.
  void save() {
    version++;
    for (final m in maps) {
      // Pilha de itens no chão que ficou vazia some (qualquer caminho:
      // retirada, mestre apagando o item, juntar pilhas).
      if (!isClient) m.pruneDrops();
      m.layersChanged(); // a assinatura é refeita só se algo mudou de fato
    }
    campaign['maps'] = maps.map((m) => m.toJson()).toList();
    if (!isClient) campaign['activeMap'] = activeId;
    campaign['playerMap'] = playerMapId;
    notifyListeners();
    onSaved();
  }

  /// Só redesenha (sem gravar), ex.: durante uma pincelada.
  void touch() {
    version++;
    map.layersChanged();
    notifyListeners();
  }

  void setTool(TableTool t) {
    tool = t;
    notifyListeners();
  }

  void setPaint(String id) {
    paint = id;
    tool = TableTool.paint;
    notifyListeners();
  }

  void setPlayerView(bool v) {
    playerView = v;
    notifyListeners();
  }

  void selectMap(String id) {
    activeId = id;
    save();
  }
}
