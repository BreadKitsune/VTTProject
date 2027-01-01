/// Catálogos do compêndio do Foundry (`_ancestries.json`, `_classes.json`,
/// `_backgrounds.json`) adaptados ao modelo público que as telas já usam.
///
/// Tudo que difere entre o Foundry e o app (nomes de campos, unidades, IDs)
/// é resolvido aqui, num ponto só:
/// - IDs: o app usa o slug do nome com `_` (o mesmo das traduções que já
///   existiam, ex.: `artificial_scion_android`); a identidade persistente do
///   Foundry (`pack:FoundryId`) fica em `key`. Colisão de slug entre chaves
///   diferentes ganha sufixo e entra no relatório.
/// - Unidades: pés → metros de jogo (5 pés = 1,5 m); `fields.speed` do
///   catálogo já vem em metros.
/// - Documentos repetidos entre os arquivos são deduplicados pela chave.
/// - Rule elements viram concessões do modelo comum Paizo
///   (`ancestry_rules.dart`) só quando há uma função conhecida e testada; o
///   resto vira nota de aplicação manual, com o texto legível.
library;

import 'dart:convert';
import '../rules/creature_traits.dart';

import 'foundry_text.dart';
import 'pf2e_consolidated.dart';

/// Chaves de rule element conhecidas e o que o app faz com cada uma.
/// auto = aplicada pela ficha; choice = escolha do jogador; manual = o app
/// mostra, o mestre aplica; cosmetic = só visual/interno do Foundry.
const ruleElementSupport = <String, String>{
  'ActiveEffectLike': 'auto',
  'GrantItem': 'auto',
  'Sense': 'auto',
  'BaseSpeed': 'auto',
  'CreatureSize': 'auto',
  'Resistance': 'auto',
  'ActorTraits': 'auto',
  'Strike': 'auto',
  'ChoiceSet': 'choice',
  // Bônus fixos: testes, CA, Percepção, iniciativa, PV e dano (por tipo de
  // dano e traço do item); os que dependem de alvo/situação ficam manuais.
  'FlatModifier': 'auto',
  'Note': 'manual',
  'Immunity': 'manual',
  'Weakness': 'manual',
  'ItemAlteration': 'manual',
  'AdjustDegreeOfSuccess': 'manual',
  'CriticalSpecialization': 'manual',
  'MartialProficiency': 'manual',
  'DamageDice': 'manual',
  'AdjustModifier': 'manual',
  'AdjustStrike': 'manual',
  'BattleForm': 'manual',
  'TempHP': 'manual',
  'DamageAlteration': 'manual',
  'EphemeralEffect': 'manual',
  'FastHealing': 'manual',
  'RollTwice': 'manual',
  'Aura': 'manual',
  'LoseHitPoints': 'manual',
  'SubstituteRoll': 'manual',
  'SpecialResource': 'manual',
  'MultipleAttackPenalty': 'manual',
  'RollOption': 'cosmetic',
  'TokenLight': 'cosmetic',
  'TokenMark': 'cosmetic',
  'TokenEffectIcon': 'cosmetic',
};

const _sizeMap = {'tiny': 'tiny', 'sm': 'small', 'small': 'small', 'med': 'medium', 'medium': 'medium', 'lg': 'large', 'large': 'large', 'huge': 'huge', 'grg': 'gargantuan'};
const _attrs = ['str', 'dex', 'con', 'int', 'wis', 'cha'];
const _rankNames = {'trained': 1, 'expert': 2, 'master': 3, 'legendary': 4};

/// Slug no formato dos IDs do app (`Artificial Scion Android` → `artificial_scion_android`).
String appSlug(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r"['’]"), '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

/// Pés → metros de jogo.
num feetToGameMeters(num feet) {
  final m = feet * 0.3;
  return m == m.roundToDouble() ? m.round() : double.parse(m.toStringAsFixed(1));
}

/// Relatório da validação (IDs repetidos, referências, ciclos, regras).
class CatalogReport {
  final Map<String, int> records = {};
  int documents = 0;
  int duplicateDocuments = 0;
  final List<String> conflictingDocuments = [];
  final List<String> duplicateIds = [];
  final List<String> ambiguousRefs = [];
  final Set<String> unresolvedRefs = {};
  final List<String> cycles = [];
  final Map<String, int> unknownRuleKeys = {};
  final Map<String, int> rules = {'auto': 0, 'choice': 0, 'manual': 0, 'cosmetic': 0, 'unknown': 0};
  int grantsTotal = 0;
  int grantsResolved = 0;
  final List<String> errors = [];

  Map<String, dynamic> toJson() => {
        'records': records,
        'documents': documents,
        'duplicateDocuments': duplicateDocuments,
        'conflictingDocuments': conflictingDocuments,
        'duplicateIds': duplicateIds,
        'ambiguousRefs': ambiguousRefs,
        'unresolvedRefs': unresolvedRefs.toList()..sort(),
        'cycles': cycles,
        'unknownRuleKeys': unknownRuleKeys,
        'rules': rules,
        'grants': {'total': grantsTotal, 'resolved': grantsResolved},
        'errors': errors,
      };
}

/// Os três catálogos juntos (documentos deduplicados) e o adaptador.
class FoundryCatalog {
  FoundryCatalog(List<Map<String, dynamic>> files, {this.systemId = 'sf2e'}) {
    for (var f in files) {
      if (isConsolidatedCatalog(f)) {
        // Formato consolidado do PF2e (chaves em português): o sistema vem
        // de `fonte.sistema`.
        final src = '${(f['fonte'] as Map?)?['sistema'] ?? systemId}';
        if (src != systemId) {
          report.errors.add('catálogo consolidado "${f['tipoCatalogo'] ?? 'classes'}" é do sistema $src, não $systemId');
          continue;
        }
        f = normalizeConsolidated(f, systemId: systemId);
      }
      final meta = (f['meta'] as Map?) ?? const {};
      sourceRevision ??= '${(meta['source'] as Map?)?['commitArquivoRepositorio'] ?? (meta['source'] as Map?)?['commit'] ?? meta['sourceRevision'] ?? ''}';
      if (meta['systemId'] != null && meta['systemId'] != systemId) {
        report.errors.add('catálogo "${meta['catalog']}" é do sistema ${meta['systemId']}, não $systemId');
        continue;
      }
      _ingest(f);
    }
    report.documents = docs.length;
  }

  final String systemId;
  final report = CatalogReport();

  /// Revisão do repositório de origem (do primeiro arquivo).
  String? sourceRevision;

  /// Documentos por chave estável `pack:FoundryId`.
  final Map<String, Map<String, dynamic>> docs = {};
  final Map<String, String> refIndex = {};

  /// Textos originais das chaves de localização do Foundry (PF2E.*).
  final Map<String, String> labels = {};
  final Map<String, List<String>> review = {};
  final Map<String, String> legacyParents = {};
  final Map<String, Map<String, dynamic>> heritageOverrides = {};
  final List<Map<String, dynamic>> ancestryRecords = [];
  final List<String> versatileKeys = [];
  final Map<String, List<String>> featGroups = {};
  final List<Map<String, dynamic>> classRecords = [];
  final List<Map<String, dynamic>> backgroundRecords = [];
  final Map<String, dynamic> creation = {};

  /// IDs públicos antigos adotados (equivalência inequívoca por nome) e os
  /// aliases que passam a apontar para eles.
  final Map<String, String> _adopted = {};
  final Map<String, Set<String>> _aliases = {};

  /// Nome em inglês de um registro antigo (`'Dwarf'` ou `{en: 'Dwarf'}`).
  static String _en(Object? name) => (name is Map ? '${name['en'] ?? name.values.first}' : '${name ?? ''}').trim().toLowerCase();

  /// Adota o ID de [old] para o documento [key] quando o nome em inglês é
  /// igual (equivalência inequívoca); o slug do catálogo vira alias.
  void _adopt(String key, Map? old) {
    if (old == null || _idOf.containsKey(key)) return;
    final id = '${old['id']}';
    final slug = appSlug('${docs[key]?['name'] ?? ''}');
    _adopted[key] = id;
    _aliases[key] = {...((old['aliases'] as List?) ?? const []).map((e) => '$e'), if (slug != id) slug};
  }

  Map? _byName(Iterable<Map> list, String key) {
    final name = '${docs[key]?['name'] ?? ''}'.trim().toLowerCase();
    final hits = [for (final m in list) if (_en(m['name']) == name) m];
    return hits.length == 1 ? hits.first : null;
  }

  /// Campos de mecânica feita à mão nos dados antigos (planilhas) que o
  /// registro do catálogo herda quando não traz equivalente.
  static const _handMade = ['grantedActions', 'situational', 'trigger', 'requirements', 'frequency', 'cost', 'duration'];

  /// slug do app por chave (e o inverso, para achar colisões).
  final Map<String, String> _idOf = {};
  final Map<String, String> _keyOfId = {};

  void _ingest(Map<String, dynamic> f) {
    ((f['documents'] as Map?) ?? const {}).forEach((k, v) {
      if (v is! Map) return;
      final doc = Map<String, dynamic>.from(v);
      final old = docs[k];
      if (old != null) {
        report.duplicateDocuments++;
        if ('${old['path']}' != '${doc['path']}' || '${old['name']}' != '${doc['name']}') {
          report.conflictingDocuments.add('$k');
        }
        return;
      }
      docs['$k'] = doc;
    });
    ((f['referenceIndex'] as Map?) ?? const {}).forEach((uuid, key) {
      final old = refIndex[uuid];
      if (old != null && old != key) report.ambiguousRefs.add('$uuid → $old / $key');
      refIndex['$uuid'] = '$key';
    });
    ((f['localizations'] as Map?) ?? const {}).forEach((k, v) => labels['$k'] = '$v');
    ((f['referencesForReview'] as Map?) ?? const {}).forEach((k, v) => review['$k'] = [for (final x in (v as List)) '$x']);
    ((f['legacyParentUuidMap'] as Map?) ?? const {}).forEach((k, v) => legacyParents['$k'] = '$v');
    ((f['heritageCreationOverrides'] as Map?) ?? const {}).forEach((k, v) => heritageOverrides['$k'] = Map<String, dynamic>.from(v as Map));
    ((f['ancestryFeatGroups'] as Map?) ?? const {}).forEach((k, v) => featGroups['$k'] = [for (final x in (v as List)) '$x']);
    for (final x in ((f['versatileHeritages'] as List?) ?? const [])) {
      if (!versatileKeys.contains('$x')) versatileKeys.add('$x');
    }
    void addRecords(String field, List<Map<String, dynamic>> into) {
      final seen = {for (final r in into) r['id']};
      for (final r in ((f[field] as List?) ?? const []).whereType<Map>()) {
        if (!seen.add(r['id'])) {
          report.duplicateIds.add('$field:${r['id']}');
          continue;
        }
        into.add(Map<String, dynamic>.from(r));
      }
    }

    addRecords('ancestries', ancestryRecords);
    addRecords('classes', classRecords);
    addRecords('backgrounds', backgroundRecords);
    final c = f['creation'];
    if (c is Map) creation['${(f['meta'] as Map?)?['catalog'] ?? creation.length}'] = c;
  }

  // ------------------------------------------------------------ identidade

  /// ID do app para a chave [key] (slug do nome; sufixo em colisão).
  String idOf(String key) {
    final cached = _idOf[key] ?? _adopted[key];
    if (cached != null) return cached;
    final doc = docs[key];
    var id = appSlug('${doc?['name'] ?? key.split(':').last}');
    if (id.isEmpty) id = appSlug(key);
    // Colisão só conta dentro do mesmo pack (talento x habilidade de classe
    // com o mesmo nome são registros de tipos diferentes).
    final pack = key.split(':').first;
    final other = _keyOfId['$pack/$id'];
    if (other != null && other != key) {
      report.duplicateIds.add('$id: $other / $key');
      id = '${id}_${appSlug(key.split(':').last).substring(0, 4)}';
    }
    _keyOfId['$pack/$id'] = key;
    return _idOf[key] = id;
  }

  /// Chave do documento de um UUID literal (`Compendium.sf2e.feats.Item.Phreaker`).
  String? resolve(String uuid) {
    final direct = refIndex[uuid] ?? legacyParents[uuid];
    if (direct != null) return docs.containsKey(direct) ? direct : null;
    final m = RegExp(r'^Compendium\.[\w-]+\.([\w-]+)\.(?:Item|JournalEntry|Actor)\.(.+)$').firstMatch(uuid);
    if (m == null) return null;
    final pack = m.group(1)!;
    final tail = m.group(2)!;
    if (docs.containsKey('$pack:$tail')) return '$pack:$tail';
    final byName = [for (final e in docs.entries) if (e.key.startsWith('$pack:') && e.value['name'] == tail) e.key];
    if (byName.length > 1) report.ambiguousRefs.add('$uuid → ${byName.join(' / ')}');
    return byName.length == 1 ? byName.first : null;
  }

  String? nameOf(String uuid) {
    final k = resolve(uuid);
    return k == null ? null : '${docs[k]!['name']}';
  }

  Map<String, dynamic> _sys(String key) => Map<String, dynamic>.from((docs[key]?['system'] as Map?) ?? const {});

  String textOf(String key) => foundryHtmlToText('${((_sys(key)['description'] as Map?) ?? const {})['value'] ?? ''}', namer: nameOf);

  /// Texto da página de diário ligada na descrição de [key] (a apresentação
  /// completa da ancestralidade, com os talentos padronizados), ou null.
  /// [pageKey]: página indicada pelo catálogo (`catalogLinks.journals`).
  String? journalText(String key, {String? pageKey}) {
    final html = '${((_sys(key)['description'] as Map?) ?? const {})['value'] ?? ''}';
    final m = RegExp(r'@UUID\[[^\]]*JournalEntryPage\.([^\]\.]+)\]').firstMatch(html);
    final page = docs[pageKey] ?? (m == null ? null : docs['journalPage:${m.group(1)}']);
    if (page == null) return null;
    final content = ((page['system'] as Map?)?['text'] as Map?)?['content'] ?? (page['text'] as Map?)?['content'];
    return content is String ? foundryHtmlToText(content, namer: nameOf) : null;
  }

  String _source(Map<String, dynamic> sys) => '${((sys['publication'] as Map?) ?? const {})['title'] ?? ''}';

  // ------------------------------------------------------------ rule elements

  /// Converte os rule elements de [key] em concessões, escolhas e notas.
  /// [ctx]: 'ancestry', 'heritage', 'feat', 'background', 'class'.
  ({List<Map<String, dynamic>> grants, List<Map<String, dynamic>> choices, List<Map<String, dynamic>> manual}) rulesOf(String key,
      {Set<String> visiting = const {}}) {
    final grants = <Map<String, dynamic>>[];
    final choices = <Map<String, dynamic>>[];
    final manual = <Map<String, dynamic>>[];
    final rules = ((_sys(key)['rules'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final choiceByFlag = <String, Map<String, dynamic>>{};
    final rollOptions = <String>{};

    // Escolhas primeiro: as outras regras podem depender delas.
    for (final r in rules.where((r) => r['key'] == 'ChoiceSet')) {
      report.rules['choice'] = report.rules['choice']! + 1;
      final ch = _choiceSet(key, r);
      if (ch == null) {
        manual.add({'key': 'ChoiceSet', 'text': 'Choice: ${r['prompt'] ?? r['flag']}', 'reason': 'options'});
        continue;
      }
      choiceByFlag['${r['flag']}'] = ch;
      if (r['rollOption'] != null) rollOptions.add('${r['rollOption']}');
      choices.add(ch);
    }

    for (final r in rules) {
      final k = '${r['key']}';
      if (k == 'ChoiceSet') continue;
      final support = ruleElementSupport[k];
      if (support == null) {
        report.unknownRuleKeys[k] = (report.unknownRuleKeys[k] ?? 0) + 1;
        report.rules['unknown'] = report.rules['unknown']! + 1;
        manual.add({'key': k, 'text': 'Unknown rule element $k', 'reason': 'unknown'});
        continue;
      }
      // Bônus de dano de itens com um traço (`item:trait:alchemical`): o
      // traço vira requisito da concessão, o resto do predicado segue normal.
      var pred = r['predicate'];
      var rule = r;
      if (k == 'FlatModifier' && pred is List) {
        final itemTraits = [for (final p in pred) if (p is String && p.startsWith('item:trait:')) p.substring(11)];
        if (itemTraits.isNotEmpty) {
          final rest = [for (final p in pred) if (!(p is String && p.startsWith('item:trait:'))) p];
          pred = rest.isEmpty ? null : rest;
          rule = {...r, '_itemTraits': itemTraits};
        }
      }
      final when = _when(pred, rollOptions);
      final g = support == 'auto' && when != null ? _autoGrant(key, rule, choiceByFlag, visiting) : null;
      if (g != null) {
        report.rules['auto'] = report.rules['auto']! + 1;
        if (g.isEmpty) continue; // regra interna do Foundry sem efeito na ficha
        for (final x in g) {
          if (when!.isNotEmpty) x['when'] = when;
          // A mesma concessão duas vezes (regra repetida no compêndio) conta uma.
          if (x['_choice'] == null && grants.any((y) => jsonEncode(y) == jsonEncode(x))) continue;
          final target = x['_choice'];
          x.remove('_choice');
          if (target is Map<String, dynamic>) {
            (target['grants'] as List).add(x);
          } else {
            grants.add(x);
          }
        }
        continue;
      }
      if (support == 'cosmetic') {
        report.rules['cosmetic'] = report.rules['cosmetic']! + 1;
        final sub = r['suboptions'];
        if (k == 'RollOption' && sub is List && r['toggleable'] == true) {
          // Alternância do jogador (ex.: sintonia do solarian): vira escolha.
          choices.add({
            'group': appSlug('${r['option']}'),
            'count': 1,
            'mutable': true,
            'label': appSlug('${r['option']}').replaceAll('_', ' '),
            'options': [
              for (final o in sub.whereType<Map>()) {'id': '${o['value']}', 'label': _labelText('${o['label']}')},
            ],
          });
        }
        continue;
      }
      report.rules['manual'] = report.rules['manual']! + 1;
      manual.add({'key': k, 'text': _manualText(r), if (r['predicate'] != null && k != 'ItemAlteration') 'condition': _predicateText(r['predicate'])});
    }
    return (grants: grants, choices: choices, manual: manual);
  }

  /// Predicado → condição `when` do modelo comum; null = não sabemos avaliar.
  Map<String, dynamic>? _when(Object? predicate, [Set<String> rollOptions = const {}]) {
    if (predicate == null) return const {};
    if (predicate is! List) return null;
    final out = <String, dynamic>{};
    for (final p in predicate) {
      if (p is Map && p.length == 1 && p['not'] is String && '${p['not']}'.startsWith('heritage:')) {
        out['notHeritage'] = '${p['not']}'.substring(9);
        continue;
      }
      if (p is! String) return null;
      if (p.startsWith('class:')) {
        out['classId'] = p.substring(6).replaceAll('-', '_');
      } else if (p.startsWith('feat:')) {
        out['feat'] = appSlug(p.substring(5).replaceAll('-', ' '));
      } else if (p == 'self:low-light-vision:from-ancestry') {
        out['ancestryVision'] = 'low-light-vision';
      } else if (p.startsWith('ancestral-unarmed-attack:')) {
        out['option'] = p.substring(25);
      } else if (p.startsWith('heritage:')) {
        out['heritage'] = p.substring(9);
      } else if (rollOptions.any((o) => p.startsWith('$o:'))) {
        // Opção de uma escolha da própria regra (`swimming-animal:aquatic`).
        out['option'] = p.substring(p.indexOf(':') + 1).replaceAll('-', '_');
      } else {
        return null;
      }
    }
    return out;
  }

  String _labelText(String label) {
    final known = labels[label];
    if (known != null) return known;
    if (!label.contains('.')) return label;
    final last = label.split('.').last;
    return last.replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ');
  }

  String _predicateText(Object? p) {
    if (p is List) return p.map(_predicateText).join(', ');
    if (p is Map) {
      return p.entries.map((e) => '${e.key}(${_predicateText(e.value)})').join(' ');
    }
    return '$p';
  }

  Object _manualText(Map<String, dynamic> r) {
    final k = r['key'];
    final sel = r['selector'] is List ? (r['selector'] as List).join(', ') : r['selector'];
    switch (k) {
      case 'ActiveEffectLike':
        return _effectLikeText(r);
      case 'ItemAlteration':
        // "item:slug:transfer-vitality" → "Transfer Vitality".
        final pred = '${(r['predicate'] is List ? (r['predicate'] as List).join(' ') : r['predicate']) ?? r['itemType'] ?? ''}';
        final slug = RegExp(r'item:slug:([a-z0-9-]+)').firstMatch(pred)?.group(1);
        final what = slug == null ? '${r['itemType'] ?? 'item'}' : slug.split('-').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
        final prop = '${r['property'] ?? ''}';
        final val = r['value'] is String || r['value'] is num ? ': ${r['value']}' : '';
        final ptProp = const {'description': 'descrição', 'traits': 'traços', 'damage-type': 'tipo de dano'}[prop] ?? prop;
        return {'en': 'Changes $what ($prop$val)', 'tr': 'Altera $what ($ptProp$val)'};
      case 'FlatModifier':
        return '${_signed(r['value'])} ${r['type'] ?? ''} → ${sel ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
      case 'Immunity':
        return 'Immunity: ${r['type']}';
      case 'Weakness':
        return 'Weakness ${r['value']}: ${r['type']}';
      case 'Note':
        return _labelText('${r['text'] ?? r['title'] ?? ''}');
      case 'AdjustDegreeOfSuccess':
        return 'Degree of success → ${sel ?? ''}: ${r['adjustment']}';
      case 'TempHP':
        return 'Temporary HP ${r['value']}';
      case 'FastHealing':
        return 'Fast healing ${r['value']}';
      case 'MartialProficiency':
        return 'Proficiency: ${_labelText('${r['label'] ?? r['slug']}')}';
    }
    return '$k${sel != null ? ' → $sel' : ''}';
  }

  /// Ajuste direto de um valor da ficha do Foundry, em texto legível
  /// (José, 30/12: aparecia só "ActiveEffectLike").
  Map<String, String> _effectLikeText(Map<String, dynamic> r) {
    final path = '${r['path'] ?? ''}';
    final v = r['value'] is String && '${r['value']}'.startsWith('@') ? '${r['value']}'.replaceAll('@actor.', '') : '${r['value']}';
    if (path.contains('familiarAbilities')) {
      return {'en': 'Familiar abilities per day: $v', 'tr': 'Habilidades de familiar por dia: $v'};
    }
    final what = path
        .replaceAll(RegExp(r'^(system|flags\.pf2e|flags)\.'), '')
        .replaceAll(RegExp(r'\.(value|total|base)$'), '')
        .split('.')
        .where((x) => x != 'attributes' && x != 'skills' && x != 'saves')
        .join(' ')
        .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]!.toLowerCase()}');
    final (en, pt) = switch (r['mode']) {
      'add' => ('+$v', '+$v'),
      'upgrade' => ('at least $v', 'no mínimo $v'),
      'downgrade' => ('at most $v', 'no máximo $v'),
      'subtract' => ('−$v', '−$v'),
      'multiply' => ('×$v', '×$v'),
      _ => ('= $v', '= $v'),
    };
    return {'en': 'Sheet value "$what": $en', 'tr': 'Valor da ficha "$what": $pt'};
  }

  String _signed(Object? v) => v is num && v >= 0 ? '+$v' : '$v';

  num? _num(Object? v) {
    if (v is num) return v;
    if (v is String) return num.tryParse(v);
    return null;
  }

  /// Fórmula do Foundry → fórmula do app (`level`), ou null.
  Object? _formula(Object? v) {
    if (v is num) return v;
    if (v is! String) return null;
    final n = num.tryParse(v);
    if (n != null) return n;
    final f = v.replaceAll('@actor.level', 'level');
    return f.contains('@') || f.contains('{') ? null : f;
  }

  List<Map<String, dynamic>>? _autoGrant(String key, Map<String, dynamic> r, Map<String, Map<String, dynamic>> choiceByFlag, Set<String> visiting) {
    final k = r['key'];
    Map<String, dynamic>? choiceRef(Object? v) {
      final m = RegExp(r'\{item\|flags\.(?:system|sf2e)\.rulesSelections\.(\w+)(?:\.\w+)?\}').firstMatch('$v');
      return m == null ? null : choiceByFlag[m.group(1)];
    }

    // Campo de uma escolha composta (`...rulesSelections.choice.size`): a
    // concessão vai para cada opção com o valor dela.
    List<Map<String, dynamic>>? perOption(Object? v, Map<String, dynamic>? Function(Object? value) build) {
      final m = RegExp(r'^\{item\|flags\.(?:system|sf2e)\.rulesSelections\.(\w+)\.(\w+)\}$').firstMatch('$v');
      final ch = m == null ? null : choiceByFlag[m.group(1)];
      if (ch == null) return null;
      final opts = ((ch['options'] as List?) ?? const []).whereType<Map>().where((o) => o['values'] is Map).toList();
      if (opts.isEmpty) return null;
      for (final o in opts) {
        final g = build((o['values'] as Map)[m!.group(2)]);
        if (g != null) ((o['grants'] ??= <Map<String, dynamic>>[]) as List).add(g);
      }
      return const [];
    }

    switch (k) {
      case 'FlatModifier':
        return flatModifierGrant(r);
      case 'ActiveEffectLike':
        final path = '${r['path']}';
        final mode = '${r['mode']}';
        final skill = RegExp(r'^system\.skills\.([^.]+)\.rank$').firstMatch(path);
        if (skill != null && (mode == 'upgrade' || mode == 'override')) {
          final rank = _num(r['value'])?.toInt() ?? 1;
          final target = skill.group(1)!;
          final ch = choiceRef(target);
          if (ch != null) return [{'type': 'skill', 'skill': '@option', 'rank': rank, 'fallback': 'choice', '_choice': ch}];
          if (target.contains('{')) return null;
          if (target.endsWith('-lore')) return [{'type': 'lore', 'name': _loreName(target), 'ranks': {'1': rank}}];
          return [{'type': 'skill', 'skill': target.replaceAll('-', '_'), 'rank': rank, 'fallback': 'choice'}];
        }
        final templ = choiceRef(path);
        if (templ != null && (mode == 'upgrade' || mode == 'override')) {
          // Caminho escolhido (ex.: Canny Acumen: salvamento ou Percepção).
          for (final o in ((templ['options'] as List?) ?? const []).whereType<Map>()) {
            final t = RegExp(r'^system\.(?:saves\.(\w+)|(perception))\.rank$').firstMatch('${o['id']}');
            if (t != null) o['id'] = t.group(1) ?? t.group(2);
          }
          return [{'type': 'rank', 'target': '@option', ..._rankValue(r['value']), '_choice': templ}];
        }
        final prof = RegExp(r'^system\.(?:saves\.(\w+)|perception|proficiencies\.(?:attacks|defenses)\.(\w+)|proficiencies\.classDCs\.\w+)\.rank$').firstMatch(path);
        if (prof != null && mode == 'upgrade') {
          final target = prof.group(1) ?? prof.group(2) ?? (path.contains('perception') ? 'perception' : 'classDC');
          return [{'type': 'rank', 'target': target, ..._rankValue(r['value'])}];
        }
        if (path == 'system.attributes.ancestryhp') {
          final each = perOption(r['value'], (x) => _num(x) == null ? null : {'type': 'ancestryHp', 'value': _num(x)});
          if (each != null) return each;
          final v = _num(r['value']);
          return v == null ? null : [{'type': 'ancestryHp', 'value': v}];
        }
        if (path == 'system.attributes.reach.base') {
          return [{'type': 'note', 'text': {'en': 'Reach ${feetToGameMeters(_num(r['value']) ?? 5)} m', 'pt': 'Alcance ${feetToGameMeters(_num(r['value']) ?? 5)} m'}}];
        }
        if (path.startsWith('flags.')) return const []; // estado interno do Foundry
        return null;
      case 'GrantItem':
        final uuid = '${r['uuid']}';
        final ch = choiceRef(uuid);
        if (ch != null) return [{'type': 'feat', 'feat': '@option', '_choice': ch}];
        final target = resolve(uuid);
        report.grantsTotal++;
        if (target == null) {
          report.unresolvedRefs.add(uuid);
          return null;
        }
        report.grantsResolved++;
        if (visiting.contains(target)) {
          report.cycles.add([...visiting, target].join(' → '));
          return const [];
        }
        final type = docs[target]!['type'];
        if (type == 'feat') return [{'type': 'feat', 'feat': idOf(target), 'key': target}];
        if (type == 'action') {
          // Ação concedida (José, 30/12: antes aparecia só "action"): leva
          // custo, texto e frequência para virar habilidade na ficha e na hotbar.
          final sys = _sys(target);
          final actionType = '${(sys['actionType'] as Map?)?['value'] ?? 'action'}';
          final count = (sys['actions'] as Map?)?['value'];
          final text = textOf(target);
          final freq = sys['frequency'];
          return [
            {
              'type': 'action',
              'action': idOf(target),
              'key': target,
              'name': docs[target]!['name'],
              'actions': switch (actionType) { 'reaction' => 'Reaction', 'free' => 'Free', 'passive' => '', _ => '${count ?? 1}' },
              'summary': firstSentence(text),
              'text': text,
              if (freq is Map && freq['per'] != null) 'frequency': {'per': '${freq['per']}', 'times': (freq['max'] as num?) ?? 1},
              'traits': [for (final t in (((sys['traits'] as Map?)?['value'] as List?) ?? const [])) _title('$t')],
            }
          ];
        }
        return [{'type': 'note', 'text': '${docs[target]!['name']}', 'key': target}];
      case 'Sense':
        if (r['mode'] == 'remove') return null;
        final range = _num(r['range']);
        if (r['range'] != null && range == null) return null;
        return [
          {
            'type': 'sense',
            'sense': '${r['selector']}'.replaceAll('-', '_'),
            'precision': '${r['acuity'] ?? 'precise'}',
            if (range != null) 'range': feetToGameMeters(range),
          }
        ];
      case 'BaseSpeed':
        final v = _num(r['value']);
        if (v == null) return null;
        return [{'type': 'speed', 'mode': '${r['selector']}', 'value': feetToGameMeters(v)}];
      case 'CreatureSize':
        final each = perOption(r['value'], (x) => _sizeMap['$x'] == null ? null : {'type': 'size', 'size': _sizeMap['$x']});
        if (each != null) return each;
        final ch = choiceRef(r['value']);
        if (ch != null) return [{'type': 'size', 'size': '@option', '_choice': ch}];
        final s = _sizeMap['${r['value']}'];
        return s == null ? null : [{'type': 'size', 'size': s}];
      case 'Resistance':
        final types = r['type'] is List ? [for (final t in r['type'] as List) '$t'] : ['${r['type']}'];
        final v = _formula(r['value']);
        if (v == null) return null;
        return [for (final t in types) {'type': 'resistance', 'damage': t, 'value': v}];
      case 'ActorTraits':
        return [for (final t in ((r['add'] as List?) ?? const [])) {'type': 'trait', 'trait': '$t'}];
      case 'Strike':
        final dmgRaw = r['damage'];
        final dmg = dmgRaw is Map && dmgRaw['base'] is Map ? dmgRaw['base'] as Map : const {};
        final slug = '${r['slug'] ?? appSlug(_labelText('${r['label']}'))}';
        return [
          {
            'type': 'strike',
            'attack': slug.replaceAll('-', '_'),
            'name': _labelText('${r['label'] ?? slug}'),
            'damage': '${dmg['dice'] ?? 1}${dmg['die'] ?? 'd4'}',
            'damageType': '${dmg['damageType'] ?? 'bludgeoning'}',
            'category': '${r['category'] ?? 'unarmed'}',
            'group': '${r['group'] ?? 'brawling'}',
            'traits': [for (final t in ((r['traits'] as List?) ?? const [])) '$t'],
            if (r['range'] is Map && (r['range'] as Map)['increment'] != null) 'range': feetToGameMeters(_num((r['range'] as Map)['increment']) ?? 0),
          }
        ];
    }
    return null;
  }

  /// Grau fixo ou por nível (`ternary(gte(@actor.level,17),3,2)` → 2, e 3 a partir do 17º).
  Map<String, dynamic> _rankValue(Object? v) {
    final n = _num(v);
    if (n != null) return {'rank': n.toInt()};
    final m = RegExp(r'^ternary\(gte\(@actor\.level,(\d+)\),(\d+),(\d+)\)$').firstMatch('$v'.replaceAll(' ', ''));
    if (m != null) return {'rank': int.parse(m.group(3)!), 'ranks': {m.group(1)!: int.parse(m.group(2)!)}};
    return {'rank': 1};
  }

  String _loreName(String slug) =>
      slug.split('-').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

  /// ChoiceSet → escolha do modelo comum (`group`, `options`, `grants`).
  Map<String, dynamic>? _choiceSet(String key, Map<String, dynamic> r) {
    final flag = '${r['flag'] ?? 'choice'}';
    final c = r['choices'];
    final options = <Map<String, dynamic>>[];
    String? from;
    if (c is List) {
      final seen = <String>{};
      for (final o in c.whereType<Map>()) {
        final v = o['value'];
        // Valor composto (ex.: {size, hitPoints}): o ID é o campo que nomeia.
        final id = v is Map ? '${v['size'] ?? v['value'] ?? v['slug'] ?? v.values.firstWhere((x) => x is String, orElse: () => v.values.first)}' : '$v';
        // Valor repetido com rótulo diferente (erro do compêndio): vale o primeiro.
        if (!seen.add(id)) continue;
        final label = '${o['label'] ?? id}';
        final uuidKey = id.startsWith('Compendium.') ? resolve(id) : null;
        options.add({
          'id': uuidKey != null ? idOf(uuidKey) : id.replaceAll('-', '_'),
          'label': uuidKey != null ? docs[uuidKey]!['name'] : (label.startsWith('PF2E.Skill.') ? label.substring(11) : _labelText(label)),
          'key': ?uuidKey,
          if (v is Map) 'values': Map<String, dynamic>.from(v),
        });
      }
    } else if (c is Map && c['config'] == 'skills') {
      from = 'skills';
    } else if (c is Map && c['filter'] is List) {
      final tags = [for (final f in c['filter'] as List) if (f is String && f.startsWith('item:tag:')) f.substring(9)];
      if (tags.isEmpty) return null;
      for (final e in docs.entries) {
        final other = ((((e.value['system'] as Map?)?['traits'] as Map?)?['otherTags'] as List?) ?? const []);
        if (tags.every(other.contains)) options.add({'id': idOf(e.key), 'label': e.value['name'], 'key': e.key});
      }
      if (options.isEmpty) return null;
    } else {
      return null;
    }
    return {
      'group': flag,
      'count': 1,
      'required': true,
      'label': _labelText('${r['prompt'] ?? flag}'),
      'from': ?from,
      if (options.isNotEmpty) 'options': options,
      'grants': <Map<String, dynamic>>[],
    };
  }

  // ------------------------------------------------------------ pré-requisitos

  /// Pré-requisitos do Foundry (texto) → estrutura do app; o que não dá
  /// para conferir vira `{text}` (o mestre confirma).
  Object? prereqsOf(String key, Map<String, String> featIdsByName, Map<String, String> heritageIdsByName, Set<String> skillIds) {
    final list = (((_sys(key)['prerequisites'] as Map?)?['value'] as List?) ?? const []).whereType<Map>().toList();
    if (list.isEmpty) return null;
    final all = <Object>[];
    for (final p in list) {
      final t = '${p['value']}'.trim();
      final skill = RegExp(r'^(trained|expert|master|legendary) in ([A-Za-z ]+)$', caseSensitive: false).firstMatch(t);
      if (skill != null) {
        final rank = _rankNames[skill.group(1)!.toLowerCase()]!;
        // Conhecimento único (regra da casa): todo "X Lore" é a perícia lore.
        final sk = RegExp(r'\blore$', caseSensitive: false).hasMatch(skill.group(2)!.trim()) ? 'lore' : appSlug(skill.group(2)!.trim());
        if (sk == 'perception' || skillIds.contains(sk)) {
          all.add({'skill': sk, 'rank': rank});
          continue;
        }
      }
      final feat = featIdsByName[t.toLowerCase()];
      if (feat != null) {
        all.add({'feat': feat});
        continue;
      }
      final her = heritageIdsByName[t.toLowerCase().replaceAll(RegExp(r' heritage$'), '')];
      if (her != null) {
        all.add({'heritage': her});
        continue;
      }
      all.add({'text': t});
    }
    return all.length == 1 ? all.first : {'all': all};
  }

  // ------------------------------------------------------------ adaptação

  /// Junta os catálogos no JSON do sistema [system] (no lugar). Entradas
  /// antigas de mesmo ID cedem lugar, mas o que só elas tinham e tem
  /// equivalência comprovada (ações implementadas, texto físico,
  /// progressão) é preservado.
  void applyTo(Map<String, dynamic> system) {
    final featIdsByName = <String, String>{};
    final heritageIdsByName = <String, String>{};
    final skillIds = {for (final sk in ((system['skills'] as List?) ?? const []).whereType<Map>()) '${sk['id']}'};
    final feats = <String, Map<String, dynamic>>{};
    final links = (system['catalogLinks'] as Map?) ?? const {};

    // Equivalência com as ancestralidades antigas (planilhas/sistema): o ID
    // público antigo fica (por ID, alias ou nome em inglês) e o do catálogo
    // vira alias. Feito antes de qualquer ID ser calculado.
    final oldAncList = [for (final a in ((system['ancestries'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(a)];
    final legacyOf = <String, Map<String, dynamic>>{};
    for (final rec in ancestryRecords) {
      final slug = '${rec['id']}'.replaceAll('-', '_');
      final key = '${rec['document']}';
      final hits = [
        for (final o in oldAncList)
          if (o['id'] == slug || ((o['aliases'] as List?) ?? const []).contains(slug) || _en(o['name']) == _en(docs[key]?['name'])) o,
      ];
      if (hits.length != 1) continue;
      final old = hits.first;
      legacyOf[key] = old;
      final oldHer = ((old['heritages'] as List?) ?? const []).whereType<Map>().where((h) => h['versatile'] != true).toList();
      for (final h in ((rec['heritages'] as List?) ?? const [])) {
        if (docs.containsKey('$h')) _adopt('$h', _byName(oldHer, '$h'));
      }
      final oldTraits = ((old['traits'] as List?) ?? const []).whereType<Map>().toList();
      for (final g in ((rec['grants'] as List?) ?? const []).whereType<Map>()) {
        if (docs.containsKey('${g['document']}')) _adopt('${g['document']}', _byName(oldTraits, '${g['document']}'));
      }
      final oldFeats = ((old['feats'] as List?) ?? const []).whereType<Map>().toList();
      final groupKeys = [for (final f in featGroups['${rec['id']}'] ?? [for (final f in ((rec['feats'] as List?) ?? const [])) '$f']) if (docs.containsKey(f)) f];
      for (final f in groupKeys) {
        _adopt(f, _byName(oldFeats, f));
      }
      // Nome antigo encurtado ("Blessed Shot" → "Forge-Blessed Shot"): só
      // quando um único talento do grupo, ainda sem par, termina com ele.
      final taken = {for (final f in groupKeys) ?_adopted[f]};
      for (final o in oldFeats.where((o) => !taken.contains('${o['id']}'))) {
        final hits = [for (final f in groupKeys) if (!_adopted.containsKey(f) && '${docs[f]!['name']}'.toLowerCase().endsWith(_en(o['name']))) f];
        if (hits.length == 1) _adopt(hits.first, o);
      }
    }
    // Registro antigo de um talento adotado (para herdar a mecânica feita à mão).
    final oldFeatById = <String, Map>{
      for (final o in legacyOf.values)
        for (final f in ((o['feats'] as List?) ?? const []).whereType<Map>()) '${f['id']}': f,
    };

    // Talentos referenciados (ancestralidade, classe, concedidos).
    void collectFeat(String key) {
      if (!docs.containsKey(key) || docs[key]!['type'] != 'feat') return;
      featIdsByName['${docs[key]!['name']}'.toLowerCase()] = idOf(key);
    }

    for (final d in docs.entries) {
      collectFeat(d.key);
      if (d.value['type'] == 'heritage') heritageIdsByName['${d.value['name']}'.toLowerCase()] = idOf(d.key);
    }

    Map<String, dynamic> featDef(String key, {String? ancestryId, String? classId}) {
      final existing = feats[key];
      if (existing != null) {
        if (ancestryId != null && !(existing['ancestryIds'] as List).contains(ancestryId)) (existing['ancestryIds'] as List).add(ancestryId);
        if (classId != null && !(existing['classIds'] as List).contains(classId)) (existing['classIds'] as List).add(classId);
        return existing;
      }
      final sys = _sys(key);
      final text = textOf(key);
      final rules = rulesOf(key, visiting: {key});
      final traits = [for (final t in (((sys['traits'] as Map?)?['value'] as List?) ?? const [])) _title('$t')];
      final actions = ((sys['actions'] as Map?)?['value']);
      final actionType = '${(sys['actionType'] as Map?)?['value'] ?? 'passive'}';
      final level = ((sys['level'] as Map?)?['value'] as num?)?.toInt() ?? 1;
      final category = '${sys['category'] ?? ''}';
      return feats[key] = {
        'id': idOf(key),
        'key': key,
        'catalog': true,
        'name': docs[key]!['name'],
        'level': level,
        'category': category,
        'traits': traits,
        'groups': [if (category.isNotEmpty) _title(category)],
        'rarity': '${(sys['traits'] as Map?)?['rarity'] ?? 'common'}',
        'actions': switch (actionType) { 'reaction' => 'Reaction', 'free' => 'Free', 'action' => '${actions ?? 1}', _ => '' },
        'kind': actionType == 'passive' ? 'passive' : 'active',
        'summary': firstSentence(text),
        'text': text,
        'source': _source(sys),
        'prereq': [for (final p in (((sys['prerequisites'] as Map?)?['value'] as List?) ?? const []).whereType<Map>()) '${p['value']}'].join('; '),
        'prereqs': ?prereqsOf(key, featIdsByName, heritageIdsByName, skillIds),
        if (RegExp(r'trained in (?:a|one) Lore (?:subcategory|skill)?\s*of your choice', caseSensitive: false).hasMatch(text) || docs[key]!['name'] == 'Additional Lore')
          'loreChoice': true,
        'ancestryIds': [?ancestryId],
        'classIds': [?classId],
        if (rules.grants.isNotEmpty) 'grants': rules.grants,
        if (rules.choices.isNotEmpty) 'choices': rules.choices,
        if (rules.manual.isNotEmpty) 'manual': rules.manual,
      }..addAll(_legacyFields(oldFeatById[_adopted[key]], key, rules.grants.isEmpty, rules.choices.isEmpty));
    }

    // ---- ancestralidades
    final oldAnc = {for (final a in ((system['ancestries'] as List?) ?? const []).whereType<Map>()) '${a['id']}': Map<String, dynamic>.from(a)};
    final versatile = [for (final k in versatileKeys) if (docs.containsKey(k)) _heritage(k, null, versatile: true)];
    final ancestries = <Map<String, dynamic>>[];
    for (final rec in ancestryRecords) {
      final key = '${rec['document']}';
      final legacy = legacyOf[key];
      final slug = '${rec['id']}'.replaceAll('-', '_');
      final id = legacy == null ? slug : '${legacy['id']}';
      final sys = _sys(key);
      final old = legacy ?? oldAnc[id];
      // Habilidades feitas à mão (reações, situacionais) ligadas à herança:
      // a concessão de ação do catálogo com o mesmo nome cede lugar a elas.
      final oldAbilities = ((old?['abilities'] as List?) ?? const []).whereType<Map>().toList();
      final implemented = {for (final a in oldAbilities) _en(a['name'])};
      final traits = <Map<String, dynamic>>[];
      final vision = '${rec['vision'] ?? sys['vision'] ?? 'normal'}';
      if (vision != 'normal') {
        // O catálogo só diz o tipo de visão: nome e explicação vêm do
        // glossário de sentidos (EN e PT), senão a habilidade fica sem texto.
        final g = creatureTraitOf(vision, kind: 'sense');
        traits.add({
          'id': vision.replaceAll('-', '_'),
          'name': g?.name ?? _title(vision.replaceAll('-', ' ')),
          if (g != null) 'text': {'en': '${g.description['en']}\n\n${g.vtt['en']}', 'pt': '${g.description['pt']}\n\n${g.vtt['pt']}'},
          'kind': 'passive',
          'grants': [{'type': 'sense', 'sense': vision.replaceAll('-', '_'), 'precision': 'precise'}],
        });
      }
      for (final g in ((rec['grants'] as List?) ?? const []).whereType<Map>()) {
        final gk = '${g['document']}';
        if (!docs.containsKey(gk)) continue;
        final r = rulesOf(gk, visiting: {key, gk});
        traits.add({
          'id': idOf(gk),
          'key': gk,
          'name': docs[gk]!['name'],
          'level': g['level'] ?? 1,
          'kind': 'passive',
          'text': textOf(gk),
          if (r.grants.isNotEmpty) 'grants': r.grants,
          if (r.choices.isNotEmpty) 'choices': r.choices,
          if (r.manual.isNotEmpty) 'manual': r.manual,
        });
      }
      // Ações já implementadas nos dados antigos (mesmo ID = equivalência).
      for (final t in traits) {
        final o = ((old?['traits'] as List?) ?? const []).whereType<Map>().where((x) => x['id'] == t['id']).firstOrNull;
        t.addAll(_legacyFields(o, '${t['key'] ?? ''}', (t['grants'] as List?)?.isEmpty ?? true, (t['choices'] as List?)?.isEmpty ?? true));
      }
      final r = rulesOf(key, visiting: {key});
      // Escolhas feitas à mão na ancestralidade antiga (tamanho, ataque
      // natural): ficam no lugar das equivalentes do catálogo, com os mesmos
      // grupos que as fichas já gravaram.
      final oldChoices = ((old?['choices'] as List?) ?? const []).whereType<Map>().toList();
      final oldGroups = {for (final c in oldChoices) _en(c['label'])};
      final catChoices = [
        for (final c in r.choices)
          if (!(oldGroups.contains('size') && ((c['options'] as List?) ?? const []).every((o) => _sizeMap.containsKey('${(o as Map)['id']}')))) c,
      ];
      final heritages = [
        for (final h in ((rec['heritages'] as List?) ?? const []))
          if (docs.containsKey('$h')) _heritage('$h', id, old: old, implemented: implemented),
        for (final v in versatile) {...v},
      ];
      final group = [
        ...featGroups['${rec['id']}'] ?? [for (final f in ((rec['feats'] as List?) ?? const [])) '$f'],
        // Vínculos do catálogo bilíngue que o catálogo mecânico não tinha
        // (talentos compartilhados): `system.catalogLinks`.
        for (final f in ((links['ancestryFeats'] as Map?)?['${rec['id']}'] as List?) ?? const []) '$f',
      ];
      // Talentos padronizados (Ancestral Skills...): nível e parâmetros
      // próprios de cada ancestralidade.
      final standard = [
        for (final o in (((links['standardizedFeats'] as Map?)?['${rec['id']}'] as List?) ?? const []).whereType<Map>())
          if (docs.containsKey('${o['feat']}')) o,
      ];
      for (final o in standard) {
        if (!group.contains('${o['feat']}')) group.add('${o['feat']}');
      }
      for (final f in group) {
        if (docs.containsKey(f)) featDef(f, ancestryId: id);
      }
      for (final o in standard) {
        if (o['params'] == null) continue;
        final def = featDef('${o['feat']}', ancestryId: id);
        ((def['standardParams'] ??= <String, dynamic>{}) as Map)[id] = o['params'];
      }
      final boostSlots = [for (final s in ((rec['boostSlots'] as List?) ?? const [])) [for (final a in (s as List)) '$a']];
      final flawSlots = [for (final s in ((rec['flawSlots'] as List?) ?? const [])) [for (final a in (s as List)) '$a']];
      final langs = (rec['languages'] as Map?) ?? const {};
      final extra = (rec['additionalLanguages'] as Map?) ?? const {};
      final fields = Map<String, dynamic>.from((rec['fields'] as Map?) ?? const {});
      ancestries.add({
        'id': id,
        'key': key,
        'name': rec['name'],
        'imported': true,
        'catalog': true,
        'rarity': rec['rarity'] ?? 'common',
        'source': rec['source'] ?? _source(sys),
        'fields': {'hp': fields['hp'] ?? sys['hp'], 'speed': fields['speed'] ?? feetToGameMeters(_num(sys['speed']) ?? 25)},
        'size': _sizeMap['${rec['size'] ?? sys['size']}'] ?? 'medium',
        'reach': feetToGameMeters(_num(sys['reach']) ?? 5),
        'hands': sys['hands'] ?? 2,
        'vision': vision,
        'creatureTraits': [for (final t in ((rec['creatureTraits'] as List?) ?? const [])) '$t'],
        'languages': [for (final l in ((langs['value'] as List?) ?? const [])) '$l'],
        'additionalLanguages': {'count': extra['count'] ?? 0, 'options': [for (final l in ((extra['value'] as List?) ?? const [])) '$l']},
        'boostSlots': boostSlots,
        'flawSlots': flawSlots,
        // Formato antigo (telas que ainda leem `boosts`/`flaws`).
        'boosts': [for (final s in boostSlots) s.length == 1 ? s.first : 'free'],
        'flaws': [for (final s in flawSlots) if (s.length == 1) s.first],
        'description': textOf(key).split('\n').first,
        'physical': old?['physical'],
        'progression': old?['progression'] ?? 'You gain an ancestry feat at 1st level and another at 5th, 9th, 13th and 17th level.',
        'heritageLabel': old?['heritageLabel'] ?? 'Heritage',
        'traits': traits,
        'heritages': heritages,
        'featIds': [for (final f in group.toSet()) if (docs.containsKey(f)) idOf(f)],
        if (standard.isNotEmpty)
          'standardFeats': [
            for (final o in standard) {'feat': idOf('${o['feat']}'), 'level': o['level'], if (o['params'] != null) 'params': o['params']},
          ],
        if (links.isNotEmpty)
          if (journalText(key, pageKey: (links['journals'] as Map?)?['${rec['id']}'] as String?) case final page? when page.isNotEmpty) 'journal': page,
        if (r.grants.isNotEmpty) 'grants': [
          for (final g in r.grants)
            // Tamanho/PV da escolha antiga já vêm das opções dela.
            if (!(oldChoices.isNotEmpty && (g['type'] == 'size' || g['type'] == 'ancestryHp'))) g,
        ],
        if ([...oldChoices, ...catChoices].isNotEmpty) 'choices': [...oldChoices, ...catChoices],
        if (r.manual.isNotEmpty) 'manual': r.manual,
        if (legacy != null || slug != id) 'aliases': {...((old?['aliases'] as List?) ?? const []).map((e) => '$e'), if (slug != id) slug}.toList(),
        if (oldAbilities.isNotEmpty) 'abilities': oldAbilities,
        if (old?['naturalAttacks'] != null) 'naturalAttacks': old!['naturalAttacks'],
        if (old?['speedFromHeritage'] != null) 'speedFromHeritage': old!['speedFromHeritage'],
      });
    }
    // Talentos das heranças versáteis (borai, ciborgue...).
    for (final v in versatile) {
      final group = featGroups[appSlug('${v['name']}').replaceAll('_', '-')] ?? const [];
      for (final f in group) {
        if (docs.containsKey(f)) featDef(f)['heritageIds'] = [...?(featDef(f)['heritageIds'] as List?), v['id']];
      }
    }
    // Ancestralidades antigas que o catálogo não cobre continuam.
    final covered = {for (final a in ancestries) a['id']};
    for (final o in oldAnc.values) {
      if (!covered.contains(o['id'])) ancestries.add(o);
    }
    system['ancestries'] = ancestries;

    // ---- antecedentes
    system['backgrounds'] = [for (final b in backgroundRecords) _background(b, featDef)];

    // ---- classes (mescla com as entradas antigas: ações, magias, traduções)
    final oldClasses = {for (final c in ((system['classes'] as List?) ?? const []).whereType<Map>()) '${c['id']}': Map<String, dynamic>.from(c)};
    final classes = <Map<String, dynamic>>[];
    for (final rec in classRecords) {
      final id = '${rec['id']}'.replaceAll('-', '_');
      final merged = _class(rec, oldClasses[id] ?? {'id': id, 'name': rec['name']}, featDef);
      classes.add(merged);
      oldClasses.remove(id);
    }
    classes.addAll(oldClasses.values);
    system['classes'] = classes;

    // ---- divindades presentes nos documentos (para escolhas dependentes)
    system['deities'] = [
      for (final d in docs.entries)
        if (d.value['type'] == 'deity')
          {
            'id': idOf(d.key),
            'key': d.key,
            'name': d.value['name'],
            'attributes': [for (final a in ((_sys(d.key)['attribute'] as List?) ?? const [])) '$a'],
            'skills': [for (final s in ((_sys(d.key)['skill'] as List?) ?? const [])) '$s'],
          },
    ];

    system['catalogFeats'] = feats.values.toList();
    report.records
      ..['ancestries'] = ancestryRecords.length
      ..['heritages'] = ancestries.fold<int>(0, (a, x) => a + ((x['heritages'] as List).where((h) => h['versatile'] != true).length))
      ..['versatileHeritages'] = versatile.length
      ..['backgrounds'] = backgroundRecords.length
      ..['classes'] = classRecords.length
      ..['feats'] = feats.length;
    system['catalogInfo'] = {
      'creation': creation,
      'sourceRevision': sourceRevision,
      'report': report.toJson(),
    };
  }

  String _title(String s) => s.isEmpty ? s : s.split(' ').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

  Map<String, dynamic> _heritage(String key, String? ancestryId, {bool versatile = false, Map<String, dynamic>? old, Set<String> implemented = const {}}) {
    final sys = _sys(key);
    final r = rulesOf(key, visiting: {key});
    final ov = heritageOverrides[key];
    final id = idOf(key);
    final oldH = ((old?['heritages'] as List?) ?? const []).whereType<Map>().where((h) => h['id'] == id).firstOrNull;
    final text = textOf(key);
    // Ação concedida que os dados antigos já implementam (mesmo nome):
    // fica a implementação antiga (custo, gatilho, duração testados).
    final grants = [for (final g in r.grants) if (!(g['type'] == 'action' && implemented.contains(_en(g['name'])))) g];
    if (ov?['trainedSkill'] != null && !grants.any((g) => g['type'] == 'skill' && g['skill'] == ov!['trainedSkill'])) {
      grants.add({'type': 'skill', 'skill': ov!['trainedSkill'], 'rank': 1, 'fallback': 'choice'});
    }
    return {
      'id': id,
      'key': key,
      'name': docs[key]!['name'],
      'summary': firstSentence(text),
      'text': text,
      'source': _source(sys),
      'rarity': '${(sys['traits'] as Map?)?['rarity'] ?? 'common'}',
      if (versatile) 'versatile': true,
      if (versatile) 'traitsGranted': [for (final t in (((sys['traits'] as Map?)?['value'] as List?) ?? const [])) '$t'],
      if (ov != null)
        'creation': {
          if (ov['standardAncestryBoost'] != null) 'boost': ov['standardAncestryBoost'],
          if (ov['standardAncestryFlaw'] != null) 'flaw': ov['standardAncestryFlaw'],
          if (ov['excludeFromFree'] != null) 'excludeFromFree': ov['excludeFromFree'],
          if (ov['ancestryHpOverride'] != null) 'ancestryHp': ov['ancestryHpOverride'],
        },
      if (grants.isNotEmpty) 'grants': grants,
      if (r.choices.isNotEmpty) 'choices': r.choices,
      if (r.manual.isNotEmpty) 'manual': r.manual,
      'slug': '${sys['slug'] ?? ''}',
      if (_aliases[key] != null) 'aliases': _aliases[key]!.toList(),
    }..addAll(_legacyFields(oldH, key, grants.isEmpty, r.choices.isEmpty));
  }

  /// Mecânica feita à mão de um registro antigo equivalente (planilhas
  /// revisadas e testadas): quando existe, prevalece sobre a interpretação
  /// automática do catálogo (concessões, escolhas, pré-requisitos, ações).
  Map<String, dynamic> _legacyFields(Map? old, String key, bool noGrants, bool noChoices) {
    if (old == null) return const {};
    return {
      for (final f in [..._handMade, 'grants', 'choices', 'prereqs', 'repeatable', 'maxTimes', 'loreChoice'])
        if (old[f] != null) f: old[f],
      if (_aliases[key] != null || old['aliases'] != null)
        'aliases': {...((old['aliases'] as List?) ?? const []).map((e) => '$e'), ...?_aliases[key]}.toList(),
    };
  }

  Map<String, dynamic> _background(Map<String, dynamic> rec, Map<String, dynamic> Function(String key, {String? ancestryId, String? classId}) featDef) {
    final key = '${rec['document']}';
    final sys = _sys(key);
    final r = rulesOf(key, visiting: {key});
    final trained = (rec['trainedSkills'] as Map?) ?? const {};
    final grants = <Map<String, dynamic>>[
      for (final s in ((trained['value'] as List?) ?? const [])) {'type': 'skill', 'skill': '$s'.replaceAll('-', '_'), 'rank': 1, 'fallback': 'choice'},
      for (final l in ((trained['lore'] as List?) ?? const [])) {'type': 'lore', 'name': '$l'},
    ];
    // Concessões do registro (talento da fonte), sem repetir as do rule element.
    final seenFeats = {for (final g in r.grants) if (g['type'] == 'feat') g['feat']};
    for (final g in ((rec['grants'] as List?) ?? const []).whereType<Map>()) {
      final gk = '${g['document']}';
      report.grantsTotal++;
      if (!docs.containsKey(gk)) {
        report.unresolvedRefs.add('${g['sourceRef'] ?? gk}');
        continue;
      }
      report.grantsResolved++;
      final def = featDef(gk);
      if (seenFeats.add(def['id'])) grants.add({'type': 'feat', 'feat': def['id'], 'key': gk, if (g['basis'] != null) 'basis': g['basis']});
    }
    for (final g in r.grants) {
      if (g['type'] == 'feat' && g['key'] != null) featDef('${g['key']}');
      grants.add(g);
    }
    final dep = rec['dependentChoices'];
    final text = textOf(key);
    return {
      'id': '${rec['id']}'.replaceAll('-', '_'),
      'key': key,
      'name': rec['name'],
      'rarity': rec['rarity'] ?? 'common',
      'source': rec['source'] ?? _source(sys),
      'summary': firstSentence(text),
      'text': text,
      'boostSlots': [for (final s in ((rec['boostSlots'] as List?) ?? const [])) [for (final a in (s as List)) '$a']],
      'boostSelectors': [for (final s in ((rec['boostSelectors'] as List?) ?? const [])) '$s'],
      'grants': grants,
      if (r.choices.isNotEmpty) 'choices': r.choices,
      if (r.manual.isNotEmpty) 'manual': r.manual,
      if (dep is Map) 'dependent': Map<String, dynamic>.from(dep),
    };
  }

  Map<String, dynamic> _class(Map<String, dynamic> rec, Map<String, dynamic> old,
      Map<String, dynamic> Function(String key, {String? ancestryId, String? classId}) featDef) {
    final id = '${old['id']}';
    final key = '${rec['document']}';
    final sys = _sys(key);
    final out = Map<String, dynamic>.from(old);
    out['key'] = key;
    out['catalog'] = true;
    out['source'] = rec['source'] ?? _source(sys);
    out['fields'] = {...Map<String, dynamic>.from((old['fields'] as Map?) ?? const {}), 'hp': (rec['fields'] as Map?)?['hp'] ?? sys['hp']};
    out['keyAttributes'] = [for (final a in ((rec['keyAttributes'] as List?) ?? const [])) '$a'];
    out['keyAttribute'] = (out['keyAttributes'] as List).firstOrNull;
    final saves = (sys['savingThrows'] as Map?) ?? const {};
    out['saveRanks'] = {for (final s in ['fortitude', 'reflex', 'will']) s: (saves[s] as num?)?.toInt() ?? 0};
    out['otherRanks'] = {'perception': (sys['perception'] as num?)?.toInt() ?? 0};
    final attacks = (sys['attacks'] as Map?) ?? const {};
    final defenses = (sys['defenses'] as Map?) ?? const {};
    out['proficiencyRanks'] = {
      for (final cat in ['unarmed', 'simple', 'martial', 'advanced']) cat: (attacks[cat] as num?)?.toInt() ?? 0,
    };
    out['defenseRanks'] = {for (final d in ['unarmored', 'light', 'medium', 'heavy']) d: (defenses[d] as num?)?.toInt() ?? 0};
    // Listas usadas pela loja e pela ficha (classes novas não as tinham).
    out['armorProficiencies'] ??= [for (final d in ['unarmored', 'light', 'medium', 'heavy']) if (((defenses[d] as num?) ?? 0) > 0) d];
    out['weaponProficiencies'] ??= [for (final a in ['unarmed', 'simple', 'martial', 'advanced']) if (((attacks[a] as num?) ?? 0) > 0) a];
    out['inputDefaults'] = {
      ...Map<String, dynamic>.from((old['inputDefaults'] as Map?) ?? const {}),
      'armorRank': (defenses['unarmored'] as num?)?.toInt() ?? 1,
      if (sys['spellcasting'] != null) 'spellRank': (sys['spellcasting'] as num?)?.toInt() ?? 0,
    };
    final trained = (rec['trainedSkills'] as Map?) ?? const {};
    out['skillChoices'] = {
      ...Map<String, dynamic>.from((old['skillChoices'] as Map?) ?? const {}),
      'count': (trained['additional'] as num?)?.toInt() ?? 0,
      'fixed': const [],
      'from': 'any',
      'plusInt': true,
    };
    out['trainedSkills'] = [for (final s in ((trained['value'] as List?) ?? const [])) '$s'.replaceAll('-', '_')];
    out['featLevels'] = rec['featLevels'];
    // Eixos de escolha da classe (quantos a classe tiver).
    final axes = <Map<String, dynamic>>[];
    for (final ch in ((rec['subclassChoices'] as List?) ?? const []).whereType<Map>()) {
      final feature = '${ch['feature']}';
      axes.add({
        'id': '${ch['id']}',
        'feature': idOf(feature),
        'label': docs[feature]?['name'] ?? ch['id'],
        'level': ch['level'] ?? 1,
        'pick': ch['pick'] ?? 1,
        'options': [for (final o in ((ch['options'] as List?) ?? const [])) if (docs.containsKey('$o')) _feature('$o', id)],
      });
    }
    out['choiceAxes'] = axes;
    // Compatibilidade: o 1º eixo continua sendo a "subclasse" das telas e
    // das fichas antigas; o Solarian não escolhe (tem as três manifestações).
    if (axes.isNotEmpty) {
      final first = axes.first;
      final oldSubs = {for (final s in ((old['subclasses'] as List?) ?? const []).whereType<Map>()) '${s['id']}': s};
      out['subclassLabel'] = first['label'];
      out['subclassLevel'] = first['level'];
      out['subclasses'] = [
        for (final o in (first['options'] as List).cast<Map<String, dynamic>>())
          {...?oldSubs[o['id']]?.cast<String, dynamic>(), ...o, if (oldSubs[o['id']]?['features'] != null) 'features': oldSubs[o['id']]!['features']},
      ];
    } else {
      out['legacySubclasses'] = old['subclasses'];
      out['subclasses'] = const [];
    }
    final simultaneous = [for (final s in ((rec['simultaneousManifestations'] as List?) ?? const [])) '$s'.replaceAll('-', '_')];
    if (simultaneous.isNotEmpty) out['autoManifestations'] = simultaneous;
    // Progressão: concessões por nível com as regras e o que a descrição
    // verificada diz quando o campo estruturado está vazio.
    final progression = <Map<String, dynamic>>[];
    for (final g in ((rec['grants'] as List?) ?? const []).whereType<Map>()) {
      final gk = '${g['document']}';
      report.grantsTotal++;
      if (!docs.containsKey(gk)) {
        report.unresolvedRefs.add('${g['sourceRef'] ?? gk}');
        continue;
      }
      report.grantsResolved++;
      final f = _feature(gk, id);
      f['level'] = g['level'] ?? 1;
      // A escolha do eixo (paradoxo, âncora, linguagem...) fica no eixo.
      final axisIds = {for (final a in axes) a['id']};
      final ch = (f['choices'] as List?)?.where((c) => !axisIds.contains((c as Map)['group'])).toList();
      if (ch != null) {
        if (ch.isEmpty) {
          f.remove('choices');
        } else {
          f['choices'] = ch;
        }
      }
      final fromText = proficiencyIncreases('${((_sys(gk)['description'] as Map?) ?? const {})['value'] ?? ''}', '${rec['name']}');
      final grants = (f['grants'] as List?)?.cast<Map<String, dynamic>>() ?? <Map<String, dynamic>>[];
      for (final p in fromText) {
        if (!grants.any((x) => x['type'] == 'rank' && x['target'] == p['target'])) grants.add({...p, 'basis': 'description'});
      }
      if (grants.isNotEmpty) f['grants'] = grants;
      progression.add(f);
    }
    out['progression'] = progression;
    for (final f in ((rec['feats'] as List?) ?? const [])) {
      if (docs.containsKey('$f')) featDef('$f', classId: id);
    }
    out['classFeatIds'] = [for (final f in ((rec['feats'] as List?) ?? const [])) if (docs.containsKey('$f')) idOf('$f')];
    out['featureTables'] = [
      for (final t in ((rec['featureTables'] as List?) ?? const []).whereType<Map>())
        {'source': docs['${t['source']}']?['name'] ?? t['source'], 'rows': t['rows']},
    ];
    return out;
  }

  Map<String, dynamic> _feature(String key, String classId) {
    final r = rulesOf(key, visiting: {key});
    final text = textOf(key);
    final grants = [...r.grants, ...subfeatureRanks(_sys(key), classId, r.grants)];
    return {
      'id': idOf(key),
      'key': key,
      'name': docs[key]!['name'],
      'summary': firstSentence(text),
      'description': text,
      if (grants.isNotEmpty) 'grants': grants,
      if (r.choices.isNotEmpty) 'choices': r.choices,
      if (r.manual.isNotEmpty) 'manual': r.manual,
    };
  }
}

/// "Your proficiency rank(s) for X(, Y and Z) increase(s) to R" de uma
/// descrição de habilidade de classe, na seção da classe [className]
/// (seções separadas por `<hr />` com o nome da classe em negrito).
List<Map<String, dynamic>> proficiencyIncreases(String html, String className) {
  final sections = html.split(RegExp(r'<hr\s*/?>'));
  String? mine;
  for (final s in sections) {
    final head = RegExp(r'^\s*<p>\s*<strong>([^<]+)</strong>').firstMatch(s);
    if (head == null) {
      mine ??= sections.length == 1 ? s : null;
      continue;
    }
    final names = head.group(1)!.split(RegExp(r',\s*|\s+and\s+')).map((x) => x.trim().toLowerCase());
    if (names.contains(className.toLowerCase())) mine = s;
  }
  if (mine == null) return const [];
  final text = mine.replaceAll(RegExp(r'<[^>]+>'), ' ');
  final out = <Map<String, dynamic>>[];
  final re = RegExp(r'proficiency ranks? (?:for|in) ([^.]+?) increases? to (expert|master|legendary)', caseSensitive: false);
  for (final m in re.allMatches(text)) {
    final rank = _rankNames[m.group(2)!.toLowerCase()]!;
    final what = m.group(1)!.toLowerCase();
    void add(String target) => out.add({'type': 'rank', 'target': target, 'rank': rank});
    if (what.contains('perception')) add('perception');
    for (final s in ['fortitude', 'reflex', 'will']) {
      if (what.contains(s)) add(s);
    }
    if (what.contains('class dc')) add('classDC');
    if (what.contains('spell attack') || what.contains('spell dc')) add('spell');
    if (what.contains('unarmored')) add('unarmored');
    if (RegExp(r'\blight\b').hasMatch(what)) add('light');
    if (what.contains('medium armor') || RegExp(r'\bmedium\b').hasMatch(what)) add('medium');
    if (what.contains('heavy')) add('heavy');
    if (what.contains('unarmed')) add('unarmed');
    if (what.contains('simple')) add('simple');
    if (what.contains('martial')) add('martial');
    if (what.contains('advanced')) add('advanced');
  }
  // "Your proficiency rank increases to X with simple and martial guns" fica manual.
  return out;
}

/// Lê e aplica os catálogos irmãos de [system] (no lugar). Devolve o
/// relatório (ou null sem catálogos).
CatalogReport? applyFoundryCatalogs(Map<String, dynamic> system, List<Map<String, dynamic>> files) {
  if (files.isEmpty) return null;
  final cat = FoundryCatalog(files, systemId: '${system['id']}');
  if (cat.ancestryRecords.isEmpty && cat.classRecords.isEmpty && cat.backgroundRecords.isEmpty) return cat.report;
  cat.applyTo(system);
  return cat.report;
}

/// Nomes dos arquivos de catálogo irmãos (na pasta do sistema).
const foundryCatalogFiles = ['_ancestries.json', '_classes.json', '_backgrounds.json'];

/// Atributos válidos (para validação dos slots).
List<String> get paizoAttributes => _attrs;

/// Seletores do Foundry → alvo dos modificadores da ficha (`to`, `skills`).
const _statSelectors = <String, Map<String, Object>>{
  'saving-throw': {'to': ['saves']},
  'fortitude': {'to': ['saves'], 'skills': ['fortitude']},
  'reflex': {'to': ['saves'], 'skills': ['reflex']},
  'will': {'to': ['saves'], 'skills': ['will']},
  'ac': {'to': ['ac']},
  'perception': {'to': ['checks'], 'skills': ['perception']},
  'initiative': {'to': ['initiative']},
  'skill-check': {'to': ['checks'], 'skillsOnly': true, 'exceptSkills': ['perception']},
  'attack': {'to': ['attacks']},
  'attack-roll': {'to': ['attacks']},
  'strike-attack-roll': {'to': ['attacks']},
};

const _skillSlugs = {
  'acrobatics', 'arcana', 'athletics', 'crafting', 'deception', 'diplomacy', 'intimidation', 'medicine', 'nature', //
  'occultism', 'performance', 'religion', 'society', 'stealth', 'survival', 'thievery', 'computers', 'piloting',
};

/// Valor do Foundry → fórmula do app: `level` (do personagem), `rank` (grau
/// da magia) e `itemLevel` (nível do item). Null = não sabemos calcular.
Object? foundryValueFormula(Object? v) {
  if (v is num) return v;
  if (v is! String) return null;
  final n = num.tryParse(v);
  if (n != null) return n;
  final f = v
      .replaceAll('@actor.level', 'level')
      .replaceAll('@spell.level', 'rank')
      .replaceAll('@spell.rank', 'rank')
      .replaceAll('@weapon.level', 'itemLevel')
      .replaceAll('@item.level', 'itemLevel');
  return f.contains('@') || f.contains('{') || f.contains('ternary') ? null : f;
}

/// FlatModifier → concessão `modifier` (testes, CA...), `hp` ou `damageMod`
/// (dano por tipo, em golpes/magias/qualquer dano). Null = fica manual.
List<Map<String, dynamic>>? flatModifierGrant(Map<String, dynamic> r) {
  final value = foundryValueFormula(r['value']);
  if (value == null) return null;
  final type = r['type'] is String && r['type'] != 'untyped' ? '${r['type']}' : null;
  final sel = [for (final x in (r['selector'] is List ? r['selector'] as List : [r['selector'] ?? r['selectors']])) if (x != null) '$x'];
  final itemTraits = (r['_itemTraits'] as List?)?.cast<String>();
  // Dano.
  if (r['damageType'] != null || sel.any((x) => x.endsWith('damage'))) {
    if (r['damageCategory'] != null) return null; // persistente/precisão/splash: mestre aplica
    if (sel.length != 1) return null;
    final on = switch (sel.first) {
      'strike-damage' => 'strike',
      'spell-damage' => 'spell',
      'damage' => 'any',
      _ => null,
    };
    if (on == null) return null;
    return [
      {
        'type': 'damageMod',
        'on': on,
        'value': value,
        'bonusType': ?type,
        'damageType': ?r['damageType'],
        'itemTraits': ?itemTraits,
        if (r['slug'] != null) 'slug': '${r['slug']}',
      },
    ];
  }
  if (itemTraits != null) return null;
  if (sel.length == 1 && sel.first == 'hp') return [{'type': 'hp', 'value': value}];
  final out = <Map<String, dynamic>>[];
  for (final x in sel) {
    final target = _statSelectors[x] ?? (_skillSlugs.contains(x) ? {'to': ['checks'], 'skills': [x]} : null);
    if (target == null) return null; // um seletor desconhecido: a regra toda fica manual
    out.add({'type': 'modifier', ...target, 'amount': value, 'bonusType': ?type});
  }
  return out.isEmpty ? null : out;
}

/// Graus de proficiência que a habilidade de classe dá pelos dados do Foundry
/// (`system.subfeatures.proficiencies`, ex.: Truques com Armas do Ladino:
/// especialista em armas simples, marciais e desarmado). O nome da classe
/// como chave é a CD de classe; `spellcasting` é a magia. Os alvos que as
/// regras já concedem ficam de fora.
List<Map<String, dynamic>> subfeatureRanks(Map<String, dynamic> sys, String classId, List<Map<String, dynamic>> already) {
  final profs = ((sys['subfeatures'] as Map?)?['proficiencies'] as Map?) ?? const {};
  const direct = {'perception', 'fortitude', 'reflex', 'will', 'unarmored', 'light', 'medium', 'heavy', 'unarmed', 'simple', 'martial', 'advanced'};
  final out = <Map<String, dynamic>>[];
  profs.forEach((k, v) {
    final rank = ((v is Map ? v['rank'] : null) as num?)?.toInt();
    if (rank == null || rank < 1) return;
    final target = direct.contains(k) ? '$k' : k == 'spellcasting' ? 'spell' : k == classId ? 'classDC' : null;
    if (target == null) return;
    if (already.any((g) => g['type'] == 'rank' && g['target'] == target && ((g['rank'] as num?) ?? 0) >= rank)) return;
    out.add({'type': 'rank', 'target': target, 'rank': rank, 'basis': 'subfeatures'});
  });
  return out;
}
