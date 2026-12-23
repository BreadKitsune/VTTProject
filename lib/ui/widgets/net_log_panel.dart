import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../net/net_log.dart';
import '../theme.dart';

/// Registro ao vivo da conexão (o que a rede está fazendo ao entrar), com
/// botão de copiar para mandar a quem for ajudar.
class NetLogPanel extends StatefulWidget {
  const NetLogPanel({super.key, this.height = 170});
  final double height;

  @override
  State<NetLogPanel> createState() => _NetLogPanelState();
}

class _NetLogPanelState extends State<NetLogPanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static String lineOf(AppStrings s, NetLogEntry e) => '${NetLog.elapsed(e)}  ${s.t('netlog.${e.key}', e.args)}';

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Container(
      key: const Key('net-log'),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.3)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.terminal, size: 16, color: HubColors.gold),
          const SizedBox(width: 6),
          Expanded(child: Text(s.t('netlog.title'), style: const TextStyle(color: HubColors.gold, fontSize: 13))),
          IconButton(
            key: const Key('net-log-copy'),
            tooltip: s.t('netlog.copy'),
            iconSize: 18,
            icon: const Icon(Icons.copy),
            onPressed: () {
              final text = NetLog.entries.value.map((e) => lineOf(s, e)).join('\n');
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('netlog.copied'))));
            },
          ),
        ]),
        SizedBox(
          height: widget.height,
          child: ValueListenableBuilder<List<NetLogEntry>>(
            valueListenable: NetLog.entries,
            builder: (context, list, _) {
              // Sempre mostra o passo mais recente.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
              });
              return ListView.builder(
                controller: _scroll,
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final e = list[i];
                  final bad = e.key.contains('Fail') || e.key.contains('dropped') || e.key == 'noWelcome' ||
                      e.key == 'rejected' || e.key == 'routeNone' || e.key == 'error' || e.key == 'lanNone';
                  final good = e.key == 'welcome' || e.key == 'route' || e.key.endsWith('Ok') || e.key == 'wsOpen' || e.key == 'opening';
                  return Text(
                    lineOf(s, e),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: bad ? HubColors.ember : (good ? HubColors.gold : HubColors.text),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
