import 'package:material_ui/material_ui.dart';

import '../../core/identity.dart' show PlayerNames;
import '../../core/l10n.dart';
import '../theme.dart';
import 'player_name.dart';

/// Mini chat da mesa (José, 31/12), no canto inferior direito: mensagens
/// digitadas (multiplayer) e o que não é rolagem de dados (ações, magias,
/// avisos). Fechado, vira um botão com o número de novidades. Com [fixed]
/// (computador), fica sempre aberto no canto, sem botão de fechar.
class MiniChat extends StatefulWidget {
  const MiniChat({super.key, required this.entries, required this.onSend, this.width = 320, this.height = 260, this.fixed = false});

  /// Mais nova primeiro (como o histórico de rolagens).
  final List<dynamic> entries;
  final ValueChanged<String> onSend;
  final double width;
  final double height;
  final bool fixed;

  @override
  State<MiniChat> createState() => _MiniChatState();
}

class _MiniChatState extends State<MiniChat> {
  late bool _open = widget.fixed;
  final _input = TextEditingController();
  final _focus = FocusNode();

  /// Entradas já vistas (a mais nova vista, por identidade).
  Object? _seenTop;

  int get _unread {
    if (_open) return 0;
    var n = 0;
    for (final e in widget.entries) {
      if (identical(e, _seenTop)) break;
      if (++n >= 99) break;
    }
    return n;
  }

  @override
  void initState() {
    super.initState();
    _seenTop = widget.entries.firstOrNull;
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    widget.onSend(_input.text);
    _input.clear();
    _focus.requestFocus();
  }

  Widget _who(AppStrings s, Object? player) {
    if (player is! String || !PlayerNames.multiplayer) return const SizedBox.shrink();
    return player == 'DM'
        ? Text('${s.t('dice.byDm')}: ', style: const TextStyle(fontSize: 12, color: HubColors.gold, fontWeight: FontWeight.w700))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: PlayerNameText(player, showOffline: false, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
            const Text(': ', style: TextStyle(fontSize: 12)),
          ]);
  }

  Widget _line(AppStrings s, Map e) {
    if (e['text'] != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          _who(s, e['player']),
          Text('${e['text']}', style: const TextStyle(fontSize: 13)),
        ]),
      );
    }
    // Ação, magia ou aviso do jogo.
    final detail = '${e['detail'] ?? ''}'.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 22, child: Text('${e['total'] ?? '•'}', style: const TextStyle(fontSize: 13))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (e['hidden'] == true)
                const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.visibility_off, size: 12, color: HubColors.textMuted)),
              Flexible(
                child: Text(
                  [if (e['label'] != null) '${e['label']}', if ('${e['expr'] ?? ''}'.isNotEmpty) '${e['expr']}'].join(' · '),
                  style: const TextStyle(fontSize: 12, color: HubColors.gold, fontWeight: FontWeight.w600),
                ),
              ),
            ]),
            if (detail.isNotEmpty) Text(detail, style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    if (!_open) {
      final unread = _unread;
      return Material(
        color: HubColors.panel.withValues(alpha: 0.92),
        shape: const CircleBorder(side: BorderSide(color: HubColors.goldDeep)),
        child: IconButton(
          key: const ValueKey('mini-chat-open'),
          tooltip: s.t('chat.title'),
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(Icons.chat_bubble_outline, color: HubColors.gold),
          ),
          onPressed: () => setState(() => _open = true),
        ),
      );
    }
    _seenTop = widget.entries.firstOrNull;
    final list = widget.entries.whereType<Map>().toList();
    return Container(
      key: const ValueKey('mini-chat'),
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: HubColors.panel.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.4)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Container(
          height: 30,
          color: HubColors.panelLight,
          padding: const EdgeInsets.only(left: 8),
          child: Row(children: [
            const Icon(Icons.chat_bubble_outline, size: 15, color: HubColors.gold),
            const SizedBox(width: 6),
            Expanded(child: Text(s.t('chat.title'), style: const TextStyle(fontSize: 13))),
            if (widget.fixed) const SizedBox(height: 30) else IconButton(
              key: const ValueKey('mini-chat-close'),
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _open = false),
            ),
          ]),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(child: Text(s.t('chat.empty'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)))
              : ListView.builder(
                  reverse: true, // a mais nova embaixo
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  itemCount: list.length,
                  itemBuilder: (_, i) => _line(s, list[i]),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 2, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('mini-chat-input'),
                controller: _input,
                focusNode: _focus,
                maxLength: 500,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(isDense: true, counterText: '', hintText: s.t('chat.hint')),
                onSubmitted: (_) => _send(),
              ),
            ),
            IconButton(
              key: const ValueKey('mini-chat-send'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.send, size: 18, color: HubColors.gold),
              onPressed: _send,
            ),
          ]),
        ),
      ]),
    );
  }
}
