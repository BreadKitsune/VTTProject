import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/error_log.dart';
import '../../core/l10n.dart';
import '../../core/platform.dart';
import '../theme.dart';

/// Triângulo vermelho com "!" no canto inferior esquerdo de qualquer tela,
/// visível enquanto houver erro não visto no [ErrorLog]. O toque abre o aviso
/// "Um erro foi detectado" com as últimas 100 linhas do registro.
///
/// Fica no `builder` do MaterialApp (acima do Navigator), por isso abre os
/// diálogos pelo [navigatorKey].
class ErrorIndicator extends StatelessWidget {
  const ErrorIndicator({super.key, required this.navigatorKey, this.log});

  final GlobalKey<NavigatorState> navigatorKey;

  /// Registro observado (padrão: o do app).
  final ErrorLog? log;

  @override
  Widget build(BuildContext context) {
    final log = this.log ?? ErrorLog.instance;
    return ValueListenableBuilder<int>(
      valueListenable: log.pending,
      builder: (context, count, _) {
        if (count == 0) return const SizedBox.shrink();
        // Celular: no alto, ao lado da engrenagem (embaixo cobria a hotbar).
        return Positioned(
          left: phoneLayout ? 52 : 8,
          top: phoneLayout ? 52 : null,
          bottom: phoneLayout ? null : 8,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('error-indicator'),
              customBorder: const CircleBorder(),
              onTap: () {
                final nav = navigatorKey.currentContext;
                if (nav != null) showErrorReport(nav, log: log);
              },
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.warning_rounded, size: 36, color: Color(0xFFE53935),
                    shadows: [Shadow(blurRadius: 6, color: Colors.black)]),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Aviso "Um erro foi detectado": parte técnica (últimas 100 linhas do
/// registro), copiar, dispensar e o "?" de erros frequentes.
Future<void> showErrorReport(BuildContext context, {ErrorLog? log}) {
  final l = log ?? ErrorLog.instance;
  final s = context.strings;
  final text = l.tail(100).join('\n');
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          key: const ValueKey('error-help'),
          icon: const Icon(Icons.help_outline),
          tooltip: s.t('err.help'),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          onPressed: () => showFrequentErrors(ctx),
        ),
        const SizedBox(height: 4),
        Row(children: [
          const Icon(Icons.warning_rounded, color: Color(0xFFE53935)),
          const SizedBox(width: 8),
          Expanded(child: Text(s.t('err.title'))),
        ]),
      ]),
      content: SizedBox(
        width: 640,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.t('err.intro'), style: const TextStyle(color: HubColors.textMuted)),
          const SizedBox(height: 8),
          Text(s.t('err.technical'), style: const TextStyle(color: HubColors.gold)),
          const SizedBox(height: 4),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxHeight: 360),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
              padding: const EdgeInsets.all(8),
              child: SingleChildScrollView(
                reverse: true, // abre no fim (o erro mais novo)
                child: SelectableText(text.isEmpty ? '-' : text,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.3)),
              ),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.copy, size: 16),
          label: Text(s.t('err.copy')),
          onPressed: () => Clipboard.setData(ClipboardData(text: text)),
        ),
        TextButton(
          onPressed: () {
            l.dismiss();
            Navigator.pop(ctx);
          },
          child: Text(s.t('err.dismiss')),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
      ],
    ),
  );
}

/// Pop-up menor "Possíveis erros frequentes" (antivírus bloqueando arquivos e
/// soluções que não desligam a proteção).
Future<void> showFrequentErrors(BuildContext context) {
  final s = context.strings;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('err.freqTitle')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('err.av.title'), style: const TextStyle(color: HubColors.gold, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(s.t('err.av.body')),
            const SizedBox(height: 8),
            Text(s.t('err.av.fixTitle'), style: const TextStyle(color: HubColors.gold)),
            const SizedBox(height: 4),
            for (final k in ['err.av.fix1', 'err.av.fix2', 'err.av.fix3', 'err.av.fix4', 'err.av.fix5'])
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('•  '),
                  Expanded(child: Text(s.t(k))),
                ]),
              ),
          ]),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}
