/// Verificação dos sistemas na abertura (José, 28/12).
///
/// O app traz `games/_shared/games_manifest.json` (tamanho e sha256 de cada
/// arquivo de sistema; gerado por tool/make_games_manifest.dart). Na
/// abertura, cada grupo (pf2e, sf2e, _shared e cada mod) tem um resumo em
/// `<suporte do app>/verify/<grupo>.json` com tamanho, data e hash de cada
/// arquivo. Se tamanho e data batem com o resumo, o arquivo não é relido;
/// só o que mudou é conferido de novo. Arquivo do app que não bate com o
/// manifesto vira um problema (o app pergunta se repara pelo GitHub). Mod
/// que mudou só tem o resumo atualizado.
///
/// O resumo também guarda a impressão do sistema montado, para o
/// multiplayer comparar com a do mestre sem remontar tudo a cada conexão.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_version.dart';
import 'platform.dart';

const gamesManifestAsset = 'games/_shared/games_manifest.json';

/// Arquivo do app que não confere com o manifesto.
class IntegrityProblem {
  const IntegrityProblem(this.path, this.kind);
  final String path;

  /// 'missing' (sumiu) ou 'changed' (conteúdo diferente).
  final String kind;
}

class IntegrityReport {
  const IntegrityReport({this.problems = const [], this.checked = 0, this.rehashed = 0, this.modsUpdated = const [], this.canRepair = false});
  final List<IntegrityProblem> problems;
  final int checked;

  /// Quantos arquivos precisaram ser relidos (o resto bateu com o resumo).
  final int rehashed;
  final List<String> modsUpdated;

  /// Dá para baixar os arquivos do GitHub (desktop; no celular vêm no pacote).
  final bool canRepair;
  bool get ok => problems.isEmpty;
}

/// Um arquivo a conferir: caminho lógico, arquivo no disco e o que o
/// resumo anterior dizia.
typedef _Job = ({String key, String file, int size, int mtime, String? sha});
typedef _Seen = ({String key, bool exists, int size, int mtime, String? sha});

/// Lê só o que mudou desde o último resumo (roda num isolate).
List<_Seen> _scan(List<_Job> jobs) => [
      for (final j in jobs) _scanOne(j),
    ];

_Seen _scanOne(_Job j) {
  final f = File(j.file);
  if (!f.existsSync()) return (key: j.key, exists: false, size: 0, mtime: 0, sha: null);
  final st = f.statSync();
  final mtime = st.modified.millisecondsSinceEpoch;
  if (j.sha != null && st.size == j.size && mtime == j.mtime) return (key: j.key, exists: true, size: st.size, mtime: mtime, sha: j.sha);
  return (key: j.key, exists: true, size: st.size, mtime: mtime, sha: sha256.convert(f.readAsBytesSync()).toString());
}

class Integrity {
  static IntegrityReport? last;
  static Directory? _dir;
  static final Map<String, Map<String, dynamic>> _records = {};

  /// Pasta dos arquivos do app no disco (Windows e Linux); null = pacote
  /// fechado (Android, iOS, macOS), conferido uma vez por versão.
  static Directory? bundleDir() {
    if (!isDesktop || Platform.isMacOS) return null;
    final d = Directory(p.join(p.dirname(Platform.resolvedExecutable), 'data', 'flutter_assets'));
    return d.existsSync() ? d : null;
  }

  static String groupOf(String key) {
    final parts = key.split('/');
    return parts.length > 2 ? parts[1] : '_shared';
  }

  static _Job _job(String key, String file, Map known) {
    final k = known[key] as Map?;
    return (
      key: key,
      file: file,
      size: (k?['size'] as num?)?.toInt() ?? -1,
      mtime: (k?['mtime'] as num?)?.toInt() ?? -1,
      sha: k?['sha256'] as String?,
    );
  }

  static Future<Directory> _verifyDir() async {
    if (_dir != null) return _dir!;
    final d = Directory(p.join((await getApplicationSupportDirectory()).path, 'verify'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return _dir = d;
  }

  static Map<String, dynamic> _record(String group) => _records.putIfAbsent(group, () {
        try {
          final f = File(p.join(_dir!.path, '$group.json'));
          if (f.existsSync()) {
            final r = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
            if (r['appVersion'] == appVersion) return r;
          }
        } catch (_) {}
        return {'appVersion': appVersion, 'group': group, 'files': <String, dynamic>{}};
      });

  static void _saveRecord(String group) {
    final r = _record(group);
    final files = (r['files'] as Map).entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    // Resumo do grupo: um hash de todos os hashes (o que o multiplayer compara).
    r['digest'] = sha256.convert(utf8.encode([for (final e in files) '${e.key}:${(e.value as Map)['sha256']}'].join('\n'))).toString();
    try {
      File(p.join(_dir!.path, '$group.json')).writeAsStringSync(jsonEncode(r));
    } catch (_) {}
  }

  /// Confere tudo. [onProgress]: fração (0 a 1) e o grupo da vez.
  static Future<IntegrityReport> run({List<Directory> modFolders = const [], void Function(double, String)? onProgress}) async {
    final Map files;
    try {
      files = (jsonDecode(await rootBundle.loadString(gamesManifestAsset)) as Map)['files'] as Map;
    } catch (_) {
      return last = const IntegrityReport(); // sem manifesto (build de teste): segue
    }
    await _verifyDir();
    final problems = <IntegrityProblem>[];
    final mods = <String>[];
    var rehashed = 0;
    final bundle = bundleDir();
    final groups = <String>{for (final k in files.keys) groupOf('$k')}.toList()..sort();
    final total = groups.length + modFolders.length;
    var step = 0;
    for (final g in groups) {
      onProgress?.call(step++ / total, g);
      final rec = _record(g);
      final known = rec['files'] as Map;
      final keys = [for (final k in files.keys) if (groupOf('$k') == g) '$k'];
      var changed = false;
      if (bundle != null) {
        final jobs = [for (final k in keys) _job(k, p.join(bundle.path, k), known)];
        final seen = await Isolate.run(() => _scan(jobs));
        for (final s in seen) {
          final want = (files[s.key] as Map)['sha256'];
          if (!s.exists) {
            problems.add(IntegrityProblem(s.key, 'missing'));
            continue;
          }
          if (s.sha != (known[s.key] as Map?)?['sha256'] || s.mtime != (known[s.key] as Map?)?['mtime']) {
            rehashed++;
            changed = true;
          }
          if (s.sha != want) {
            problems.add(IntegrityProblem(s.key, 'changed'));
            known.remove(s.key);
          } else {
            known[s.key] = {'size': s.size, 'mtime': s.mtime, 'sha256': s.sha};
          }
        }
      } else if (!keys.every(known.containsKey)) {
        // Pacote fechado: confere uma vez por versão, lendo do pacote.
        for (final k in keys) {
          Uint8List? data;
          try {
            data = (await rootBundle.load(k)).buffer.asUint8List();
          } catch (_) {}
          if (data == null) {
            problems.add(IntegrityProblem(k, 'missing'));
            continue;
          }
          final bytes = data;
          final sha = await Isolate.run(() => sha256.convert(bytes).toString());
          rehashed++;
          if (sha != (files[k] as Map)['sha256']) {
            problems.add(IntegrityProblem(k, 'changed'));
          } else {
            known[k] = {'size': bytes.length, 'mtime': 0, 'sha256': sha};
          }
        }
        changed = true;
      }
      if (changed) {
        rec.remove('composed'); // o sistema montado mudou: impressão antiga não vale
        _saveRecord(g);
      }
    }
    // Mods do usuário: só resume (mudança é do usuário, não é problema).
    for (final dir in modFolders) {
      if (!dir.existsSync()) continue;
      for (final sub in dir.listSync().whereType<Directory>()) {
        final g = 'mod-${p.basename(sub.path)}';
        onProgress?.call(step / total, g);
        final rec = _record(g);
        final known = rec['files'] as Map;
        final list = sub.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.json')).toList();
        final jobs = [for (final f in list) _job(p.relative(f.path, from: sub.path).replaceAll(r'\', '/'), f.path, known)];
        final seen = await Isolate.run(() => _scan(jobs));
        final before = Set.of(known.keys);
        var changed = false;
        for (final s in seen) {
          if ((known[s.key] as Map?)?['sha256'] != s.sha) changed = true;
          known[s.key] = {'size': s.size, 'mtime': s.mtime, 'sha256': s.sha};
          before.remove(s.key);
        }
        if (before.isNotEmpty) changed = true;
        known.removeWhere((k, _) => before.contains(k));
        if (changed) {
          rehashed += seen.length;
          mods.add(p.basename(sub.path));
          rec.remove('composed');
          _saveRecord(g);
        }
      }
      step++;
    }
    onProgress?.call(1, '');
    return last = IntegrityReport(problems: problems, checked: files.length, rehashed: rehashed, modsUpdated: mods, canRepair: bundle != null);
  }

  /// Baixa do GitHub os arquivos com problema (a versão do app; sem a tag,
  /// o ramo da versão) e confere o hash antes de gravar. Devolve os que
  /// não deu para reparar.
  static Future<List<String>> repair(List<IntegrityProblem> problems, {void Function(double, String)? onProgress}) async {
    final bundle = bundleDir();
    if (bundle == null) return [for (final x in problems) x.path];
    final files = (jsonDecode(await rootBundle.loadString(gamesManifestAsset)) as Map)['files'] as Map;
    final failed = <String>[];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      for (var i = 0; i < problems.length; i++) {
        final key = problems[i].path;
        onProgress?.call(i / problems.length, key);
        final want = (files[key] as Map?)?['sha256'];
        List<int>? got;
        for (final ref in ['v$appVersion', 'catalogos-bilingues', 'main']) {
          try {
            final req = await client.getUrl(Uri.parse('https://raw.githubusercontent.com/$releaseRepo/$ref/$key'));
            final res = await req.close();
            if (res.statusCode != 200) {
              await res.drain<void>();
              continue;
            }
            final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
            if (sha256.convert(bytes).toString() == want) {
              got = bytes;
              break;
            }
          } catch (_) {}
        }
        if (got == null) {
          failed.add(key);
          continue;
        }
        try {
          final f = File(p.join(bundle.path, key));
          f.parent.createSync(recursive: true);
          f.writeAsBytesSync(got);
        } catch (_) {
          failed.add(key);
        }
      }
    } finally {
      client.close(force: true);
    }
    onProgress?.call(1, '');
    return failed;
  }

  /// Impressão do sistema montado guardada no resumo (null = ainda não há).
  static String? composed(String systemId) {
    if (_dir == null) return null;
    return ((_record(systemId)['composed'] as Map?)?['fingerprint']) as String?;
  }

  static void rememberComposed(String systemId, String fingerprint) {
    if (_dir == null || (_record(systemId)['files'] as Map).isEmpty) return;
    _record(systemId)['composed'] = {'fingerprint': fingerprint};
    _saveRecord(systemId);
  }
}
