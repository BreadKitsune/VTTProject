import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/platform.dart';
import 'game_system.dart';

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

    void add(String origin, String text, GameSource source) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is! Map<String, dynamic>) {
          throw GameSystemFormatException(origin, 'o JSON deve ser um objeto');
        }
        final system =
            GameSystem.fromJson(decoded, source: source, origin: origin);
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
      add(asset, await assetBundle.loadString(asset), GameSource.bundled);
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
          add(f.path, await f.readAsString(), GameSource.userFolder);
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
    return name.toLowerCase().endsWith('.json') && !name.startsWith('_');
  }
}
