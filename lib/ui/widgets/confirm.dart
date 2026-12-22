import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';

/// Pergunta de confirmação padrão (Cancelar / [confirm]). Devolve true só
/// quando a pessoa confirma.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String confirm,
  bool danger = false,
  Key? confirmKey,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('common.cancel'))),
        FilledButton(
          key: confirmKey,
          style: danger ? FilledButton.styleFrom(backgroundColor: HubColors.ember) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok == true;
}

/// O que está aberto quando o app vai fechar (o X da janela ou o "Sair" do
/// menu): muda o texto da confirmação e deixa a mesa salvar antes de sair.
class AppExitGuard {
  AppExitGuard._();

  /// 'dm' (mesa do mestre aberta), 'player' (partida multiplayer) ou null.
  static String? context;

  /// Chamado antes de fechar (o mestre salva a campanha).
  static Future<void> Function()? beforeExit;

  static bool _asking = false;

  /// Pergunta se pode fechar o app. Sem tela para perguntar, deixa fechar.
  static Future<bool> confirm(BuildContext? ctx) async {
    if (ctx == null || !ctx.mounted) return true;
    if (_asking) return false;
    _asking = true;
    try {
      final s = ctx.strings;
      final ok = await confirmDialog(
        ctx,
        title: s.t('exit.title'),
        message: s.t(switch (context) {
          'dm' => 'exit.dm',
          'player' => 'exit.player',
          _ => 'exit.plain',
        }),
        confirm: s.t('exit.confirm'),
        danger: true,
        confirmKey: const ValueKey('exit-confirm'),
      );
      if (ok) {
        try {
          await beforeExit?.call();
        } catch (_) {} // salvar falhou: fecha mesmo assim (o autosave existe)
      }
      return ok;
    } finally {
      _asking = false;
    }
  }
}
