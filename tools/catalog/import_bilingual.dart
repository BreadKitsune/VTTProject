// Integra os catálogos bilíngues (EN + pt-BR) ao projeto, numa rota só:
//
//   dart run tools/catalog/import_bilingual.dart <talentos.json> <ancestralidades_SF2e.json> [relatorio.json]
//
// - talentos_pericia_e_gerais_PF2e_SF2e_en_ptBR.json (formato 2.1.0): os
//   talentos gerais e de perícia dos dois sistemas entram em
//   `games/<sistema>/_feats.json`, reconciliados por UUID com as linhas que
//   já existiam (o ID local fica: fichas antigas e hotbar apontam para ele).
// - ancestralidades_SF2e_en_ptBR.json (formato 1.1.0): o catálogo mecânico
//   do SF2e continua sendo `games/sf2e/_ancestries.json`; deste arquivo vêm a
//   camada pt-BR, os vínculos de talentos que faltavam e as opções de
//   talentos padronizados (nível e parâmetros por ancestralidade), gravados
//   em `system.json` → `catalogLinks`.
// - Traduções: as geradas vão para `games/<sistema>/translations/imported/pt.json`
//   (mesmo formato por caminho), separadas das manuais em `translations/pt.json`.
//   O app junta as duas e a manual vence; chave que já existe na manual não é
//   gerada. `catalogImport` guarda proveniência e as chaves revisadas.
//
// Idempotente: rodar duas vezes dá os mesmos arquivos, byte a byte.
import 'dart:convert';
import 'dart:io';

import 'package:hub_augusto_vtt/games/foundry_catalog.dart';
import 'package:hub_augusto_vtt/games/foundry_text.dart';
import 'package:hub_augusto_vtt/games/pf2e_consolidated.dart';

const _versions = {'pf2e': '8.7.2', 'sf2e': '1.7.2'};
const _featCost = {1: 'Single Action', 2: 'Two Actions', 3: 'Three Actions'};
const _featType = {'reaction': 'Reaction', 'free': 'Free Action'};
const _catalogCategory = {'pericia': 'skill', 'geral': 'general'};

Map<String, dynamic> _read(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void _write(String path, Object data) {
  final tmp = File('$path.tmp')..writeAsStringSync('${jsonEncode(data)}\n');
  tmp.renameSync(path);
}

T _copy<T>(T v) => jsonDecode(jsonEncode(v)) as T;

Object? _at(Object? node, String pointer) {
  var cur = node;
  for (final seg in pointer.split('/').skip(1)) {
    if (cur is Map) {
      cur = cur[seg];
    } else if (cur is List) {
      final i = int.tryParse(seg);
      cur = i == null || i >= cur.length ? null : cur[i];
    } else {
      return null;
    }
  }
  return cur;
}

bool _put(Object? node, String pointer, String value) {
  final segs = pointer.split('/').skip(1).toList();
  var cur = node;
  for (var i = 0; i < segs.length - 1; i++) {
    cur = cur is Map ? cur[segs[i]] : (cur is List ? cur[int.parse(segs[i])] : null);
    if (cur == null) return false;
  }
  if (cur is Map && cur[segs.last] is String) {
    cur[segs.last] = value;
    return true;
  }
  if (cur is List) {
    final i = int.tryParse(segs.last);
    if (i != null && i < cur.length && cur[i] is String) {
      cur[i] = value;
      return true;
    }
  }
  return false;
}

/// Marcações do Foundry que a tradução tem de manter literais e na mesma
/// ordem (rótulos `{...}` ficam de fora: são texto).
final _token = RegExp(r'@(?:UUID|Check|Damage|Template|Localize)\[(?:[^\[\]]|\[[^\]]*\])*\]|\[\[/[^\]]*\]\]');
List<String> _tokens(String s) => [for (final m in _token.allMatches(s)) m.group(0)!];

/// Regra da casa (José, 09/12): Saber/Lore é a perícia única Conhecimento.
final _saberes = RegExp(r'(?<![\wÀ-ÿ])Saberes(?![\wÀ-ÿ])');
final _saber = RegExp(r'(?<![\wÀ-ÿ])Saber(?![\wÀ-ÿ])');
String houseRule(String pt) => pt.replaceAll(_saberes, 'Conhecimentos').replaceAll(_saber, 'Conhecimento');

/// Camada `traducoes['pt-BR']` de um catálogo.
class Layer {
  Layer(this.file, Map<String, dynamic> catalog) : _docs = (catalog['documentos'] as Map).cast<String, dynamic>() {
    final t = ((catalog['traducoes'] as Map?)?['pt-BR'] as Map?) ?? (throw FormatException('$file: sem traducoes[pt-BR]'));
    state = '${t['estado']}';
    coverage = Map<String, dynamic>.from((t['cobertura'] as Map?) ?? const {});
    (t['camposPorUuid'] as Map).forEach((u, f) => fields['$u'] = (f as Map).map((k, v) => MapEntry('$k', '$v')));
    ((t['revisadosPorUuid'] as Map?) ?? const {}).forEach((u, l) => reviewed['$u'] = {for (final p in l as List) '$p'});
  }

  final String file;
  final Map<String, dynamic> _docs;
  late final String state;
  late final Map<String, dynamic> coverage;
  final fields = <String, Map<String, String>>{};
  final reviewed = <String, Set<String>>{};

  /// Campos recusados (marcações do Foundry alteradas na tradução).
  final rejected = <String>[];

  Object? english(String uuid, String pointer) {
    if (pointer.startsWith('/talentosPadronizados')) return null;
    return _at((_docs[uuid] as Map?)?['dadosFoundry'], pointer);
  }

  /// Tradução de [uuid]/[pointer] contra o inglês [en] (do documento, se
  /// omitido); null sem tradução ou com marcações diferentes.
  String? pt(String uuid, String pointer, {String? en}) {
    final v = fields[uuid]?[pointer];
    if (v == null) return null;
    final base = en ?? english(uuid, pointer);
    if (base is String && _tokens(base).join('\u0000') != _tokens(v).join('\u0000')) {
      rejected.add('$uuid$pointer');
      return null;
    }
    return houseRule(v);
  }

  bool isReviewed(String uuid, String pointer) => reviewed[uuid]?.contains(pointer) ?? false;
}

/// Monta o sistema como o app (system.json + catálogos irmãos).
Map<String, dynamic> compose(String dir, {Map<String, dynamic>? ancestries}) {
  final system = _read('$dir/system.json');
  final files = <Map<String, dynamic>>[];
  for (final n in foundryCatalogFiles) {
    if (n == '_ancestries.json' && ancestries != null) {
      files.add(ancestries);
    } else if (File('$dir/$n').existsSync()) {
      files.add(_read('$dir/$n'));
    }
  }
  applyFoundryCatalogs(system, files);
  return system;
}

String _seg(Object? item, int i) {
  if (item is Map && (item['id'] is String || item['id'] is int)) return '${item['id']}';
  return '$i';
}

/// Textos que mudaram entre [en] e [pt], com o caminho no formato das
/// traduções (`GameTranslations.apply`).
void diffTexts(Object? en, Object? pt, String path, void Function(String path, String en, String pt) emit) {
  if (en is String && pt is String) {
    if (en != pt) emit(path, en, pt);
  } else if (en is Map && pt is Map) {
    for (final k in en.keys) {
      if (pt.containsKey(k)) diffTexts(en[k], pt[k], path.isEmpty ? '$k' : '$path/$k', emit);
    }
  } else if (en is List && pt is List && en.length == pt.length) {
    for (var i = 0; i < en.length; i++) {
      diffTexts(en[i], pt[i], '$path/${_seg(en[i], i)}', emit);
    }
  }
}

/// Seção gerada (camada importada), conferida contra a tradução manual.
class Section {
  Section(this.manual);

  /// Chaves manuais da seção (nunca trocadas).
  final Map<String, dynamic> manual;
  final values = <String, dynamic>{};
  Set<String> get generated => values.keys.toSet();
  final reviewed = <String>{};
  final conflicts = <String>[];

  void add(String key, String pt, {bool reviewed = false}) {
    final old = manual[key];
    if (old != null) {
      if (old != pt) conflicts.add(key);
      return;
    }
    values[key] = pt;
    if (reviewed) this.reviewed.add(key);
  }
}

/// Resumo para listas: a primeira frase da descrição, sem o bloco de
/// requisitos/gatilho/frequência que o Foundry põe antes do traço.
final _usage = RegExp(r'^(Requirements?|Trigger|Frequency|Cost|Requisitos?|Gatilho|Frequência|Custo)\b');
String summaryOf(String text) {
  final parts = text.split('\n—\n');
  final body = parts.length > 1 && _usage.hasMatch(parts.first.trim()) ? parts.skip(1).join('\n—\n') : text;
  return firstSentence(body);
}

String _title(String s) => s.split(RegExp(r'[\s-]+')).map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
String _norm(Object? s) => originalName(s).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
String originalName(Object? s) => s is Map ? '${s['en'] ?? s.values.first}' : '${s ?? ''}';

class FeatReport {
  int catalog = 0, byUuid = 0, byName = 0, bySlug = 0, created = 0, multiCategory = 0, access = 0;
  final levelChanged = <String>[];
  final nameChanged = <String>[];
  Map<String, dynamic> toJson() => {
        'catalogo': catalog,
        'reconciliadosPorUuid': byUuid,
        'reconciliadosPorNome': byName,
        'reconciliadosPorSlug': bySlug,
        'novos': created,
        'duasCategorias': multiCategory,
        'acessoEspecifico': access,
        'nivelMudou': levelChanged,
        'nomeMudou': nameChanged,
      };
}

/// Talentos gerais e de perícia de [sys] no `_feats.json`.
Map<String, dynamic> importFeats(String sys, Map<String, dynamic> talentos, Layer layer, Section feats, Map<String, dynamic> composed) {
  final dir = 'games/$sys';
  final pool = _read('$dir/_feats.json');
  final rows = ((pool['feats'] as List).cast<Map>()).map((m) => Map<String, dynamic>.from(m)).toList();
  final rep = FeatReport();

  // Documentos do sistema (talentos + referências) nas duas línguas.
  final docs = <String, dynamic>{
    for (final e in (talentos['documentos'] as Map).entries)
      if ('${e.key}'.split('.')[1] == sys) '${e.key}': e.value,
  };
  final ptDocs = _copy(docs);
  ptDocs.forEach((uuid, rec) {
    for (final e in (layer.fields[uuid] ?? const <String, String>{}).entries) {
      final v = layer.pt(uuid, e.key);
      if (v != null) _put((rec as Map)['dadosFoundry'], e.key, v);
    }
  });
  FoundryCatalog catalogOf(Map<String, dynamic> d) =>
      FoundryCatalog([normalizeConsolidated({'versaoFormatoConsolidado': talentos['versaoFormatoConsolidado'], 'documentos': d}, systemId: sys)], systemId: sys);
  final en = catalogOf(docs), pt = catalogOf(ptDocs);

  // IDs que os pré-requisitos podem citar: catálogos do sistema + _feats.json.
  final catalogFeats = ((composed['catalogFeats'] as List?) ?? const []).cast<Map>();
  final idByKey = {for (final f in catalogFeats) '${f['key']}': '${f['id']}'};
  final featIdsByName = <String, String>{
    for (final r in rows) originalName(r['name']).toLowerCase(): '${r['id']}',
    for (final f in catalogFeats) originalName(f['name']).toLowerCase(): '${f['id']}',
  };
  final heritageIdsByName = <String, String>{
    for (final a in ((composed['ancestries'] as List?) ?? const []).cast<Map>())
      for (final h in ((a['heritages'] as List?) ?? const []).cast<Map>()) originalName(h['name']).toLowerCase(): '${h['id']}',
  };
  final skillIds = {for (final s in ((composed['skills'] as List?) ?? const []).cast<Map>()) '${s['id']}'};

  final talents = [
    for (final t in (talentos['talentos'] as Map).values.cast<Map>())
      if (t['sistema'] == sys) t,
  ]..sort((a, b) => '${a['uuidDocumento']}'.compareTo('${b['uuidDocumento']}'));
  rep.catalog = talents.length;

  final byUuid = {for (final r in rows) if (r['foundryUuid'] != null) '${r['foundryUuid']}': r};
  final claimed = <Map>{...byUuid.values};
  final nameCount = <String, int>{};
  for (final t in talents) {
    nameCount[_norm(t['nomeOriginal'])] = (nameCount[_norm(t['nomeOriginal'])] ?? 0) + 1;
  }
  final usedIds = {for (final r in rows) '${r['id']}'};

  // 1ª passada: a linha de cada talento (existente ou nova) e o ID dela.
  final rowOf = <String, Map<String, dynamic>>{};
  for (final t in talents) {
    final uuid = '${t['uuidDocumento']}';
    final key = consolidatedKey(docs[uuid] as Map);
    final name = '${en.docs[key]!['name']}';
    final level = (t['nivelMinimo'] as num).toInt();
    final norm = _norm(name);
    var row = byUuid[uuid];
    if (row != null) {
      rep.byUuid++;
    } else {
      // Mesmo nome (único no catálogo; com repetição, desempata pelo nível).
      final hits = [for (final r in rows) if (!claimed.contains(r) && _norm(r['name']) == norm) r];
      final pick = hits.length == 1 && (nameCount[norm] == 1 || hits.first['level'] == level)
          ? hits.first
          : hits.where((r) => r['level'] == level).length == 1
              ? hits.firstWhere((r) => r['level'] == level)
              : null;
      if (pick != null) {
        row = pick;
        rep.byName++;
      } else {
        final slug = idByKey[key] ?? appSlug(name);
        final bySlug = rows.where((r) => !claimed.contains(r) && r['id'] == slug && r['foundryUuid'] == null).firstOrNull;
        if (bySlug != null) {
          row = bySlug;
          rep.bySlug++;
        }
      }
    }
    if (row == null) {
      var id = idByKey[key] ?? appSlug(name);
      if (usedIds.contains(id)) id = '${id}_${appSlug(key.split(':').last).substring(0, 4)}';
      usedIds.add(id);
      row = {'id': id};
      rows.add(row);
      rep.created++;
    } else {
      if (row['level'] != null && row['level'] != level) rep.levelChanged.add('${row['id']}: ${row['level']} → $level');
      if (originalName(row['name']) != name) rep.nameChanged.add('${row['id']}: ${originalName(row['name'])} → $name');
    }
    claimed.add(row);
    rowOf[uuid] = row;
    featIdsByName[name.toLowerCase()] = '${row['id']}';
  }

  // 2ª passada: campos e traduções (os pré-requisitos já veem todos os IDs).
  for (final t in talents) {
    final uuid = '${t['uuidDocumento']}';
    final key = consolidatedKey(docs[uuid] as Map);
    final name = '${en.docs[key]!['name']}';
    final level = (t['nivelMinimo'] as num).toInt();
    final row = rowOf[uuid]!;
    final id = '${row['id']}';

    final sysData = (en.docs[key]!['system'] as Map?) ?? const {};
    final activation = (t['ativacao'] as Map?) ?? const {};
    final type = '${activation['tipoFoundry'] ?? 'passive'}';
    final categories = [for (final c in ((t['categoriasDoCatalogo'] as List?) ?? const [])) ?_catalogCategory['$c']];
    if (categories.length > 1) rep.multiCategory++;
    final text = en.textOf(key);
    final prereqItems = [for (final p in ((t['preRequisitosFoundry'] as List?) ?? const []).cast<Map>()) '${p['value']}'];
    final prereqs = en.prereqsOf(key, featIdsByName, heritageIdsByName, skillIds);
    final traits = [for (final v in ((((t['tracosFoundry'] as Map?)?['value']) as List?) ?? const [])) _title('$v')];
    if (t['estadoElegibilidade'] != null) rep.access++;
    final generated = <String, dynamic>{
      'foundryUuid': uuid,
      'key': key,
      'catalog': true,
      'name': name,
      'level': level,
      'category': '${t['categoriaFoundry']}',
      'categories': categories,
      'traits': traits,
      'rarity': '${t['raridade'] ?? 'common'}',
      'actions': type == 'action' ? (_featCost[activation['quantidadeAcoes']] ?? '') : (_featType[type] ?? ''),
      'kind': type == 'passive' ? 'passive' : 'active',
      'summary': summaryOf(text),
      'text': text,
      'source': '${((t['publicacaoFoundry'] as Map?) ?? const {})['title'] ?? ''}',
      'prereq': prereqItems.join('; '),
      'prereqs': ?prereqs,
      if (t['estadoElegibilidade'] != null) 'access': '${t['estadoElegibilidade']}',
      if (t['tracosDeAcessoFoundry'] != null) 'accessTraits': [for (final x in t['tracosDeAcessoFoundry'] as List) '$x'],
      if (sysData['frequency'] is Map) 'frequency': {'times': (sysData['frequency'] as Map)['max'] ?? 1, 'per': (sysData['frequency'] as Map)['per']},
    };
    if (prereqs == null) row.remove('prereqs');
    row
      ..addAll(generated)
      ..putIfAbsent('groups', () => [_title('${t['categoriaFoundry']}')]);

    // Tradução (por caminho, como as demais).
    final ptText = pt.textOf(key);
    final ptName = '${pt.docs[key]!['name']}';
    void tr(String field, String enValue, String ptValue, Iterable<String> pointers) {
      if (ptValue == enValue) return;
      feats.add('feats/$id/$field', ptValue, reviewed: pointers.every((p) => layer.isReviewed(uuid, p)));
    }

    tr('name', name, ptName, ['/name']);
    tr('summary', summaryOf(text), summaryOf(ptText), ['/system/description/value']);
    tr('text', text, ptText, ['/system/description/value']);
    final ptItems = [
      for (var i = 0; i < prereqItems.length; i++) layer.pt(uuid, '/system/prerequisites/value/$i/value', en: prereqItems[i]) ?? prereqItems[i],
    ];
    tr('prereq', prereqItems.join('; '), ptItems.join('; '), [for (var i = 0; i < prereqItems.length; i++) '/system/prerequisites/value/$i/value']);
    final ptOf = {for (var i = 0; i < prereqItems.length; i++) prereqItems[i].trim(): (ptItems[i].trim(), '/system/prerequisites/value/$i/value')};
    void walk(Object? p, String path) {
      if (p is Map && p['text'] is String) {
        final hit = ptOf['${p['text']}'];
        if (hit != null && hit.$1 != p['text']) feats.add('$path/text', hit.$1, reviewed: layer.isReviewed(uuid, hit.$2));
      }
      if (p is Map && p['all'] is List) {
        final l = p['all'] as List;
        for (var i = 0; i < l.length; i++) {
          walk(l[i], '$path/all/$i');
        }
      }
    }

    walk(prereqs, 'feats/$id/prereqs');
  }
  pool['feats'] = rows;
  _write('$dir/_feats.json', pool);
  return rep.toJson();
}

/// Camada pt-BR, vínculos e talentos padronizados das ancestralidades SF2e.
Map<String, dynamic> importSf2eAncestries(Map<String, dynamic> catalog, Layer layer, Section system, Section feats) {
  const dir = 'games/sf2e';
  final docs = (catalog['documentos'] as Map).cast<String, dynamic>();
  String? keyOf(String uuid) {
    var m = RegExp(r'^Compendium\.sf2e\.([^.]+)\.Item\.(.+)$').firstMatch(uuid);
    if (m != null) return '${m.group(1)}:${m.group(2)}';
    m = RegExp(r'JournalEntryPage\.(.+)$').firstMatch(uuid);
    return m == null ? null : 'journalPage:${m.group(1)}';
  }

  // 1. Vínculos e opções padronizadas (gravados no system.json).
  final current = _read('$dir/_ancestries.json');
  final curDocs = (current['documents'] as Map).cast<String, dynamic>();
  final groups = ((current['ancestryFeatGroups'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', {for (final x in v as List) '$x'}));
  final links = <String, List<String>>{};
  final journals = <String, String>{};
  final standard = <String, List<Map<String, dynamic>>>{};
  final ancReport = <String, dynamic>{};
  var missingRecords = 0, heritageDiffs = 0, grantDiffs = 0;
  final curRecords = {for (final a in (current['ancestries'] as List).cast<Map>()) '${a['id']}': a};
  final slugs = (catalog['ancestralidades'] as Map).keys.map((k) => '$k').toList()..sort();
  for (final slug in slugs) {
    final a = (catalog['ancestralidades'] as Map)[slug] as Map;
    final cur = curRecords[slug];
    if (cur == null) {
      missingRecords++;
      continue;
    }
    final her = {for (final u in (a['herancas'] as List)) keyOf('$u')};
    final curHer = {for (final h in (cur['heritages'] as List)) '$h'};
    if (her.length != curHer.length || !her.containsAll(curHer)) heritageDiffs++;
    final grants = {for (final g in ((a['concessoes'] as List?) ?? const []).cast<Map>()) '${g['nivelFoundry']}|${keyOf('${g['uuidDocumento']}')}'};
    final curGrants = {for (final g in ((cur['grants'] as List?) ?? const []).cast<Map>()) '${g['level']}|${g['document']}'};
    if (grants.length != curGrants.length || !grants.containsAll(curGrants)) grantDiffs++;
    final group = groups[slug] ?? {for (final f in ((cur['feats'] as List?) ?? const [])) '$f'};
    final extra = [
      for (final u in (a['talentosAncestrais'] as List))
        if (keyOf('$u') case final k? when !group.contains(k) && curDocs.containsKey(k)) k,
    ];
    if (extra.isNotEmpty) links[slug] = extra;
    final page = a['diarioUuid'] == null ? null : keyOf('${a['diarioUuid']}');
    if (page != null && curDocs.containsKey(page)) journals[slug] = page;
    final std = a['talentosPadronizados'] as Map?;
    if (std != null) {
      final page = '${std['uuidPagina']}';
      final opts = <Map<String, dynamic>>[];
      final list = (std['opcoes'] as List).cast<Map>();
      for (var i = 0; i < list.length; i++) {
        final o = list[i];
        final k = keyOf('${o['uuidDocumento'] ?? o['referenciaOriginal']}');
        if (k == null || !curDocs.containsKey(k)) {
          ancReport.putIfAbsent('opcoesSemDocumento', () => <String>[]).add('$slug: ${o['referenciaOriginal']}');
          continue;
        }
        final params = o['parametrosOriginaisEn'] as String?;
        final ptParams = layer.pt(page, '/talentosPadronizados/opcoes/$i/parametrosOriginaisEn', en: params ?? '');
        opts.add({
          'feat': k,
          'level': o['nivelListado'],
          'params': ?params,
          if (params != null && ptParams != null && ptParams != params) 'paramsPt': ptParams,
          if (params != null && layer.isReviewed(page, '/talentosPadronizados/opcoes/$i/parametrosOriginaisEn')) 'paramsReviewed': true,
        });
      }
      standard[slug] = opts;
    }
  }
  final rules = _read('$dir/system.json');
  rules['catalogLinks'] = {
    'source': 'ancestralidades_SF2e_en_ptBR.json ${catalog['versaoFormatoConsolidado']} (sf2e ${(catalog['fonte'] as Map)['versao']})',
    'ancestryFeats': links,
    'journals': journals,
    'standardizedFeats': {
      for (final e in standard.entries)
        e.key: [
          for (final o in e.value) {for (final k in ['feat', 'level', 'params']) if (o[k] != null) k: o[k]},
        ],
    },
  };
  _write('$dir/system.json', rules);

  // 2. Documentos do catálogo atual com o pt-BR aplicado onde o inglês
  //    exibido é o mesmo da versão traduzida (1.7.2).
  final probe = FoundryCatalog([current], systemId: 'sf2e');
  String display(String html) => foundryHtmlToText(html, namer: probe.nameOf);
  final ptCurrent = _copy(current);
  final ptDocsCur = (ptCurrent['documents'] as Map).cast<String, dynamic>();
  var applied = 0, divergent = 0, noDoc = 0;
  final divergentSample = <String>[];
  for (final uuid in (layer.fields.keys.toList()..sort())) {
    final key = keyOf(uuid);
    final doc = key == null ? null : ptDocsCur[key];
    if (doc == null) {
      noDoc++;
      continue;
    }
    final src = (docs[uuid] as Map?)?['dadosFoundry'];
    for (final e in layer.fields[uuid]!.entries) {
      // Nomes ficam em inglês na montagem (os IDs do app saem deles); a
      // tradução do nome entra depois, pelo caminho de cada registro.
      if (e.key.startsWith('/talentosPadronizados') || e.key == '/name') continue;
      final pointer = e.key == '/text/content' && doc['type'] == 'journalPage' ? '/system/text/content' : e.key;
      final curEn = _at(curDocs[key], pointer);
      final newEn = _at(src, e.key);
      if (curEn is! String || newEn is! String) continue;
      if (curEn != newEn && display(curEn) != display(newEn)) {
        divergent++;
        if (divergentSample.length < 20) divergentSample.add('$uuid${e.key}');
        continue;
      }
      final v = layer.pt(uuid, e.key, en: newEn);
      if (v != null && _put(doc, pointer, v)) applied++;
    }
  }

  // 3. Sistema montado em inglês x em português: o que mudou vira chave.
  final enSys = compose(dir);
  final ptSys = compose(dir, ancestries: ptCurrent);
  final keyByPath = <String, String>{};
  final nodeByPath = <String, Map>{};
  void index(Object? node, String path) {
    if (node is Map) {
      if (node['key'] is String) {
        keyByPath[path] = '${node['key']}';
        nodeByPath[path] = node;
      }
      for (final e in node.entries) {
        index(e.value, path.isEmpty ? '${e.key}' : '$path/${e.key}');
      }
    } else if (node is List) {
      for (var i = 0; i < node.length; i++) {
        index(node[i], '$path/${_seg(node[i], i)}');
      }
    }
  }

  index({'ancestries': enSys['ancestries'], 'feats': enSys['catalogFeats']}, '');
  final uuidByKey = {for (final u in docs.keys) ?keyOf(u): u};
  bool reviewedAt(String path) {
    // Registro dono do texto: o prefixo mais longo com `key`.
    var p = path;
    while (p.contains('/')) {
      p = p.substring(0, p.lastIndexOf('/'));
      final k = keyByPath[p];
      if (k == null) continue;
      final uuid = uuidByKey[k];
      final field = path.substring(p.length + 1);
      final pointer = field == 'name' ? '/name' : '/system/description/value';
      return uuid != null && layer.isReviewed(uuid, pointer);
    }
    return false;
  }

  diffTexts(enSys['ancestries'], ptSys['ancestries'], 'ancestries', (path, en, pt) => system.add(path, pt, reviewed: reviewedAt(path)));
  diffTexts(enSys['catalogFeats'], ptSys['catalogFeats'], 'feats', (path, en, pt) => feats.add(path, pt, reviewed: reviewedAt(path)));
  // Nomes: cada registro com `key` (ancestralidade, herança, habilidade, talento).
  var names = 0;
  for (final e in keyByPath.entries) {
    final uuid = uuidByKey[e.value];
    final node = nodeByPath[e.key];
    if (uuid == null || node == null || node['name'] is! String) continue;
    final pt = layer.pt(uuid, '/name');
    if (pt == null || pt == node['name']) continue;
    final path = '${e.key}/name';
    (path.startsWith('feats/') ? feats : system).add(path, pt, reviewed: layer.isReviewed(uuid, '/name'));
    names++;
  }

  // Parâmetros padronizados: chave no talento (feats/<id>/standardParams/<ancestralidade>).
  final enFeats = {for (final f in (enSys['catalogFeats'] as List).cast<Map>()) '${f['key']}': f};
  var params = 0;
  for (final e in standard.entries) {
    for (final o in e.value) {
      final f = enFeats[o['feat']];
      final ptp = o['paramsPt'];
      if (f == null || ptp == null) continue;
      final anc = (enSys['ancestries'] as List).cast<Map>().firstWhere((a) => a['key'] == curRecords[e.key]?['document'], orElse: () => const {});
      feats.add('feats/${f['id']}/standardParams/${anc['id'] ?? e.key}', '$ptp', reviewed: o['paramsReviewed'] == true);
      params++;
    }
  }

  return {
    'ancestralidades': slugs.length,
    'semRegistroNoCatalogoAtual': missingRecords,
    'herancasDiferentes': heritageDiffs,
    'concessoesDiferentes': grantDiffs,
    'vinculosNovos': {for (final e in links.entries) e.key: e.value.length},
    'ancestralidadesComPadronizados': standard.length,
    'opcoesPadronizadas': standard.values.fold<int>(0, (a, l) => a + l.length),
    'parametrosTraduzidos': params,
    'nomesTraduzidos': names,
    'camposAplicados': applied,
    'camposComInglesDiferente': divergent,
    'amostraInglesDiferente': divergentSample,
    'documentosAusentesNoCatalogoAtual': noDoc,
    ...ancReport,
  };
}

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln('uso: dart run tools/catalog/import_bilingual.dart <talentos.json> <ancestralidades_SF2e.json> [relatorio.json]');
    exit(64);
  }
  final talentos = _read(args[0]);
  final ancestries = _read(args[1]);
  // Formatos e versões esperados.
  final fontes = (talentos['fontes'] as Map?) ?? const {};
  if (talentos['versaoFormatoConsolidado'] != '2.1.0' || talentos['tipoCatalogo'] != 'talentos_pericia_e_gerais') {
    throw const FormatException('talentos: esperado formato 2.1.0 (talentos_pericia_e_gerais)');
  }
  for (final s in _versions.keys) {
    if ((fontes[s] as Map?)?['versao'] != _versions[s]) throw FormatException('talentos: $s deveria ser ${_versions[s]}');
  }
  final fonte = (ancestries['fonte'] as Map?) ?? const {};
  if (ancestries['versaoFormatoConsolidado'] != '1.1.0' || ancestries['tipoCatalogo'] != 'ancestralidades' || fonte['sistema'] != 'sf2e' || fonte['versao'] != _versions['sf2e']) {
    throw const FormatException('ancestralidades: esperado formato 1.1.0, sf2e 1.7.2');
  }
  final featLayer = Layer(args[0].split(RegExp(r'[\\/]')).last, talentos);
  final ancLayer = Layer(args[1].split(RegExp(r'[\\/]')).last, ancestries);

  final report = <String, dynamic>{};
  for (final sys in _versions.keys) {
    final path = 'games/$sys/translations/pt.json';
    final importedPath = 'games/$sys/translations/imported/pt.json';
    final table = _read(path);
    // Migração: versões anteriores gravavam as chaves geradas no pt.json manual.
    final prev = (table.remove('catalogImport') as Map?) ?? const {};
    for (final s in const ['feats', 'system']) {
      final m = table[s];
      if (m is Map) {
        for (final k in (((prev['generatedKeys'] as Map?)?[s] as List?) ?? const [])) {
          m.remove('$k');
        }
      }
    }
    final feats = Section((table['feats'] as Map?)?.cast<String, dynamic>() ?? {});
    final system = Section((table['system'] as Map?)?.cast<String, dynamic>() ?? {});
    // A importação dos talentos lê o sistema montado (IDs de talentos e heranças).
    if (sys == 'sf2e') {
      // Vínculos novos primeiro: os talentos padronizados entram no catalogFeats.
      report['ancestralidadesSF2e'] = importSf2eAncestries(ancestries, ancLayer, system, feats);
    }
    report['talentos_$sys'] = importFeats(sys, talentos, featLayer, feats, compose('games/$sys'));
    final sources = <Map<String, dynamic>>[
      {'arquivo': featLayer.file, 'formato': talentos['versaoFormatoConsolidado'], 'estado': featLayer.state, 'cobertura': featLayer.coverage},
      if (sys == 'sf2e') {'arquivo': ancLayer.file, 'formato': ancestries['versaoFormatoConsolidado'], 'estado': ancLayer.state, 'cobertura': ancLayer.coverage},
    ];
    Map<String, dynamic> sorted(Map<String, dynamic> m) => {for (final k in m.keys.toList()..sort()) k: m[k]};
    _write(path, table);
    Directory('games/$sys/translations/imported').createSync(recursive: true);
    _write(importedPath, {
      'meta': {'name': 'Português (Brasil) — catálogos importados', 'language': 'pt'},
      'catalogImport': {
        'note': 'Gerado por tools/catalog/import_bilingual.dart a partir de traducoes[pt-BR]; não editar à mão (traduções manuais vão em ../pt.json, que vence). Tradução automática com segunda checagem, revisão editorial parcial; as chaves em reviewedKeys passaram por revisão direta ou glossário.',
        'sources': sources,
        'reviewedKeys': {'feats': feats.reviewed.toList()..sort(), 'system': system.reviewed.toList()..sort()},
      },
      'system': sorted(system.values),
      'feats': sorted(feats.values),
    });
    report['traducao_$sys'] = {
      'chavesGeradas': {'feats': feats.generated.length, 'system': system.generated.length},
      'revisadas': {'feats': feats.reviewed.length, 'system': system.reviewed.length},
      'manuaisPreservadasDiferentes': {'feats': feats.conflicts.length, 'system': system.conflicts.length},
      'amostraManuais': [...feats.conflicts.take(10), ...system.conflicts.take(10)],
    };
  }
  report['traducoesRecusadas'] = {featLayer.file: featLayer.rejected.toSet().length, ancLayer.file: ancLayer.rejected.toSet().length};
  report['amostraRecusadas'] = [...featLayer.rejected.toSet().take(10), ...ancLayer.rejected.toSet().take(10)];
  final out = const JsonEncoder.withIndent('  ').convert(report);
  if (args.length > 2) File(args[2]).writeAsStringSync('$out\n');
  stdout.writeln(out);
}
