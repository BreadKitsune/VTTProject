import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/translations.dart' show originalText;
import '../theme.dart';

/// Botão do anel em volta do token selecionado.
class RingAction {
  const RingAction({required this.id, required this.icon, required this.label, required this.onTap, this.badge, this.active = false, this.color});
  final String id;
  final IconData icon;
  final String label;

  /// Recebe o contexto do próprio botão (para abrir menus junto dele).
  final void Function(BuildContext context) onTap;

  /// Número pequeno no canto (ex.: movimento restante).
  final String? badge;

  /// Destacado (ex.: token oculto).
  final bool active;
  final Color? color;
}

/// Tamanho dos botões na tela, igual em qualquer zoom.
const _button = 34.0;

/// Botões em volta do token, em sentido horário a partir do topo. Fica na
/// cena do mapa: [scale] é o zoom atual, para os botões não mudarem de
/// tamanho. A área vazia entre os botões não bloqueia o toque no token.
///
/// Fechado ([open] falso), mostra só um "+" no topo; o "+" abre o círculo
/// inteiro, que ganha um "−" para fechar de novo (pedido do José: a tela
/// ficava poluída com todos os ícones sempre à vista).
class TokenRing extends StatelessWidget {
  const TokenRing({
    super.key,
    required this.center,
    required this.tokenRadius,
    required this.scale,
    required this.actions,
    this.open = true,
    this.onToggle,
  });
  final Offset center;
  final double tokenRadius;
  final double scale;
  final List<RingAction> actions;
  final bool open;
  final VoidCallback? onToggle;

  /// Botões à vista: só o "+" fechado; aberto, o "−" e todas as ações.
  List<RingAction> get shown {
    if (onToggle == null) return actions;
    final toggle = RingAction(
      id: open ? 'collapse' : 'expand',
      icon: open ? Icons.remove : Icons.add,
      label: open ? 'ring.collapse' : 'ring.expand',
      onTap: (_) => onToggle!(),
    );
    return open ? [toggle, ...actions] : [toggle];
  }

  @override
  Widget build(BuildContext context) {
    final actions = shown;
    final k = 1 / scale;
    final btn = _button * k;
    // Raio mínimo para os botões não se sobreporem.
    final fit = actions.length * (btn + 6 * k) / (2 * pi);
    final r = max(tokenRadius + 6 * k + btn / 2, fit);
    final size = 2 * (r + btn / 2);
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2,
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        for (var i = 0; i < actions.length; i++)
          Positioned(
            left: size / 2 + r * cos(-pi / 2 + 2 * pi * i / actions.length) - btn / 2,
            top: size / 2 + r * sin(-pi / 2 + 2 * pi * i / actions.length) - btn / 2,
            width: btn,
            height: btn,
            child: _RingButton(action: actions[i], k: k),
          ),
      ]),
    );
  }
}

class _RingButton extends StatelessWidget {
  const _RingButton({required this.action, required this.k});
  final RingAction action;
  final double k;

  @override
  Widget build(BuildContext context) {
    final a = action;
    final color = a.color ?? HubColors.gold;
    return Tooltip(
      message: a.label.startsWith('ring.') ? context.strings.t(a.label) : a.label,
      waitDuration: const Duration(milliseconds: 300),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Material(
            key: ValueKey('ring-${a.id}'),
            color: a.active ? color.withValues(alpha: 0.35) : HubColors.panel.withValues(alpha: 0.94),
            shape: CircleBorder(side: BorderSide(color: color.withValues(alpha: 0.8), width: 1.5 * k)),
            elevation: 3,
            child: Builder(
              builder: (ctx) => InkWell(
                customBorder: const CircleBorder(),
                onTap: () => a.onTap(ctx),
                child: Icon(a.icon, size: 18 * k, color: color),
              ),
            ),
          ),
        ),
        if (a.badge != null)
          Positioned(
            right: -4 * k,
            bottom: -4 * k,
            child: IgnorePointer(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 4 * k, vertical: 1 * k),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8 * k), border: Border.all(color: color, width: k)),
                child: Text(a.badge!, style: TextStyle(fontSize: 10 * k, color: Colors.white, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Condições

/// Ícones de condição em `assets/icons/conditions` (glifos brancos 128x128).
const _conditionIcons = {
  'asleep', 'bleeding', 'blessed', 'blinded', 'broken', 'burning', 'charmed', 'clumsy', 'concealed', 'concentrating', //
  'confused', 'controlled', 'cover', 'cursebound', 'cursed', 'dazzled', 'dead', 'deafened', 'diseased', 'doomed', //
  'drained', 'dying', 'electrified', 'encumbered', 'enfeebled', 'fascinated', 'fatigued', 'fleeing', 'flying', 'friendly', //
  'frightened', 'frozen', 'glitching', 'grabbed', 'helpful', 'hidden', 'hostile', 'immobilized', 'indifferent', 'invisible', //
  'marked', 'observed', 'off-guard', 'paralyzed', 'persistent-damage', 'petrified', 'poisoned', 'prone', 'quickened', //
  'regenerating', 'restrained', 'rooted', 'shielded', 'sickened', 'silenced', 'slowed', 'stunned', 'stupefied', 'submerged', //
  'suppressed', 'unconscious', 'undetected', 'unfriendly', 'unnoticed', 'untethered', 'wounded',
};

/// Caminho do ícone da condição (o id usa `_`, o arquivo `-`), ou null.
String? conditionIconPath(String id) {
  final name = id.replaceAll('_', '-');
  return _conditionIcons.contains(name) ? 'assets/icons/conditions/$name.png' : null;
}

/// Ícone da condição (glifo do pacote ou um genérico).
class ConditionIcon extends StatelessWidget {
  const ConditionIcon(this.id, {super.key, required this.size, this.color = Colors.white});
  final String id;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final path = conditionIconPath(id);
    // Disfarce: máscara.
    if (id == 'disguised') return Icon(Icons.theater_comedy, size: size, color: color);
    if (path == null) return Icon(Icons.blur_on, size: size, color: color);
    return Image.asset(path, width: size, height: size, color: color, colorBlendMode: BlendMode.modulate, filterQuality: FilterQuality.medium);
  }
}

/// Roda de condições em volta do token: 10 por página (5 em cima, 5
/// embaixo), setas de página e fechar sempre embaixo. As ativas vêm
/// primeiro, com o valor. No computador, passar o mouse mostra nome e
/// descrição e um clique aplica; no celular, o primeiro toque mostra e o
/// segundo confirma. Tocar numa ativa abre o ajuste de valor (− / +); valor
/// 0 ou menos tira a condição. A busca embaixo filtra pelo nome (traduzido
/// ou original, sem acentos).
class ConditionWheel extends StatefulWidget {
  const ConditionWheel({
    super.key,
    required this.center,
    required this.tokenRadius,
    required this.scale,
    required this.conditions,
    required this.active,
    required this.onSet,
    required this.onClose,
  });
  final Offset center;
  final double tokenRadius;
  final double scale;

  /// Definições do sistema (id, name, description), já com nomes traduzíveis.
  final List<Map<String, dynamic>> conditions;

  /// Condições ativas no token: id → valor.
  final Map<String, int> active;

  /// Novo valor da condição (0 tira).
  final void Function(String id, int value) onSet;
  final VoidCallback onClose;

  static const perPage = 10;

  @override
  State<ConditionWheel> createState() => _ConditionWheelState();
}

class _ConditionWheelState extends State<ConditionWheel> {
  int _page = 0;

  /// Celular: condição mostrada no primeiro toque.
  String? _preview;

  /// Condição ativa com o ajuste de valor aberto.
  String? _editing;

  /// Busca pelo nome.
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _fold(String t) {
    const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ', to = 'aaaaaeeeeiiiiooooouuuucn';
    final low = t.toLowerCase();
    final b = StringBuffer();
    for (final ch in low.split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString();
  }

  bool get _touch => switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => true,
        _ => false,
      };

  List<Map<String, dynamic>> _ordered(AppStrings s) {
    final q = _fold(_search.text.trim());
    final list = q.isEmpty
        ? widget.conditions
        : [
            for (final c in widget.conditions)
              if (_fold(s.pick(c['name'])).contains(q) || _fold(originalText(c['name'])).contains(q)) c,
          ];
    final on = [for (final c in list) if (widget.active.containsKey(c['id'])) c];
    final off = [for (final c in list) if (!widget.active.containsKey(c['id'])) c];
    return [...on, ...off];
  }

  Map<String, dynamic>? _def(String? id) => widget.conditions.where((c) => c['id'] == id).firstOrNull;

  void _tapCondition(String id) {
    final on = widget.active.containsKey(id);
    if (on) {
      setState(() {
        _editing = _editing == id ? null : id;
        _preview = null;
      });
      return;
    }
    if (_touch && _preview != id) {
      setState(() {
        _preview = id;
        _editing = null;
      });
      return;
    }
    widget.onSet(id, 1);
    setState(() {
      _preview = null;
      _editing = id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final k = 1 / widget.scale;
    final btn = 38 * k;
    final all = _ordered(s);
    final pages = max(1, (all.length / ConditionWheel.perPage).ceil());
    final page = _page.clamp(0, pages - 1);
    final items = all.skip(page * ConditionWheel.perPage).take(ConditionWheel.perPage).toList();
    final r = max(widget.tokenRadius + 14 * k + btn / 2, 5 * (btn + 8 * k) / pi);
    // Espaço: painel de informação em cima, roda, setas embaixo.
    final info = 190 * k;
    final width = max(2 * (r + btn / 2), 260 * k);
    final cy = info + r + btn / 2;
    final height = cy + r + btn / 2 + 3 * btn + 8 * k;
    final mid = width / 2;

    // Cinco no arco de cima (da esquerda para a direita) e cinco no de baixo.
    Offset slot(int i) {
      final top = i < 5;
      final j = top ? i : i - 5;
      final a = top ? pi + pi * (j + 0.5) / 5 : pi * (j + 0.5) / 5;
      final angle = top ? a : pi - a;
      return Offset(mid + r * cos(angle), cy + r * sin(angle));
    }

    final shown = _def(_editing ?? _preview);
    return Positioned(
      left: widget.center.dx - mid,
      top: widget.center.dy - cy,
      width: width,
      height: height,
      child: Stack(clipBehavior: Clip.none, children: [
        for (var i = 0; i < items.length; i++)
          Positioned(
            left: slot(i).dx - btn / 2,
            top: slot(i).dy - btn / 2,
            width: btn,
            height: btn,
            child: _conditionButton(s, items[i], btn, k),
          ),
        // Setas e fechar: sempre embaixo da roda.
        Positioned(
          left: 0,
          right: 0,
          top: cy + r + btn / 2 + 6 * k,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _small(Icons.chevron_left, s.t('cond.prev'), page > 0 ? () => setState(() => _page = page - 1) : null, k, 'cond-prev'),
            SizedBox(width: 6 * k),
            _small(Icons.close, s.t('common.close'), widget.onClose, k, 'cond-close'),
            SizedBox(width: 6 * k),
            _small(Icons.chevron_right, s.t('cond.next'), page < pages - 1 ? () => setState(() => _page = page + 1) : null, k, 'cond-next'),
          ]),
        ),
        // Busca: filtra pelo nome enquanto digita.
        Positioned(
          left: mid - 110 * k,
          width: 220 * k,
          top: cy + r + btn / 2 + btn + 14 * k,
          child: Material(
            color: HubColors.panel.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(10 * k),
            child: TextField(
              key: const ValueKey('cond-search'),
              controller: _search,
              autofocus: !_touch,
              style: TextStyle(fontSize: 13 * k),
              onChanged: (_) => setState(() {
                _page = 0;
                _preview = null;
              }),
              decoration: InputDecoration(
                isDense: true,
                hintText: s.t('cond.search'),
                prefixIcon: Icon(Icons.search, size: 18 * k),
                prefixIconConstraints: BoxConstraints(minWidth: 30 * k, minHeight: 30 * k),
                contentPadding: EdgeInsets.symmetric(horizontal: 8 * k, vertical: 8 * k),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10 * k)),
              ),
            ),
          ),
        ),
        if (items.isEmpty)
          Positioned(
            left: 0,
            right: 0,
            top: cy - 10 * k,
            child: Center(child: Text(s.t('cond.noMatch'), style: TextStyle(fontSize: 12 * k, color: HubColors.textMuted))),
          ),
        if (shown != null)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: info - 6 * k,
            child: Align(alignment: Alignment.bottomCenter, child: _infoPanel(s, shown, k)),
          ),
      ]),
    );
  }

  Widget _conditionButton(AppStrings s, Map<String, dynamic> c, double btn, double k) {
    final id = '${c['id']}';
    final value = widget.active[id];
    final on = value != null;
    final picked = id == _preview || id == _editing;
    final button = Material(
      key: ValueKey('cond-$id'),
      color: on ? HubColors.ember.withValues(alpha: 0.55) : HubColors.panel.withValues(alpha: 0.94),
      shape: CircleBorder(side: BorderSide(color: picked ? Colors.white : (on ? HubColors.ember : HubColors.gold.withValues(alpha: 0.7)), width: (picked ? 2.5 : 1.5) * k)),
      elevation: 3,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => _tapCondition(id),
        child: Padding(padding: EdgeInsets.all(6 * k), child: ConditionIcon(id, size: btn - 12 * k)),
      ),
    );
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(
        child: _touch
            ? button
            : Tooltip(
                richMessage: TextSpan(children: [
                  TextSpan(text: s.pick(c['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: '\n${s.pick(c['description'] ?? '')}'),
                ]),
                waitDuration: const Duration(milliseconds: 250),
                child: button,
              ),
      ),
      if (on)
        Positioned(
          right: -3 * k,
          bottom: -3 * k,
          child: IgnorePointer(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 4 * k, vertical: 1 * k),
              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8 * k), border: Border.all(color: HubColors.ember, width: k)),
              child: Text('$value', style: TextStyle(fontSize: 10 * k, color: Colors.white, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
    ]);
  }

  Widget _small(IconData icon, String tip, VoidCallback? onTap, double k, String key) => Tooltip(
        message: tip,
        child: Material(
          key: ValueKey(key),
          color: HubColors.panel.withValues(alpha: 0.94),
          shape: CircleBorder(side: BorderSide(color: HubColors.gold.withValues(alpha: onTap == null ? 0.25 : 0.8), width: 1.5 * k)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.all(5 * k),
              child: Icon(icon, size: 18 * k, color: onTap == null ? HubColors.textMuted : HubColors.gold),
            ),
          ),
        ),
      );

  /// Nome, descrição e (se ativa) o ajuste de valor; no celular, o botão de
  /// aplicar a condição mostrada.
  Widget _infoPanel(AppStrings s, Map<String, dynamic> c, double k) {
    final id = '${c['id']}';
    final value = widget.active[id];
    TextStyle st(double size, {FontWeight? w, Color? color}) => TextStyle(fontSize: size * k, fontWeight: w, color: color);
    return Container(
      width: 240 * k,
      padding: EdgeInsets.all(8 * k),
      decoration: BoxDecoration(
        color: HubColors.panel.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(10 * k),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.6), width: k),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          ConditionIcon(id, size: 18 * k, color: HubColors.gold),
          SizedBox(width: 6 * k),
          Expanded(child: Text(s.pick(c['name']), style: st(13, w: FontWeight.w800, color: HubColors.gold))),
        ]),
        SizedBox(height: 4 * k),
        Text(s.pick(c['description'] ?? ''), maxLines: 6, overflow: TextOverflow.ellipsis, style: st(11, color: HubColors.text)),
        SizedBox(height: 6 * k),
        if (value != null)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _small(Icons.remove, s.t('cond.decrease'), () {
              widget.onSet(id, value - 1);
              if (value - 1 <= 0) setState(() => _editing = null);
            }, k, 'cond-minus'),
            Padding(padding: EdgeInsets.symmetric(horizontal: 10 * k), child: Text('$value', style: st(16, w: FontWeight.w900))),
            _small(Icons.add, s.t('cond.increase'), () => widget.onSet(id, value + 1), k, 'cond-plus'),
            SizedBox(width: 10 * k),
            TextButton(
              key: const ValueKey('cond-remove'),
              onPressed: () {
                widget.onSet(id, 0);
                setState(() => _editing = null);
              },
              child: Text(s.t('cond.remove'), style: st(12, color: HubColors.ember)),
            ),
          ])
        else if (_touch)
          Center(child: Text(s.t('cond.tapAgain'), style: st(11, color: HubColors.textMuted))),
      ]),
    );
  }
}
