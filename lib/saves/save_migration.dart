import 'dart:convert';

import '../core/app_version.dart';
import '../games/game_system.dart';
import '../rules/character.dart';
import '../table/table_map.dart';
import 'save_repository.dart';

/// Atualização de jogos salvos em versões anteriores do app (José, 23/12).
///
/// Cada etapa corre isolada: o que não der para converter fica como estava
/// (ou guardado em `campaign['legacy']`), nunca é apagado. O arquivo antigo
/// é copiado para `saves/backups/` antes (ver [SaveRepository.backup]).
abstract final class SaveMigration {
  /// O jogo foi salvo antes desta versão (ou num formato mais antigo).
  static bool needsUpdate(SaveGame save) =>
      save.saveFormat < SaveGame.saveVersion || save.appVersion == null || compareVersions(save.appVersion!, appVersion) < 0;

  /// Salvo numa versão mais nova que esta (abrir pode perder dados novos).
  static bool isNewer(SaveGame save) => save.appVersion != null && compareVersions(save.appVersion!, appVersion) > 0;

  /// Listas da campanha que guardam objetos.
  static const _objectLists = [
    'characters',
    'maps',
    'customItems',
    'customEnemies',
    'customCreatures',
    'itemLibrary',
    'documents',
    'rollLog',
  ];

  /// Campos com o tipo esperado (valor padrão para o que faltar).
  static Map<String, Object> get _skeleton => {
        'characters': <dynamic>[],
        'maps': <dynamic>[],
        'customItems': <dynamic>[],
        'customEnemies': <dynamic>[],
        'rollLog': <dynamic>[],
        'settings': <String, dynamic>{'distanceUnit': 'm'},
      };

  /// Atualiza [save] no lugar. [system]: o sistema atual do jogo (null se
  /// ele não estiver instalado: a cópia guardada no save fica como está).
  /// Devolve o que não deu para converter (vazio = tudo certo).
  static List<String> migrate(SaveGame save, GameSystem? system) {
    final problems = <String>[];
    final c = save.campaign;
    final legacy = <String, dynamic>{...?(c['legacy'] as Map?)?.cast<String, dynamic>()};

    void step(String name, void Function() run) {
      try {
        run();
      } catch (e) {
        problems.add('$name: $e');
      }
    }

    // 1. Estrutura: campos com tipo errado vão para o legado e recomeçam.
    step('campaign', () {
      _skeleton.forEach((key, empty) {
        final v = c[key];
        if (v == null) {
          c[key] = empty;
        } else if ((empty is List && v is! List) || (empty is Map && v is! Map)) {
          legacy[key] = v;
          c[key] = empty;
        }
      });
    });

    // 2. Listas de objetos: o que não for objeto vai para o legado.
    for (final key in _objectLists) {
      step(key, () {
        final v = c[key];
        if (v is! List) return;
        final bad = v.where((e) => e is! Map).toList();
        if (bad.isEmpty) return;
        legacy['$key.invalid'] = [...?(legacy['$key.invalid'] as List?), ...bad];
        c[key] = v.whereType<Map>().toList();
      });
    }

    // 3. Fichas e mapas: relidos no formato atual. Campos que o formato
    // novo não conhece continuam no objeto.
    Map<String, dynamic> refresh(Map old, Map<String, dynamic> Function(Map<String, dynamic>) convert) {
      final src = _deepCopy(old);
      return {...src, ...convert(_deepCopy(old))};
    }

    for (final (key, convert) in [
      ('characters', (Map<String, dynamic> j) => Character.fromJson(j).toJson()),
      ('maps', (Map<String, dynamic> j) => TableMap.fromJson(j).toJson()),
    ]) {
      final list = (c[key] as List?) ?? const [];
      for (var i = 0; i < list.length; i++) {
        final item = list[i] as Map;
        try {
          list[i] = refresh(item, convert);
        } catch (e) {
          problems.add('$key[${item['name'] ?? item['id'] ?? i}]: $e');
        }
      }
    }

    // 4. Regras: a cópia do sistema no save passa à versão atual; o que só
    // existia na cópia antiga (conteúdo próprio) continua.
    if (system != null && system.id == save.systemId) {
      step('system', () {
        final now = _deepCopy(system.original ?? system.raw);
        final old = save.systemSnapshot;
        for (final e in old.entries) {
          if (!now.containsKey(e.key)) {
            now[e.key] = e.value;
          } else if (now[e.key] is List && e.value is List) {
            now[e.key] = _mergeById(now[e.key] as List, e.value as List);
          }
        }
        save.systemSnapshot = now;
      });
    }

    if (legacy.isNotEmpty) c['legacy'] = legacy;
    save.appVersion = appVersion;
    save.saveFormat = SaveGame.saveVersion;
    return problems;
  }

  /// Lista nova com os itens da antiga que a nova não tem (pelo id).
  static List _mergeById(List now, List old) {
    final ids = {for (final e in now) if (e is Map && e['id'] != null) e['id']};
    if (ids.isEmpty) return now;
    return [
      ...now,
      for (final e in old)
        if (e is Map && e['id'] != null && !ids.contains(e['id'])) e,
    ];
  }

  static Map<String, dynamic> _deepCopy(Map m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;
}
