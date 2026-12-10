/// Ancestralidades em arquivos próprios (`games/<sistema>/ancestries/*.json`),
/// gerados pelo importador de planilhas (`tools/ancestry_import`).
///
/// Cada arquivo traz uma ancestralidade inteira: heranças, habilidades,
/// talentos, escolhas (tamanho, variante, ataque natural) e a mecânica de
/// cada registro em `grants`/`grantedActions`/`situational`. Ao carregar o
/// sistema, o arquivo substitui a entrada de mesmo `id` (ou de um dos
/// `aliases`, ex.: `anao` no lugar do antigo `dwarf`) na lista `ancestries`.
library;

/// Campos da entrada antiga que o arquivo novo herda se não trouxer.
const _inherited = ['physical', 'progression', 'heritageLabel'];

/// Junta [files] (cada um uma ancestralidade) em `system['ancestries']`.
/// As heranças versáteis, iguais para todas as ancestralidades, entram no
/// fim da lista de heranças de cada arquivo novo.
void mergeAncestryFiles(Map<String, dynamic> system, Iterable<Map<String, dynamic>> files) {
  final list = ((system['ancestries'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  final versatile = <String, Map<String, dynamic>>{};
  for (final a in list) {
    for (final h in ((a['heritages'] as List?) ?? const []).whereType<Map>()) {
      if (h['versatile'] == true) versatile.putIfAbsent('${h['id']}', () => Map<String, dynamic>.from(h));
    }
  }
  for (final file in files) {
    final id = file['id'];
    if (id is! String || id.isEmpty) continue;
    final ids = {id, ...((file['aliases'] as List?) ?? const []).map((e) => '$e')};
    final at = list.indexWhere((a) => ids.contains(a['id']));
    final old = at < 0 ? null : list[at];
    final merged = Map<String, dynamic>.from(file);
    for (final k in _inherited) {
      if (merged[k] == null && old?[k] != null) merged[k] = old![k];
    }
    final heritages = ((merged['heritages'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final have = heritages.map((h) => h['id']).toSet();
    for (final v in versatile.values) {
      if (!have.contains(v['id'])) heritages.add(Map<String, dynamic>.from(v));
    }
    merged['heritages'] = heritages;
    if (at < 0) {
      list.add(merged);
    } else {
      list[at] = merged;
    }
  }
  system['ancestries'] = list;
}

/// Caminho de um arquivo de ancestralidade (não é um sistema).
bool isAncestryFile(String path) => path.replaceAll('\\', '/').contains('/ancestries/');
