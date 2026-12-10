import 'foundry_catalog.dart' show feetToGameMeters;

/// Catálogos consolidados do PF2e (`ancestralidades_PF2e.json`,
/// `todas_as_classes_PF2e.json`, `antecedentes_PF2e.json`): chaves em
/// português, documentos do Foundry por UUID em `documentos[uuid].dadosFoundry`.
///
/// Converte para o formato que o [FoundryCatalog] já entende (o mesmo dos
/// catálogos do SF2e): documentos por `pacote:idFoundry`, índice UUID →
/// chave e registros de ancestralidade, classe e antecedente. Os arquivos
/// originais ficam intactos na pasta do sistema (proveniência verificável);
/// a conversão acontece na carga.
bool isConsolidatedCatalog(Map<String, dynamic> f) => f['versaoFormatoConsolidado'] != null && f['documentos'] is Map;

/// Chave estável de um documento consolidado.
String consolidatedKey(Map doc) => '${doc['pacote']}:${doc['idFoundry']}';

List<List<String>> _slots(Object? m) {
  if (m is! Map) return const [];
  final keys = m.keys.map((k) => '$k').toList()..sort();
  return [
    for (final k in keys)
      if (((m[k] as Map?)?['value'] as List?)?.isNotEmpty ?? false) [for (final a in (m[k] as Map)['value'] as List) '$a'],
  ];
}

List<int> _levels(Object? v) => [for (final l in (((v as Map?)?['value'] as List?) ?? const [])) (l as num).toInt()];

/// Converte um arquivo consolidado em um catálogo no formato comum.
/// [systemId] vai em `meta.systemId` (o carregador recusa catálogo de
/// outro sistema).
Map<String, dynamic> normalizeConsolidated(Map<String, dynamic> f, {String systemId = 'pf2e'}) {
  final raw = (f['documentos'] as Map).cast<String, dynamic>();
  final documents = <String, Map<String, dynamic>>{};
  final refIndex = <String, String>{};
  raw.forEach((uuid, v) {
    if (v is! Map) return;
    final d = (v['dadosFoundry'] as Map?) ?? const {};
    final key = consolidatedKey(v);
    refIndex[uuid] = key;
    documents[key] = {
      'path': v['caminhoRepositorio'] ?? v['arquivoFonte'],
      'uuid': uuid,
      'name': d['name'] ?? v['nomeOriginal'],
      'type': d['type'],
      'system': d['system'] ?? const {},
      if (d['text'] is Map) 'text': d['text'],
    };
  });
  String? keyOf(Object? uuid) => uuid == null ? null : refIndex['$uuid'];
  Map<String, dynamic> sys(String? key) => Map<String, dynamic>.from((documents[key]?['system'] as Map?) ?? const {});
  String source(Map<String, dynamic> s) => '${(s['publication'] as Map?)?['title'] ?? ''}';

  // Concessões por nível (`system.items` do Foundry).
  List<Map<String, dynamic>> itemGrants(Map<String, dynamic> s) {
    final items = (s['items'] as Map?) ?? const {};
    final out = <Map<String, dynamic>>[];
    items.forEach((k, it) {
      if (it is! Map) return;
      final key = keyOf(it['uuid']);
      out.add({'level': (it['level'] as num?)?.toInt() ?? 1, 'document': key ?? '${it['uuid']}', 'sourceRef': it['uuid'], 'name': it['name']});
    });
    out.sort((a, b) => (a['level'] as int).compareTo(b['level'] as int));
    return out;
  }

  final out = <String, dynamic>{
    'meta': {
      'schemaVersion': 1,
      'systemId': systemId,
      'catalog': f['tipoCatalogo'] ?? (f['classes'] != null ? 'classes' : 'catalog'),
      'format': 'consolidado ${f['versaoFormatoConsolidado']}',
      'source': f['fonte'],
      'licenses': (f['licencas'] as Map?)?.keys.toList(),
    },
    'documents': documents,
    'referenceIndex': refIndex,
    // Rótulos originais em inglês das chaves PF2E.* (prompts, opções).
    'localizations': {
      for (final e in ((f['localizacoesOriginaisEn'] as Map?) ?? const {}).entries)
        if (e.value is Map && (e.value as Map)['textoOriginal'] != null) '${e.key}': '${(e.value as Map)['textoOriginal']}',
    },
  };

  // ---- ancestralidades
  final anc = f['ancestralidades'];
  if (anc is Map) {
    final records = <Map<String, dynamic>>[];
    final groups = <String, List<String>>{};
    anc.forEach((slug, a) {
      if (a is! Map) return;
      final key = keyOf(a['uuidDocumento']);
      if (key == null) return;
      final s = sys(key);
      final feats = [for (final u in ((a['talentosAncestrais'] as List?) ?? const [])) ?keyOf(u)];
      groups['$slug'] = feats;
      records.add({
        'id': '$slug',
        'name': documents[key]!['name'],
        'document': key,
        'source': source(s),
        'rarity': a['raridade'] ?? (s['traits'] as Map?)?['rarity'] ?? 'common',
        'grants': itemGrants(s),
        'fields': {'hp': s['hp'], 'speed': feetToGameMeters((s['speed'] as num?) ?? 25)},
        'speedFeet': s['speed'],
        'boostSlots': _slots(s['boosts']),
        'flawSlots': _slots(s['flaws']),
        'size': s['size'],
        'creatureTraits': [for (final t in (((s['traits'] as Map?)?['value'] as List?) ?? const [])) '$t'],
        'languages': s['languages'] ?? const {},
        'additionalLanguages': s['additionalLanguages'] ?? const {},
        'vision': s['vision'] ?? 'normal',
        'heritages': [for (final u in ((a['herancas'] as List?) ?? const [])) ?keyOf(u)],
        'feats': feats,
      });
    });
    out['ancestries'] = records;
    out['ancestryFeatGroups'] = groups;
    final versatile = <String>[];
    ((f['herancasVersateis'] as Map?) ?? const {}).forEach((slug, v) {
      final key = keyOf((v as Map)['uuidDocumento']);
      if (key == null) return;
      versatile.add(key);
      groups['$slug'] = [for (final u in ((v['talentosVinculados'] as List?) ?? const [])) ?keyOf(u)];
    });
    out['versatileHeritages'] = versatile;
    out['creation'] = {
      'alternateBoosts': {
        'replace': ['boostSlots', 'flawSlots'],
        'pickDistinct': 2
      },
      'heritagePicks': 1,
      'ancestryFeatLevels': [1, 5, 9, 13, 17],
    };
  }

  // ---- antecedentes
  final bgs = f['antecedentes'];
  if (bgs is Map) {
    final records = <Map<String, dynamic>>[];
    bgs.forEach((slug, b) {
      if (b is! Map) return;
      final key = keyOf(b['uuidDocumento']);
      if (key == null) return;
      final s = sys(key);
      final trained = (s['trainedSkills'] as Map?) ?? const {};
      records.add({
        'id': '$slug',
        'name': documents[key]!['name'],
        'document': key,
        'source': source(s),
        'rarity': b['raridade'] ?? (s['traits'] as Map?)?['rarity'] ?? 'common',
        'grants': itemGrants(s),
        'boostSlots': _slots(s['boosts']),
        'trainedSkills': {
          'value': [for (final x in ((trained['value'] as List?) ?? const [])) '$x'],
          'lore': [for (final x in ((trained['lore'] as List?) ?? const [])) '$x'],
          if ('${trained['custom'] ?? ''}'.isNotEmpty) 'custom': trained['custom'],
        },
        'choices': const [],
      });
    });
    out['backgrounds'] = records;
    out['creation'] = {
      'pick': 1,
      'skillOverlapAtLevel1': 'Se a classe conceder treinamento em perícia já treinada pelo antecedente, escolher outra perícia elegível.',
    };
  }

  // ---- classes
  final classes = f['classes'];
  if (classes is Map) {
    final records = <Map<String, dynamic>>[];
    classes.forEach((slug, c) {
      if (c is! Map) return;
      final cls = (c['classe'] as Map?) ?? const {};
      final key = keyOf(cls['uuidDocumento']);
      if (key == null) return;
      final s = sys(key);
      final grants = itemGrants(s);
      final grantKeys = {for (final g in grants) g['document']};
      // Eixos de escolha: ChoiceSet das habilidades concedidas pela própria
      // classe com opções catalogadas (campo de pesquisa, doutrina, musa...).
      final axes = <Map<String, dynamic>>[];
      for (final e in ((c['escolhasFoundry'] as List?) ?? const []).whereType<Map>()) {
        final feature = keyOf(e['uuidDocumento']);
        if (feature == null || !grantKeys.contains(feature)) continue;
        final rule = (e['regraOriginal'] as Map?) ?? const {};
        final options = [for (final u in ((e['opcoesCandidatas'] as List?) ?? const [])) ?keyOf(u)];
        if (options.isEmpty) continue;
        final level = grants.firstWhere((g) => g['document'] == feature)['level'] as int;
        axes.add({'id': '${rule['flag'] ?? 'choice'}', 'feature': feature, 'level': level, 'pick': 1, 'options': options});
      }
      final tables = <Map<String, dynamic>>[];
      for (final t in ((((c['diario'] as Map?) ?? const {})['tabelas'] as List?) ?? const []).whereType<Map>()) {
        tables.add({
          'source': (c['diario'] as Map)['paginaDaClasse'] == null ? null : keyOf((c['diario'] as Map)['paginaDaClasse']),
          'title': t['secaoOriginal'],
          'kind': t['tipo'],
          'rows': [
            for (final row in ((t['linhas'] as List?) ?? const []).whereType<List>()) [for (final cell in row) cell is Map ? '${cell['valorOriginal'] ?? ''}' : '$cell'],
          ],
        });
      }
      final magic = (c['magias'] as Map?) ?? const {};
      records.add({
        'id': '$slug',
        'name': documents[key]!['name'],
        'namePt': cls['nomePtBr'],
        'document': key,
        'source': source(s),
        'rarity': cls['raridade'] ?? 'common',
        'grants': grants,
        'fields': {'hp': s['hp']},
        'keyAttributes': [for (final a in (((s['keyAbility'] as Map?)?['value'] as List?) ?? const [])) '$a'],
        'subclassChoices': axes,
        'trainedSkills': s['trainedSkills'] ?? const {},
        'featLevels': {
          for (final k in const ['ancestryFeatLevels', 'classFeatLevels', 'generalFeatLevels', 'skillFeatLevels', 'skillIncreaseLevels']) k: _levels(s[k]),
        },
        'feats': [for (final t in ((c['talentosDeClasse'] as List?) ?? const []).whereType<Map>()) ?keyOf(t['uuidDocumento'])],
        'featureTables': tables,
        if ((magic['tabelasDeEspacos'] as List?)?.isNotEmpty ?? false) 'spellSlotTables': magic['tabelasDeEspacos'],
      });
    });
    out['classes'] = records;
    out['creation'] = {
      'baseModifiers': 0,
      'stages': ['ancestry', 'background', 'classKey', 'fourFree'],
      'finalFreeDistinct': 4,
      'levelOneMax': 4,
      'laterBoostLevels': [5, 10, 15, 20],
      'partialThreshold': 4,
    };
  }
  return out;
}
