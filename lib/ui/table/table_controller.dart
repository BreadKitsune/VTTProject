import 'package:flutter/foundation.dart';

import '../../table/table_map.dart';

enum TableTool { move, paint, erase, light }

/// Estado compartilhado da mesa: mapas, mapa ativo e ferramentas do editor.
/// A mesa e o painel "Editor de mapas" da barra lateral usam o mesmo controle.
class TableController extends ChangeNotifier {
  TableController(this.campaign, {required this.onSaved}) {
    reload();
  }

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
    activeId = maps.any((m) => m.id == wanted) ? wanted! : maps.first.id;
    version++;
    notifyListeners();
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
    campaign['activeMap'] = activeId;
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
