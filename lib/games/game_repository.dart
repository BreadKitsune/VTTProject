import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/platform.dart';
import 'ancestry_data.dart';
import 'catalog_translation.dart';
import 'foundry_catalog.dart';
import 'game_system.dart';
import 'translations.dart';

class GameLoadError {
  GameLoadError(this.origin, this.message);
  final String origin;
  final String message;
}

class GameCatalog {
  GameCatalog(this.systems, this.errors, this.userFolder);

  final List<GameSystem> systems;
  final List<GameLoadError> errors;

  /// Pasta onde o usuário pode colocar sistemas próprios.
  final String? userFolder;

  GameSystem? byId(String id) => systems.where((s) => s.id == id).firstOrNull;
}

/// Procura sistemas de jogo nas pastas "games":
///
/// 1. `games/` empacotada no app (D&D 5e, PF2e, SF2e);
/// 2. `Documentos/HubAugusto/games/` do usuário (todas as plataformas);
/// 3. `games/` ao lado do executável (só desktop).
///
/// Cada sistema é um arquivo `*.json` (em geral `games/<id>/system.json`).
/// Arquivos cujo nome começa com `_` são ignorados (modelos, rascunhos).
/// Se dois arquivos tiverem o mesmo id, o da pasta do usuário vence, assim
/// é possível sobrescrever um sistema embutido.
class GameRepository {
  static const userFolderName = 'HubAugusto';

  /// Última lista montada, por idioma das traduções: voltar para a tela de
  /// jogos não monta tudo de novo (o botão Recarregar força).
  static GameCatalog? _cached;
  static String? _cachedLang;

  /// Arquivos irmãos do `system.json` que entram na montagem.
  static const _siblingNames = ['_actions.json', ...foundryCatalogFiles];

  /// Lê os arquivos (rápido) e monta os sistemas num isolate: decodificar os
  /// catálogos (dezenas de MB), aplicar as traduções e copiar o original
  /// travavam a interface por alguns segundos ao abrir a lista de jogos.
  Future<GameCatalog> loadAll({AssetBundle? bundle, bool force = false}) async {
    final lang = GameTranslations.language;
    if (!force && bundle == null && _cached != null && _cachedLang == lang) return _cached!;
    final inputs = <_SystemInput>[];
    final errors = <GameLoadError>[];

    // 1. Sistemas embutidos.
    final assetBundle = bundle ?? rootBundle;
    final manifest = await AssetManifest.loadFromAssetBundle(assetBundle);
    final all = manifest.listAssets();
    Future<String?> asset(String path) async {
      try {
        return await assetBundle.loadString(path, cache: false);
      } catch (_) {
        return null;
      }
    }

    for (final a in all.where((a) => a.startsWith('games/') && _isSystemFile(a)).toList()..sort()) {
      final dir = p.posix.dirname(a);
      inputs.add(_SystemInput(
        origin: a,
        text: (await asset(a))!,
        source: GameSource.bundled,
        siblings: {for (final n in _siblingNames) n: ?await asset('$dir/$n')},
        ancestries: [
          for (final f in all.where((x) => x.startsWith('$dir/ancestries/') && x.endsWith('.json')).toList()..sort()) ?await asset(f),
        ],
      ));
    }

    // 2 e 3. Pastas externas.
    final userFolder = await userGamesFolder();
    final folders = <Directory>[
      ?userFolder,
      if (isDesktop) Directory(p.join(p.dirname(Platform.resolvedExecutable), 'games')),
    ];
    for (final dir in folders) {
      if (!await dir.exists()) continue;
      final files = await dir.list(recursive: true).where((e) => e is File && _isSystemFile(e.path)).cast<File>().toList();
      files.sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        try {
          final folder = p.dirname(f.path);
          Future<String?> read(String path) async {
            final s = File(path);
            return await s.exists() ? s.readAsString() : null;
          }

          final ancDir = Directory(p.join(folder, 'ancestries'));
          final ancFiles = await ancDir.exists()
              ? (await ancDir.list().where((e) => e is File && e.path.endsWith('.json')).cast<File>().toList()
                ..sort((a, b) => a.path.compareTo(b.path)))
              : const <File>[];
          inputs.add(_SystemInput(
            origin: f.path,
            text: await f.readAsString(),
            source: GameSource.userFolder,
            folder: folder,
            siblings: {for (final n in _siblingNames) n: ?await read(p.join(folder, n))},
            ancestries: [for (final a in ancFiles) await a.readAsString()],
          ));
        } on FileSystemException catch (e) {
          errors.add(GameLoadError(f.path, e.message));
        }
      }
    }

    // Traduções do idioma escolhido (o id vem do JSON; lido por cima, sem decodificar tudo).
    if (lang != null) {
      for (final i in inputs) {
        final id = _peekId(i.text);
        if (id == null) continue;
        if (i.folder != null) GameTranslations.userFolders[id] = i.folder!;
        final (manual, imported) = await GameTranslations.layerTexts(id, lang, bundle: bundle);
        i
          ..manualTr = manual
          ..importedTr = imported
          ..catalogTr = await CatalogTranslation.memoryText(id, lang, bundle: bundle, userFolder: GameTranslations.userFolders[id]);
      }
    }

    final built = await _buildInIsolate(inputs);
    errors.addAll([for (final (o, m) in built.errors) GameLoadError(o, m)]);
    final systems = <String, GameSystem>{};
    for (final sys in built.systems) {
      final input = inputs.firstWhere((i) => i.origin == sys.origin);
      if (input.folder != null) GameTranslations.userFolders[sys.id] = input.folder!;
      if (lang != null) {
        GameTranslations.seed(sys.id, lang, built.tables[sys.origin]);
        if (built.memories.containsKey(sys.origin)) {
          CatalogTranslation.seed(sys.id, lang, GameTranslations.userFolders[sys.id], built.memories[sys.origin]);
        }
      }
      systems[sys.id] = sys; // pasta do usuário (depois) vence a empacotada
    }

    final list = systems.values.toList()
      ..sort((a, b) {
        final t = a.type.index.compareTo(b.type.index);
        return t != 0 ? t : a.shortName.compareTo(b.shortName);
      });
    final catalog = GameCatalog(list, errors, userFolder?.path);
    if (bundle == null) {
      _cached = catalog;
      _cachedLang = lang;
    }
    return catalog;
  }

  static final _idPattern = RegExp(r'"id"\s*:\s*"([^"]+)"');

  /// Primeiro "id" do JSON (o do sistema vem antes das listas no arquivo).
  static String? _peekId(String text) => _idPattern.firstMatch(text.length > 4096 ? text.substring(0, 4096) : text)?.group(1);

  /// Monta o sistema completo a partir do `system.json` já lido: ações
  /// (`_actions.json`), ancestralidades das planilhas (`ancestries/*.json`)
  /// e os catálogos do compêndio (`_ancestries.json`, `_classes.json`,
  /// `_backgrounds.json`, habilitados pelo `meta.systemId`). O mesmo caminho
  /// vale para o sistema empacotado, a pasta do usuário e o jogador remoto
  /// (que confere a impressão digital contra o mestre).
  static Future<void> composeSystem(Map<String, dynamic> decoded,
      {Future<String?> Function(String name)? sibling,
      Future<List<String>> Function()? ancestryFiles,
      void Function(String message)? onError}) async {
    final actionsText = await sibling?.call('_actions.json');
    if (actionsText != null) {
      final actions = jsonDecode(actionsText) as Map<String, dynamic>;
      actions.remove('id');
      decoded.addAll(actions);
    }
    final ancestries = <Map<String, dynamic>>[];
    for (final t in await ancestryFiles?.call() ?? const <String>[]) {
      try {
        final a = jsonDecode(t);
        if (a is Map<String, dynamic>) ancestries.add(a);
      } on FormatException catch (e) {
        onError?.call('ancestralidade com JSON inválido: ${e.message}');
      }
    }
    if (ancestries.isNotEmpty) mergeAncestryFiles(decoded, ancestries);
    final catalogs = <Map<String, dynamic>>[];
    for (final name in foundryCatalogFiles) {
      final t = await sibling?.call(name);
      if (t == null) continue;
      try {
        final c = jsonDecode(t);
        if (c is Map<String, dynamic>) catalogs.add(c);
      } on FormatException catch (e) {
        onError?.call('$name: JSON inválido: ${e.message}');
      }
    }
    final report = applyFoundryCatalogs(decoded, catalogs);
    for (final e in report?.errors ?? const <String>[]) {
      onError?.call(e);
    }
  }

  /// Cria (se preciso) e devolve a pasta de jogos do usuário.
  Future<Directory?> userGamesFolder() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, userFolderName, 'games'));
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  static bool _isSystemFile(String path) {
    final name = p.basename(path);
    // Traduções ficam em translations/ e não são sistemas.
    if (path.replaceAll('\\', '/').contains('/translations/')) return false;
    // Dados compartilhados entre sistemas (traços, regras de itens).
    if (path.replaceAll('\\', '/').contains('/_shared/')) return false;
    if (isAncestryFile(path)) return false;
    return name.toLowerCase().endsWith('.json') && !name.startsWith('_');
  }
}

/// Arquivos já lidos de um sistema (vai para o isolate).
class _SystemInput {
  _SystemInput({
    required this.origin,
    required this.text,
    required this.source,
    required this.siblings,
    required this.ancestries,
    this.folder,
  });

  final String origin;
  final String text;
  final GameSource source;
  final String? folder;
  final Map<String, String> siblings;
  final List<String> ancestries;
  String? manualTr;
  String? importedTr;
  String? catalogTr;
}

class _BuiltSystems {
  _BuiltSystems(this.systems, this.errors, this.tables, this.memories);
  final List<GameSystem> systems;
  final List<(String, String)> errors;

  /// Por origem: tabela de tradução e memória dos catálogos montadas.
  final Map<String, Map<String, dynamic>?> tables;
  final Map<String, Map<String, String>?> memories;
}

/// Fora de qualquer método: a função enviada ao isolate não pode levar junto
/// o contexto do loadAll (que tem o AssetBundle).
Future<_BuiltSystems> _buildInIsolate(List<_SystemInput> inputs) => Isolate.run(() => _buildSystems(inputs));

/// Monta os sistemas (roda no isolate; só Dart puro).
Future<_BuiltSystems> _buildSystems(List<_SystemInput> inputs) async {
  final systems = <GameSystem>[];
  final errors = <(String, String)>[];
  final tables = <String, Map<String, dynamic>?>{};
  final memories = <String, Map<String, String>?>{};
  for (final i in inputs) {
    try {
      final decoded = jsonDecode(i.text);
      if (decoded is! Map<String, dynamic>) {
        throw GameSystemFormatException(i.origin, 'o JSON deve ser um objeto');
      }
      await GameRepository.composeSystem(decoded,
          sibling: (name) async => i.siblings[name], ancestryFiles: () async => i.ancestries, onError: (m) => errors.add((i.origin, m)));
      final original = GameTranslations.deepCopy(decoded);
      if (i.manualTr != null || i.importedTr != null || i.catalogTr != null) {
        final table = tables[i.origin] = GameTranslations.tableFrom(i.manualTr, i.importedTr);
        final hasCatalogs = CatalogTranslation.sections.any((s) => decoded[s] is List && (decoded[s] as List).isNotEmpty);
        final memory = hasCatalogs ? (memories[i.origin] = CatalogTranslation.memoryFrom(i.catalogTr)) : null;
        GameTranslations.localizeSystemWith(decoded, table, memory);
      }
      systems.add(GameSystem.fromJson(decoded, source: i.source, origin: i.origin)..original = original);
    } on FormatException catch (e) {
      errors.add((i.origin, 'JSON inválido: ${e.message}'));
    } on GameSystemFormatException catch (e) {
      errors.add((i.origin, e.message));
    }
  }
  return _BuiltSystems(systems, errors, tables, memories);
}
