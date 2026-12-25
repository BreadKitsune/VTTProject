/// Dados de ficha, campanha e catálogos circulam como JSON. Uma lista ou mapa
/// criado no código (ex.: `[for (...) '$x']`) tem tipo fechado
/// (`List<String>`, `Map<String, List<String>>`) e quebra quando alguém grava
/// nele um valor de outro tipo (`List<dynamic>`), como no erro da subclasse
/// da 1.12. Estas funções devolvem cópias "abertas" (`Map<String, dynamic>`,
/// `List<dynamic>`) para quem vai editar.
library;

/// Cópia profunda com tipos abertos: mapas viram `Map<String, dynamic>`
/// (chaves em texto) e listas viram `List<dynamic>`. Outros valores ficam.
Object? mutableJson(Object? v) {
  if (v is Map) return <String, dynamic>{for (final e in v.entries) '${e.key}': mutableJson(e.value)};
  if (v is List) return <dynamic>[for (final x in v) mutableJson(x)];
  return v;
}

/// [mutableJson] para um mapa (null vira mapa vazio).
Map<String, dynamic> mutableMap(Object? v) => v is Map ? mutableJson(v) as Map<String, dynamic> : <String, dynamic>{};

/// Se [v] aceita qualquer valor nas chaves/itens (mapa ou lista de tipo
/// aberto, em todos os níveis).
bool isOpenJson(Object? v) {
  if (v is Map) return v is Map<String, dynamic> && v is! Map<String, Object> && v.values.every(isOpenJson);
  if (v is List) return v is! List<Object> && v.every(isOpenJson);
  return true;
}

final _liveLists = Expando<bool>('liveMapList');

/// Lista de mapas editável em `owner[key]`, a MESMA em toda leitura: copia
/// (com tipos abertos) só na primeira vez e marca a cópia. Copiar a cada
/// leitura fazia o botão de remover e as edições mexerem numa cópia que já
/// não era a salva.
List<Map<String, dynamic>> liveMapList(Map<String, dynamic> owner, String key) {
  final cur = owner[key];
  if (cur is List<Map<String, dynamic>> && _liveLists[cur] == true) return cur;
  final l = <Map<String, dynamic>>[
    for (final m in (cur is List ? cur : const []).whereType<Map>()) mutableMap(m),
  ];
  _liveLists[l] = true;
  owner[key] = l;
  return l;
}
