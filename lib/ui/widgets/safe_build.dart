import 'package:material_ui/material_ui.dart';

import '../../core/error_log.dart';
import '../../core/l10n.dart';
import '../theme.dart';

/// Proteções da montagem das telas: um dado estranho numa magia, item ou
/// habilidade (número onde se esperava texto, campo faltando) não pode
/// apagar a aba inteira. Só a parte com problema vira um aviso; o erro vai
/// para o registro (triângulo vermelho).

/// Monta [build]; se der erro, registra e devolve um aviso no lugar.
Widget safeBuild(String where, Widget Function() build) {
  try {
    return build();
  } catch (e, st) {
    ErrorLog.instance.report(e, st, context: where);
    return BrokenPart(where: where);
  }
}

/// Liga o aviso no lugar do quadro cinza do Flutter (erro ao montar um widget).
void installBrokenPartWidget() {
  ErrorWidget.builder = (details) => BrokenPart(where: details.context?.toDescription());
}

/// O que aparece no lugar de uma parte que não pôde ser montada.
class BrokenPart extends StatelessWidget {
  const BrokenPart({super.key, this.where});
  final String? where;

  @override
  Widget build(BuildContext context) {
    String text;
    try {
      text = context.strings.t('error.brokenPart');
    } catch (_) {
      text = 'Esta parte não pôde ser mostrada / This part could not be shown';
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: HubColors.ember.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: HubColors.ember.withValues(alpha: 0.6)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.report_problem_outlined, size: 16, color: HubColors.ember),
          const SizedBox(width: 6),
          Flexible(
            child: Text(text, style: const TextStyle(fontSize: 12, color: HubColors.text, decoration: TextDecoration.none)),
          ),
        ]),
      ),
    );
  }
}

/// Texto de um campo que deveria ser texto (aceita número, lista, nulo).
String fieldText(Object? v) => switch (v) {
      null => '',
      String s => s,
      List l => l.where((x) => x != null).join(', '),
      _ => '$v',
    };
