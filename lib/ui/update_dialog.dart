import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/last_server.dart';
import '../core/app_version.dart';
import '../core/l10n.dart';
import 'theme.dart';

/// Pergunta se o usuário quer atualizar para [r]. Nada é baixado ou instalado
/// sem o "Atualizar" do usuário.
Future<void> showUpdateDialog(BuildContext context, ReleaseInfo r) async {
  final s = context.strings;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('update.title', {'v': r.version})),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.t('update.current', {'v': appVersion}), style: const TextStyle(color: HubColors.textMuted)),
          const SizedBox(height: 10),
          Text(s.t('update.changelog'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
          const SizedBox(height: 6),
          Flexible(
            child: SingleChildScrollView(
              child: Text(r.notes.trim().isEmpty ? '—' : r.notes.replaceAll('**', '').replaceAll('### ', '').replaceAll('## ', '')),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('update.later'))),
        FilledButton.icon(
          onPressed: () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.system_update_alt),
          label: Text(s.t('update.now')),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;

  final asset = r.assetForThisPlatform;
  // Android (e qualquer caso sem pacote para esta plataforma): abre a página
  // da versão; o sistema baixa e pede para instalar o APK.
  if (asset == null || Platform.isAndroid || Platform.isIOS) {
    final url = Platform.isAndroid && asset != null ? asset.value : r.page;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    return;
  }

  final progress = ValueNotifier<double>(0);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('update.downloading')),
      content: ValueListenableBuilder<double>(
        valueListenable: progress,
        builder: (_, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(value: v == 0 ? null : v),
          const SizedBox(height: 8),
          Text('${(v * 100).round()}%'),
        ]),
      ),
    ),
  );
  try {
    final file = await UpdateInstaller.download(asset.value, asset.key, (v) => progress.value = v,
        expectedSize: r.sizes[asset.key], expectedSha256: r.digests[asset.key]);
    UpdateChecker.markAttempt(r.version);
    final exit = await UpdateInstaller.install(file);
    if (exit) {
      LastServer.clear();
      await ServicesBinding.instance.exitApplication(AppExitType.required);
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('update.failed', {'e': '$e'}))));
    }
  }
}

/// Botão "Verificar atualizações" (configurações do hub).
class UpdateCheckTile extends StatefulWidget {
  const UpdateCheckTile({super.key});

  @override
  State<UpdateCheckTile> createState() => _UpdateCheckTileState();
}

class _UpdateCheckTileState extends State<UpdateCheckTile> {
  bool _busy = false;
  String? _msg;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.system_update_alt, color: HubColors.gold),
        title: Text(s.t('update.version', {'v': appVersion})),
        subtitle: Text(_msg ?? s.t('update.hint'), style: const TextStyle(fontSize: 12)),
        trailing: _busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
            : TextButton(
                onPressed: () async {
                  setState(() => _busy = true);
                  final latest = await UpdateChecker.latest();
                  if (!mounted) return;
                  setState(() {
                    _busy = false;
                    _msg = latest == null
                        ? s.t('update.offline')
                        : (compareVersions(latest.version, appVersion) > 0
                            ? s.t('update.available', {'v': latest.version})
                            : s.t('update.upToDate'));
                  });
                  if (latest != null && compareVersions(latest.version, appVersion) > 0 && context.mounted) {
                    await showUpdateDialog(context, latest);
                  }
                },
                child: Text(s.t('update.check')),
              ),
      ),
    );
  }
}
