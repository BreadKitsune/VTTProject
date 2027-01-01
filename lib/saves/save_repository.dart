import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_version.dart' as app;
import '../games/game_system.dart';

/// Um jogo salvo. Guarda uma cópia do JSON do sistema ([systemSnapshot])
/// para que itens, inimigos e regras personalizados fiquem presos àquela
/// campanha, mesmo que o sistema original mude ou seja apagado.
class SaveGame {
  SaveGame({
    required this.id,
    required this.campaignName,
    required this.systemId,
    required this.systemSnapshot,
    required this.createdAt,
    required this.updatedAt,
    Map<String, dynamic>? campaign,
    this.thumbnail,
    this.lastOpenedAt,
    this.appVersion = app.appVersion,
    this.saveFormat = saveVersion,
  }) : campaign = campaign ?? _emptyCampaign();

  /// Formato do arquivo. 2 (1.12.5.4): guarda a versão do app que salvou;
  /// jogos de formato anterior passam pela [SaveMigration] ao abrir.
  static const saveVersion = 2;

  /// Versão do app que salvou por último (null: anterior à 1.12.5.4).
  String? appVersion;

  /// Formato em que o arquivo foi lido.
  int saveFormat;

  final String id;
  String campaignName;
  final String systemId;
  Map<String, dynamic> systemSnapshot;
  final DateTime createdAt;
  DateTime updatedAt;

  /// Imagem da campanha (arquivo em `saves/thumbs/`); null = ícone do jogo.
  String? thumbnail;

  /// Última vez que o mestre abriu a mesa.
  DateTime? lastOpenedAt;

  /// Jogadores (IDs) que já entraram nesta campanha. Saves antigos, sem a
  /// lista, contam os donos das fichas.
  int get knownPlayers {
    final p = campaign['players'];
    if (p is Map && p.isNotEmpty) return p.length;
    return {
      for (final c in ((campaign['characters'] as List?) ?? const []).whereType<Map>())
        if ('${c['owner'] ?? 'DM'}' != 'DM') '${c['owner']}',
    }.length;
  }

  /// Estado da campanha: personagens, mapas, itens e inimigos
  /// personalizados, log de rolagens etc.
  Map<String, dynamic> campaign;

  static Map<String, dynamic> _emptyCampaign() => {
        'characters': <dynamic>[],
        'maps': <dynamic>[],
        'customItems': <dynamic>[],
        'customEnemies': <dynamic>[],
        'rollLog': <dynamic>[],
        'settings': {'distanceUnit': 'm'},
      };

  factory SaveGame.create(GameSystem system, String campaignName) {
    final now = DateTime.now();
    return SaveGame(
      id: '${now.millisecondsSinceEpoch}_${Random().nextInt(1 << 20).toRadixString(36)}',
      campaignName: campaignName,
      systemId: system.id,
      systemSnapshot: jsonDecode(jsonEncode(system.original ?? system.raw)) as Map<String, dynamic>,
      createdAt: now,
      updatedAt: now,
    );
  }

  factory SaveGame.fromJson(Map<String, dynamic> json) => SaveGame(
        id: json['id'] as String,
        campaignName: json['campaignName'] as String,
        systemId: json['systemId'] as String,
        systemSnapshot: Map<String, dynamic>.from(json['systemSnapshot'] as Map),
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        campaign: Map<String, dynamic>.from((json['campaign'] as Map?) ?? {}),
        thumbnail: json['thumbnail'] as String?,
        lastOpenedAt: DateTime.tryParse('${json['lastOpenedAt'] ?? ''}'),
        appVersion: json['appVersion'] as String?,
        saveFormat: (json['saveVersion'] as num?)?.toInt() ?? 1,
      );

  Map<String, dynamic> toJson() => {
        'saveVersion': saveFormat,
        if (appVersion != null) 'appVersion': appVersion,
        'id': id,
        'campaignName': campaignName,
        'systemId': systemId,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (thumbnail != null) 'thumbnail': thumbnail,
        if (lastOpenedAt != null) 'lastOpenedAt': lastOpenedAt!.toIso8601String(),
        'systemSnapshot': systemSnapshot,
        // Chat e rolagens são da sessão (arquivo temporário), não do save.
        'campaign': {
          for (final e in campaign.entries)
            if (e.key != 'chat') e.key: e.key == 'rollLog' ? const <dynamic>[] : e.value,
        },
      };

  GameSystem snapshotSystem() => GameSystem.fromJson(systemSnapshot,
      source: GameSource.userFolder, origin: 'save:$id');
}

/// Lê e grava jogos salvos em `Documentos/HubAugusto/saves/<id>.json`.
class SaveRepository {
  // ignore: prefer_initializing_formals
  SaveRepository({Directory? folder}) : _folder = folder;

  Directory? _folder;

  Future<Directory> folder() async {
    if (_folder != null) return _folder!;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'HubAugusto', 'saves'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return _folder = dir;
  }

  /// Lê e decodifica os saves num isolate (cada um guarda o sistema inteiro,
  /// alguns MB): a lista abre sem travar a tela.
  Future<List<SaveGame>> list() async => _listIn((await folder()).path);

  /// Grava de forma segura: escreve num .tmp e depois renomeia,
  /// para não corromper o save se o app fechar no meio.
  Future<void> save(SaveGame game) async {
    game.updatedAt = DateTime.now();
    final dir = await folder();
    final target = File(p.join(dir.path, '${game.id}.json'));
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(game.toJson()),
        flush: true);
    if (await target.exists()) await target.delete();
    await tmp.rename(target.path);
  }

  /// Cópia do arquivo como está no disco, antes de atualizar o jogo
  /// (`saves/backups/<id>_<versão>.json`). Devolve o caminho (null se o
  /// jogo ainda não tinha arquivo).
  Future<String?> backup(SaveGame game) async {
    final dir = await folder();
    final f = File(p.join(dir.path, '${game.id}.json'));
    if (!await f.exists()) return null;
    final out = Directory(p.join(dir.path, 'backups'));
    if (!await out.exists()) await out.create(recursive: true);
    final tag = (game.appVersion ?? 'antiga').replaceAll(RegExp(r'[^\w.]'), '_');
    final target = p.join(out.path, '${game.id}_$tag.json');
    await f.copy(target);
    return target;
  }

  Future<void> delete(SaveGame game) async {
    final dir = await folder();
    final f = File(p.join(dir.path, '${game.id}.json'));
    if (await f.exists()) await f.delete();
    final t = await thumbFile(game);
    if (t != null && await t.exists()) await t.delete();
  }

  /// Arquivo da imagem da campanha (null = sem imagem própria).
  Future<File?> thumbFile(SaveGame game) async {
    final name = game.thumbnail;
    if (name == null || name.isEmpty) return null;
    return File(p.join((await folder()).path, 'thumbs', p.basename(name)));
  }

  /// Guarda a imagem da campanha (PNG já reduzido) e marca no save.
  Future<void> setThumbnail(SaveGame game, List<int>? png) async {
    final old = await thumbFile(game);
    if (old != null && await old.exists()) await old.delete();
    if (png == null) {
      game.thumbnail = null;
      return;
    }
    final dir = Directory(p.join((await folder()).path, 'thumbs'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final name = '${game.id}_${DateTime.now().millisecondsSinceEpoch}.png';
    await File(p.join(dir.path, name)).writeAsBytes(png, flush: true);
    game.thumbnail = name;
  }
}

Future<List<SaveGame>> _listIn(String path) => Isolate.run(() {
      final saves = <SaveGame>[];
      for (final e in Directory(path).listSync()) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          saves.add(SaveGame.fromJson(jsonDecode(e.readAsStringSync()) as Map<String, dynamic>));
        } catch (_) {
          // Save corrompido: ignorado na lista (o arquivo continua no disco).
        }
      }
      saves.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return saves;
    });

/// Salva o jogo automaticamente a cada [interval] (padrão: 5 minutos).
class Autosave {
  Autosave(this.onSave, {this.interval = const Duration(minutes: 5)});

  final Future<void> Function() onSave;
  final Duration interval;
  Timer? _timer;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => onSave());
  }

  void stop() => _timer?.cancel();
}
