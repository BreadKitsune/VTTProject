import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'net_session.dart' show fingerprint;

/// Arquivos temporários do jogador no multiplayer:
///
/// - `names.json`: os últimos 5 nomes usados para entrar.
/// - `cache/<campanha>/`: arquivos do mestre (imagens, músicas) com o
///   SHA-256 no nome, e `parts.json` com as partes da campanha (itens
///   customizados, mapas, fichas...). Na próxima conexão o mestre só manda
///   o que mudou. Ficam as 5 campanhas mais recentes.
class ClientCache {
  static const maxNames = 5;
  static const maxCampaigns = 5;

  /// Pasta raiz (trocável nos testes).
  static Directory? rootOverride;

  static Future<Directory> root() async {
    if (rootOverride != null) return rootOverride!;
    Directory tmp;
    try {
      tmp = await getTemporaryDirectory();
    } catch (_) {
      tmp = Directory.systemTemp; // testes / plataformas sem path_provider
    }
    return Directory(p.join(tmp.path, 'HubAugusto'));
  }

  static String _safe(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  // ------------------------------------------------------------ nomes

  static Future<List<String>> recentNames() async {
    try {
      final f = File(p.join((await root()).path, 'names.json'));
      if (!f.existsSync()) return const [];
      return (jsonDecode(await f.readAsString()) as List).map((x) => '$x').where((x) => x.trim().isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Põe o nome no topo da lista (sem repetir; no máximo 5).
  static Future<void> rememberName(String name) async {
    final n = name.trim();
    if (n.isEmpty) return;
    try {
      final list = [n, ...(await recentNames()).where((x) => x.toLowerCase() != n.toLowerCase())].take(maxNames).toList();
      final dir = await root();
      await dir.create(recursive: true);
      await File(p.join(dir.path, 'names.json')).writeAsString(jsonEncode(list));
    } catch (_) {}
  }

  // ------------------------------------------------------------ campanhas

  static Future<File> _recentFile() async => File(p.join((await root()).path, 'cache', 'recent.json'));

  static Future<List<String>> _recent() async {
    try {
      final f = await _recentFile();
      if (!f.existsSync()) return [];
      return (jsonDecode(await f.readAsString()) as List).map((x) => '$x').toList();
    } catch (_) {
      return [];
    }
  }

  /// Pasta da campanha (vira a mais recente; as antigas além de 5 saem).
  static Future<Directory> campaignDir(String campaignId) async {
    final id = _safe(campaignId);
    final base = Directory(p.join((await root()).path, 'cache'));
    final dir = Directory(p.join(base.path, id));
    await dir.create(recursive: true);
    try {
      final recent = [id, ...(await _recent()).where((x) => x != id)];
      for (final old in recent.skip(maxCampaigns)) {
        final d = Directory(p.join(base.path, old));
        if (d.existsSync()) await d.delete(recursive: true);
      }
      await (await _recentFile()).writeAsString(jsonEncode(recent.take(maxCampaigns).toList()));
    } catch (_) {}
    return dir;
  }

  static Future<Map<String, String>> loadParts(String campaignId) async {
    try {
      final f = File(p.join((await root()).path, 'cache', _safe(campaignId), 'parts.json'));
      if (!f.existsSync()) return const {};
      return (jsonDecode(await f.readAsString()) as Map).map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {
      return const {};
    }
  }

  static Future<void> saveParts(String campaignId, Map<String, String> parts) async {
    if (campaignId.isEmpty) return;
    try {
      final dir = Directory(p.join((await root()).path, 'cache', _safe(campaignId)));
      await dir.create(recursive: true);
      final tmp = File(p.join(dir.path, 'parts.json.tmp'));
      await tmp.writeAsString(jsonEncode(parts));
      await tmp.rename(p.join(dir.path, 'parts.json'));
    } catch (_) {}
  }

  // ------------------------------------------------------------ fichas

  /// Fichas que o jogador já usou: `{id, name, campaign, campaignName, json}`.
  static Future<List<Map<String, dynamic>>> sheets() async {
    try {
      final f = File(p.join((await root()).path, 'sheets.json'));
      if (!f.existsSync()) return const [];
      return (jsonDecode(await f.readAsString()) as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Guarda (ou atualiza) as fichas do jogador; ficam as 20 mais recentes.
  static Future<void> rememberSheets(String campaignId, String campaignName, List<Map<String, dynamic>> characters) async {
    if (characters.isEmpty) return;
    try {
      final ids = characters.map((c) => '${c['id']}').toSet();
      final list = [
        for (final c in characters)
          {'id': c['id'], 'name': c['name'], 'campaign': campaignId, 'campaignName': campaignName, 'json': c},
        ...(await sheets()).where((x) => !ids.contains('${x['id']}')),
      ].take(20).toList();
      final dir = await root();
      await dir.create(recursive: true);
      await File(p.join(dir.path, 'sheets.json')).writeAsString(jsonEncode(list));
    } catch (_) {}
  }

  /// Impressões digitais das partes guardadas, por campanha (vai no "hello").
  static Future<Map<String, Map<String, String>>> knownParts() async {
    final out = <String, Map<String, String>>{};
    for (final id in await _recent()) {
      final parts = await loadParts(id);
      if (parts.isEmpty) continue;
      out[id] = {for (final e in parts.entries) e.key: fingerprint(e.value)};
    }
    return out;
  }
}
