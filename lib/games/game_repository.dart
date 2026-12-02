import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/platform.dart';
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

  Future<GameCatalog> loadAll({AssetBundle? bundle}) async {
    final systems = <String, GameSystem>{};
    final errors = <GameLoadError>[];

    Future<void> add(String origin, String text, GameSource source,
        {Future<String?> Function(String name)? sibling, String? folder}) async {
      try {
        final decoded = jsonDecode(text);
        if (decoded is! Map<String, dynamic>) {
          throw GameSystemFormatException(origin, 'o JSON deve ser um objeto');
        }
        // Ações (magias, ações básicas...) ficam num arquivo à parte.
        final actionsText = await sibling?.call('_actions.json');
        if (actionsText != null) {
          final actions = jsonDecode(actionsText) as Map<String, dynamic>;
          actions.remove('id');
          decoded.addAll(actions);
        }
        final id = '${decoded['id']}';
        if (folder != null) GameTranslations.userFolders[id] = folder;
        final original = GameTranslations.deepCopy(decoded);
        await GameTranslations.localize(id, 'system', decoded, bundle: bundle);
        await GameTranslations.localize(id, 'actions', decoded, bundle: bundle);
        final system =
            GameSystem.fromJson(decoded, source: source, origin: origin)..original = original;
        systems[system.id] = system;
      } on FormatException catch (e) {
        errors.add(GameLoadError(origin, 'JSON inválido: ${e.message}'));
      } on GameSystemFormatException catch (e) {
        errors.add(GameLoadError(origin, e.message));
      }
    }

    // 1. Sistemas embutidos.
    final assetBundle = bundle ?? rootBundle;
    final manifest = await AssetManifest.loadFromAssetBundle(assetBundle);
    final assets = manifest
        .listAssets()
        .where((a) => a.startsWith('games/') && _isSystemFile(a))
        .toList()
      ..sort();
    for (final asset in assets) {
      final dir = p.posix.dirname(asset);
      await add(asset, await assetBundle.loadString(asset), GameSource.bundled, sibling: (name) async {
        try {
          return await assetBundle.loadString('$dir/$name');
        } catch (_) {
          return null;
        }
      });
    }

    // 2 e 3. Pastas externas.
    final userFolder = await userGamesFolder();
    final folders = <Directory>[
      ?userFolder,
      if (isDesktop)
        Directory(p.join(p.dirname(Platform.resolvedExecutable), 'games')),
    ];
    for (final dir in folders) {
      if (!await dir.exists()) continue;
      final files = await dir
          .list(recursive: true)
          .where((e) => e is File && _isSystemFile(e.path))
          .cast<File>()
          .toList();
      files.sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        try {
          final dir = p.dirname(f.path);
          await add(f.path, await f.readAsString(), GameSource.userFolder, folder: dir, sibling: (name) async {
            final s = File(p.join(dir, name));
            return await s.exists() ? s.readAsString() : null;
          });
        } on FileSystemException catch (e) {
          errors.add(GameLoadError(f.path, e.message));
        }
      }
    }

    final list = systems.values.toList()
      ..sort((a, b) {
        final t = a.type.index.compareTo(b.type.index);
        return t != 0 ? t : a.shortName.compareTo(b.shortName);
      });
    return GameCatalog(list, errors, userFolder?.path);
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
    return name.toLowerCase().endsWith('.json') && !name.startsWith('_');
  }
}
