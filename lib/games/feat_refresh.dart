/// A ficha guarda uma cópia do talento escolhido (nome, resumo, texto) no
/// idioma em que ele foi escolhido. Ao abrir a campanha, os talentos que vêm
/// dos catálogos (`_feats.json` com `foundryUuid`) voltam a mostrar o texto
/// do idioma atual. O ID local e o resto da cópia (nível, escolhas,
/// parâmetros) ficam: hotbar e automação apontam para eles.
class FeatTextRefresh {
  FeatTextRefresh(Iterable<Map<String, dynamic>> feats) {
    for (final f in feats) {
      final uuid = f['foundryUuid'];
      if (uuid is! String) continue;
      _byUuid[uuid] = f;
      _byId['${f['id']}'] = f;
    }
  }

  static const fields = ['name', 'summary', 'text', 'prereq'];

  final _byUuid = <String, Map<String, dynamic>>{};
  final _byId = <String, Map<String, dynamic>>{};

  bool get isEmpty => _byUuid.isEmpty;

  /// Atualiza no lugar. Talento personalizado e UUID de outro sistema ficam
  /// como estão. Idempotente.
  void refresh(Iterable<Map<String, dynamic>> saved) {
    for (final feat in saved) {
      if (feat['custom'] == true) continue;
      final uuid = feat['foundryUuid'];
      final source = uuid is String ? _byUuid[uuid] : _byId['${feat['id']}'];
      if (source == null) continue;
      feat['foundryUuid'] = source['foundryUuid'];
      for (final k in fields) {
        final v = source[k];
        if (v == null) continue;
        feat[k] = v is Map ? Map<String, dynamic>.from(v) : v;
      }
      feat.remove('namePt');
    }
  }
}
