import 'package:flutter/foundation.dart';

import '../../combat/targeting.dart';
import '../../table/table_map.dart';

enum TableTool { move, paint, erase, light }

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

  /// Muda a cada alteração; névoa e camada do mapa só recalculam quando muda.
  int version = 0;

  /// Alvo sendo escolhido para um ataque/magia (null = nenhum).
  TargetRequest? targeting;

  /// A mesa passa a vez (o mestre registra; a tela da campanha usa quando um
  /// jogador encerra o próprio turno).
  VoidCallback? requestNextTurn;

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
  TableMap blankMap(String name, {String fill = 'stone', int width = 8, int height = 8}) {
    final m = TableMap(id: TableMap.newId(), name: name, width: width, height: height);
    for (var y = 0; y < m.height; y++) {
      for (var x = 0; x < m.width; x++) {
        m.tiles[m.key(x, y)] = fill;
      }
    }
    return m;
  }

  /// Grava os mapas no estado da campanha e avisa quem estiver ouvindo.
  void save() {
    version++;
    campaign['maps'] = maps.map((m) => m.toJson()).toList();
    if (!isClient) campaign['activeMap'] = activeId;
    campaign['playerMap'] = playerMapId;
    notifyListeners();
    onSaved();
  }

  /// Só redesenha (sem gravar), ex.: durante uma pincelada.
  void touch() {
    version++;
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
