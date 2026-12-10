import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Versão do app no formato X.Y.W.Z (combinado com José):
/// X = adição extrema (novo sistema/jogo), Y = adição grande (ex.: gráficos),
/// W = adição notável (ex.: configurações), Z = correções e adições pequenas.
///
/// Também é usada no multiplayer: só entra na sala quem tem a mesma versão.
/// Tem que bater com o `version:` do pubspec.yaml (o teste version_test
/// confere), senão o app atualiza e continua achando que é a versão velha.
const appVersion = '1.10.1.0';

/// Repositório das releases no GitHub.
const releaseRepo = 'BreadKitsune/VTTProject';

/// Compara "1.2.0.3" com "1.10.0.0" número a número (aceita "v" na frente).
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 4; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// Uma release publicada no GitHub.
class ReleaseInfo {
  ReleaseInfo({
    required this.version,
    required this.notes,
    required this.page,
    required this.assets,
    this.sizes = const {},
    this.digests = const {},
  });
  final String version;
  final String notes;
  final String page;

  /// nome do arquivo → URL de download.
  final Map<String, String> assets;

  /// nome do arquivo → tamanho em bytes (para conferir o download).
  final Map<String, int> sizes;

  /// nome do arquivo → SHA-256 em hexadecimal, quando o GitHub informa.
  final Map<String, String> digests;

  /// Arquivo desta plataforma: .zip do Windows, .apk do Android, .tar.gz do Linux.
  MapEntry<String, String>? get assetForThisPlatform {
    bool match(String name) {
      final n = name.toLowerCase();
      if (Platform.isWindows) return n.contains('windows') && n.endsWith('.zip');
      if (Platform.isAndroid) return n.endsWith('.apk');
      if (Platform.isLinux) return n.contains('linux') && (n.endsWith('.tar.gz') || n.endsWith('.zip'));
      return false;
    }

    return assets.entries.where((e) => match(e.key)).firstOrNull;
  }
}

/// Verifica no GitHub se há versão nova. Nunca instala nada sozinho: quem
/// chama pergunta ao usuário antes de [UpdateInstaller.install].
class UpdateChecker {
  /// Última release, ou null sem internet / sem releases.
  static Future<ReleaseInfo?> latest({Duration timeout = const Duration(seconds: 8)}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$releaseRepo/releases/latest'));
      req.headers.set(HttpHeaders.userAgentHeader, 'hub-augusto-vtt');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) return null;
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      return ReleaseInfo(
        version: '${j['tag_name'] ?? ''}'.replaceFirst(RegExp(r'^[vV]'), ''),
        notes: '${j['body'] ?? ''}',
        page: '${j['html_url'] ?? 'https://github.com/$releaseRepo/releases'}',
        assets: {
          for (final a in ((j['assets'] as List?) ?? const []).whereType<Map>())
            '${a['name']}': '${a['browser_download_url']}',
        },
        sizes: {
          for (final a in ((j['assets'] as List?) ?? const []).whereType<Map>())
            if (a['size'] is num) '${a['name']}': (a['size'] as num).toInt(),
        },
        digests: {
          for (final a in ((j['assets'] as List?) ?? const []).whereType<Map>())
            if ('${a['digest'] ?? ''}'.startsWith('sha256:')) '${a['name']}': '${a['digest']}'.substring(7).toLowerCase(),
        },
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Arquivo que marca uma atualização em andamento (fica na pasta
  /// temporária): `{"target": "1.5.1.0", "from": "1.5.0.0"}`.
  static File get _marker => File(p.join(Directory.systemTemp.path, 'hubaugusto_update_state.json'));

  /// Antes de instalar: guarda para qual versão está indo.
  static void markAttempt(String target) {
    try {
      _marker.writeAsStringSync(jsonEncode({'target': target, 'from': appVersion}));
    } catch (_) {}
  }

  /// Ao abrir o app: confere se a última atualização terminou. Devolve a
  /// versão que não chegou a ser instalada, ou null (tudo certo / nada a ver).
  static String? checkLastAttempt() {
    try {
      final f = _marker;
      if (!f.existsSync()) return null;
      final j = jsonDecode(f.readAsStringSync()) as Map;
      final target = '${j['target'] ?? ''}';
      f.deleteSync();
      if (target.isEmpty) return null;
      return compareVersions(appVersion, target) >= 0 ? null : target;
    } catch (_) {
      return null;
    }
  }

  /// Release mais nova que a instalada, ou null.
  static Future<ReleaseInfo?> newer() async {
    final r = await latest();
    if (r == null || r.version.isEmpty) return null;
    return compareVersions(r.version, appVersion) > 0 ? r : null;
  }
}

/// Baixa e instala a atualização (só depois do "sim" do usuário).
class UpdateInstaller {
  /// Baixa [url] para a pasta temporária, informando o progresso (0..1).
  static Future<File> download(String url, String name, void Function(double) onProgress,
      {int? expectedSize, String? expectedSha256}) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'hub-augusto-vtt');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final dir = await Directory.systemTemp.createTemp('hubaugusto_update_');
      final file = File(p.join(dir.path, name));
      final sink = file.openWrite();
      final total = res.contentLength;
      var got = 0;
      await for (final chunk in res) {
        got += chunk.length;
        sink.add(chunk);
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
      // Integridade: o arquivo tem que ter o tamanho e o SHA-256 do GitHub.
      final len = await file.length();
      if (expectedSize != null && expectedSize > 0 && len != expectedSize) {
        throw HttpException('download incompleto ($len de $expectedSize bytes)');
      }
      if (expectedSha256 != null && expectedSha256.isNotEmpty) {
        final hash = sha256.convert(await file.readAsBytes()).toString();
        if (hash != expectedSha256) throw const HttpException('arquivo corrompido (SHA-256 diferente)');
      }
      return file;
    } finally {
      client.close(force: true);
    }
  }

  /// Desktop: extrai o pacote e troca os arquivos depois que o app fechar,
  /// abrindo a versão nova em seguida. Devolve true se o app deve sair agora.
  static Future<bool> install(File package) async {
    final installDir = p.dirname(Platform.resolvedExecutable);
    final exe = Platform.resolvedExecutable;
    final work = p.join(p.dirname(package.path), 'extracted');
    if (Platform.isWindows) {
      final script = File(p.join(p.dirname(package.path), 'update.ps1'));
      await script.writeAsString('''
\$ErrorActionPreference = "Stop"
Wait-Process -Id $pid -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1
Expand-Archive -LiteralPath "${package.path}" -DestinationPath "$work" -Force
\$src = Get-ChildItem -LiteralPath "$work" -Recurse -Filter "${p.basename(exe)}" | Select-Object -First 1
\$want = (Get-FileHash -LiteralPath \$src.FullName -Algorithm SHA256).Hash
# Copia de novo enquanto algum arquivo estiver preso, e confere o executável.
for (\$i = 0; \$i -lt 10; \$i++) {
  try {
    Copy-Item -Path (Join-Path \$src.DirectoryName "*") -Destination "$installDir" -Recurse -Force
    \$got = (Get-FileHash -LiteralPath "$exe" -Algorithm SHA256).Hash
    if (\$got -eq \$want) { break }
  } catch { }
  Start-Sleep -Seconds 1
}
Start-Process -FilePath "$exe"
''');
      await Process.start('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', script.path],
          mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isLinux) {
      final script = File(p.join(p.dirname(package.path), 'update.sh'));
      await script.writeAsString('''
#!/bin/sh
while kill -0 $pid 2>/dev/null; do sleep 1; done
mkdir -p "$work"
case "${package.path}" in
  *.zip) unzip -o "${package.path}" -d "$work" ;;
  *) tar -xzf "${package.path}" -C "$work" ;;
esac
SRC=\$(dirname "\$(find "$work" -name "${p.basename(exe)}" -type f | head -n 1)")
cp -rf "\$SRC"/. "$installDir"/
chmod +x "$exe"
"$exe" &
''');
      await Process.run('chmod', ['+x', script.path]);
      await Process.start('sh', [script.path], mode: ProcessStartMode.detached);
      return true;
    }
    return false;
  }
}
