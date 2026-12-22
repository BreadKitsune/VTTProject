import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Perfil deste aparelho: ID secreto (gerado na primeira abertura), nome,
/// cor favorita, foto e as campanhas que já visitou como jogador.
///
/// O ID secreto nunca sai do aparelho: ao entrar numa partida vai só um
/// resumo dele ([token]) para o mestre, que o transforma no ID público
/// ([publicIdOf]) usado como dono das fichas e anotações. Assim o jogador
/// pode trocar de nome e continuar com os dados dele na campanha.
class UserProfile extends ChangeNotifier {
  UserProfile._(this._file, this._prefs);

  static UserProfile? _instance;
  static UserProfile get instance => _instance ??= UserProfile._(null, null)..secret = _newSecret();

  /// O perfil do disco foi carregado (no app sempre; nos testes, só se pedido).
  static bool get loaded => _instance?._file != null;

  /// Resumo para quem não tem perfil carregado (testes): sai do nome.
  static String anonymousToken(String name) => sha256.convert(utf8.encode('anon|${name.trim().toLowerCase()}')).toString();

  /// Arquivo do perfil (testes passam uma pasta temporária).
  final File? _file;
  final SharedPreferences? _prefs;

  late String secret;
  String name = '';
  int color = 0xFFFFD54F;

  /// Foto (PNG pequeno em base64); null = inicial do nome.
  String? avatar;

  /// Já passou pela tela de perfil (a primeira entrada no multiplayer pede).
  bool configured = false;

  /// Campanhas visitadas como jogador, a mais recente primeiro:
  /// `{id, name, system, thumb?, at}`.
  final List<Map<String, dynamic>> visited = [];

  static const _maxVisited = 30;
  static const _prefsBackup = 'userSecretBackup';

  static String _newSecret() {
    final r = Random.secure();
    return List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static bool _validSecret(Object? s) => s is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(s);

  /// Carrega (ou cria) o perfil. Falhas de disco não impedem o app de abrir:
  /// o ID fica também nas preferências, e um arquivo quebrado é guardado à
  /// parte em vez de apagado.
  static Future<UserProfile> load({Directory? folder, SharedPreferences? prefs}) async {
    Directory dir;
    try {
      dir = folder ?? Directory(p.join((await getApplicationSupportDirectory()).path));
    } catch (_) {
      dir = Directory(p.join(Directory.systemTemp.path, 'HubAugusto'));
    }
    SharedPreferences? sp = prefs;
    try {
      sp ??= await SharedPreferences.getInstance();
    } catch (_) {}
    final file = File(p.join(dir.path, 'user.json'));
    final u = UserProfile._(file, sp);
    Map<String, dynamic>? data;
    try {
      if (await file.exists()) data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      try {
        await file.copy('${file.path}.broken');
      } catch (_) {}
    }
    final backup = sp?.getString(_prefsBackup);
    u.secret = _validSecret(data?['secret']) ? data!['secret'] as String : (_validSecret(backup) ? backup! : _newSecret());
    u.name = '${data?['name'] ?? ''}'.trim();
    u.color = (data?['color'] as num?)?.toInt() ?? u.color;
    u.avatar = data?['avatar'] as String?;
    u.configured = data?['configured'] == true;
    for (final v in ((data?['visited'] as List?) ?? const []).whereType<Map>()) {
      u.visited.add(Map<String, dynamic>.from(v));
    }
    _instance = u;
    if (data == null || data['secret'] != u.secret || backup != u.secret) await u.save();
    return u;
  }

  /// Grava (arquivo temporário + troca, para não deixar o perfil pela metade).
  Future<void> save() async {
    try {
      await _prefs?.setString(_prefsBackup, secret);
    } catch (_) {}
    final f = _file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Map<String, dynamic> toJson() => {
        'secret': secret,
        'name': name,
        'color': color,
        'avatar': ?avatar,
        'configured': configured,
        'visited': visited,
      };

  /// Troca nome, cor e foto (e marca o perfil como configurado).
  Future<void> update({String? name, int? color, String? avatar, bool clearAvatar = false}) async {
    if (name != null) this.name = name.trim();
    if (color != null) this.color = color;
    if (clearAvatar) {
      this.avatar = null;
    } else if (avatar != null) {
      this.avatar = avatar;
    }
    if (name != null) configured = true;
    notifyListeners();
    await save();
  }

  /// Guarda a campanha na lista de visitadas (a mais recente primeiro).
  Future<void> visit({required String id, required String name, String? system, String? thumb}) async {
    if (id.isEmpty) return;
    visited.removeWhere((v) => v['id'] == id);
    visited.insert(0, {'id': id, 'name': name, 'system': ?system, 'thumb': ?thumb, 'at': DateTime.now().toIso8601String()});
    if (visited.length > _maxVisited) visited.removeRange(_maxVisited, visited.length);
    notifyListeners();
    await save();
  }

  Future<void> forget(String id) async {
    visited.removeWhere((v) => v['id'] == id);
    notifyListeners();
    await save();
  }

  /// O que vai para o mestre: um resumo do ID secreto (não dá para voltar
  /// ao secreto a partir dele).
  String get token => sha256.convert(utf8.encode('$secret|hubaugusto')).toString();

  /// ID público deste aparelho (o mesmo que o mestre calcula).
  String get publicId => publicIdOf(token);

  /// ID público a partir do resumo recebido. Começa com "p_" para nunca
  /// se confundir com um nome ou com "DM".
  static String publicIdOf(String token) => 'p_${sha256.convert(utf8.encode('pid|$token')).toString().substring(0, 20)}';

  /// ID de quem entrou sem resumo válido (versões antigas, falha): o nome.
  static String legacyIdOf(String name) =>
      'n_${sha256.convert(utf8.encode('name|${name.trim().toLowerCase()}')).toString().substring(0, 20)}';

  static bool validToken(Object? t) => t is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(t);
}

/// Jogadores que já entraram numa campanha (`campaign['players']`):
/// `{id: {name, color, avatar?, firstSeen, lastSeen}}`.
class PlayerDirectory {
  PlayerDirectory._();

  static Map<String, dynamic> of(Map<String, dynamic> campaign) {
    final raw = campaign['players'];
    if (raw is Map<String, dynamic>) return raw;
    final m = <String, dynamic>{if (raw is Map) for (final e in raw.entries) '${e.key}': e.value};
    campaign['players'] = m;
    return m;
  }

  static Map? _entry(Map<String, dynamic> campaign, String id) {
    final e = campaign['players'];
    return e is Map ? e[id] as Map? : null;
  }

  /// Nome para mostrar: o do perfil; donos antigos (nomes) ficam como estão.
  static String nameOf(Map<String, dynamic> campaign, String id) {
    if (id == 'DM') return id;
    final n = '${_entry(campaign, id)?['name'] ?? ''}'.trim();
    if (n.isNotEmpty) return n;
    return isId(id) ? '?' : id;
  }

  static int? colorOf(Map<String, dynamic> campaign, String id) => (_entry(campaign, id)?['color'] as num?)?.toInt();

  static String? avatarOf(Map<String, dynamic> campaign, String id) => _entry(campaign, id)?['avatar'] as String?;

  static bool isId(String s) => s.startsWith('p_') || s.startsWith('n_');

  /// Mestre: registra quem entrou. Na primeira vez de um ID, os dados que
  /// eram do nome dele (saves de antes do ID) passam para o ID, se esse nome
  /// ainda não for de outro jogador. Devolve o nome antigo migrado, se houve.
  static String? register(Map<String, dynamic> campaign, String id, Map<String, dynamic> profile,
      {required bool Function(String legacy) ownsLegacy, required void Function(String legacy) migrate}) {
    final players = of(campaign);
    final name = '${profile['name'] ?? ''}'.trim();
    final now = DateTime.now().toIso8601String();
    final known = players[id] is Map;
    String? migrated;
    if (!known && name.isNotEmpty) {
      final taken = players.values.whereType<Map>().any((v) => '${v['legacy'] ?? ''}'.toLowerCase() == name.toLowerCase());
      if (!taken && ownsLegacy(name)) {
        migrate(name);
        migrated = name;
      }
    }
    final old = known ? Map<String, dynamic>.from(players[id] as Map) : <String, dynamic>{'firstSeen': now};
    players[id] = {
      ...old,
      'name': name.isEmpty ? (old['name'] ?? '?') : name,
      if (profile['color'] is num) 'color': (profile['color'] as num).toInt(),
      'lastSeen': now,
      'legacy': ?migrated,
    }..removeWhere((k, v) => k == 'avatar');
    final av = profile['avatar'];
    // Foto pequena (até ~60 KB em base64); maior é descartada.
    if (av is String && av.isNotEmpty && av.length <= 60000) players[id]['avatar'] = av;
    return migrated;
  }
}

/// Nomes da campanha aberta, para telas que só conhecem o dono (ID) de uma
/// ficha. A mesa preenche ao abrir e limpa ao sair.
class PlayerNames {
  PlayerNames._();

  /// Campanha aberta (lida na hora: o jogador recebe a campanha nova a cada envio).
  static Map<String, dynamic>? Function()? source;
  static Map<String, dynamic>? get campaign => source?.call();

  /// IDs de quem está conectado agora (o mestre conta sempre).
  static final ValueNotifier<Set<String>> online = ValueNotifier(const {});

  /// Há partida multiplayer aberta (fora dela ninguém aparece offline).
  static bool multiplayer = false;

  static String of(String owner) {
    final c = campaign;
    return c == null ? owner : PlayerDirectory.nameOf(c, owner);
  }

  static int? colorOf(String owner) {
    final c = campaign;
    return c == null ? null : PlayerDirectory.colorOf(c, owner);
  }

  /// Mesa fechada: ninguém mais na lista.
  static void clear() {
    source = null;
    multiplayer = false;
    online.value = const {};
  }

  static bool isOnline(String owner) => owner == 'DM' || !multiplayer || online.value.contains(owner);
}
