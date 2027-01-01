import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/translations.dart' show originalText;
import '../theme.dart';

/// Uma opção do seletor circular: imagem (asset) ou ícone, ou um texto
/// curto dentro do círculo (ex.: o grau da magia).
class RadialOption<T> {
  const RadialOption(this.value, {required this.name, this.description, this.image, this.icon, this.badge});

  final T value;

  /// Nome (texto ou mapa por idioma).
  final Object? name;
  final Object? description;

  /// Asset da imagem (ex.: assets/races/pf2e/elf.png).
  final String? image;
  final IconData? icon;

  /// Texto curto no lugar da imagem (ex.: "3").
  final String? badge;
}

/// Seletor fixo no centro da tela, no estilo da roda de condições (José,
/// 30/12): botões circulares em dois arcos (10 por página), setas, fechar e
/// busca pelo nome embaixo. No celular, o primeiro toque mostra o nome e a
/// descrição; o segundo escolhe. Devolve o valor escolhido (null = fechou).
Future<T?> showRadialPicker<T>(
  BuildContext context, {
  required String title,
  required List<RadialOption<T>> options,
  bool search = true,
  String keyPrefix = 'radial',
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    pageBuilder: (ctx, _, _) => Center(
      child: RadialPicker<T>(title: title, options: options, search: search, keyPrefix: keyPrefix, onPick: (v) => Navigator.pop(ctx, v)),
    ),
  );
}

class RadialPicker<T> extends StatefulWidget {
  const RadialPicker({super.key, required this.title, required this.options, required this.onPick, this.search = true, this.keyPrefix = 'radial'});

  final String title;
  final List<RadialOption<T>> options;
  final void Function(T? value) onPick;
  final bool search;
  final String keyPrefix;

  static const perPage = 10;

  @override
  State<RadialPicker<T>> createState() => _RadialPickerState<T>();
}

class _RadialPickerState<T> extends State<RadialPicker<T>> {
  int _page = 0;
  int? _preview;
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  static String _fold(String t) {
    const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ', to = 'aaaaaeeeeiiiiooooouuuucn';
    final b = StringBuffer();
    for (final ch in t.toLowerCase().split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString();
  }

  bool get _touch => switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => true,
        _ => false,
      };

  List<int> _filtered(AppStrings s) {
    final q = _fold(_query.text.trim());
    return [
      for (var i = 0; i < widget.options.length; i++)
        if (q.isEmpty ||
            _fold(s.pick(widget.options[i].name)).contains(q) ||
            _fold(originalText(widget.options[i].name)).contains(q))
          i,
    ];
  }

  void _tap(int i) {
    final has = widget.options[i].description != null;
    if (_touch && has && _preview != i) {
      setState(() => _preview = i);
      return;
    }
    widget.onPick(widget.options[i].value);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final screen = MediaQuery.sizeOf(context);
    // Cabe na tela (celular em paisagem é baixo): encolhe tudo junto.
    final k = min(1.0, min(screen.width / 360, screen.height / 470));
    final btn = 54 * k;
    final all = _filtered(s);
    final pages = max(1, (all.length / RadialPicker.perPage).ceil());
    final page = _page.clamp(0, pages - 1);
    final items = all.skip(page * RadialPicker.perPage).take(RadialPicker.perPage).toList();
    final r = 5 * (btn + 10 * k) / pi;
    final width = max(2 * r + btn, 300 * k);
    final mid = width / 2;
    final top = 34 * k;
    final cy = top + r + btn / 2;
    final height = cy + r + btn / 2 + (widget.search ? 2.2 : 1.2) * btn;

    Offset slot(int i) {
      final up = i < 5;
      final j = up ? i : i - 5;
      final a = up ? pi + pi * (j + 0.5) / 5 : pi - pi * (j + 0.5) / 5;
      return Offset(mid + r * cos(a), cy + r * sin(a));
    }

    final shown = _preview == null || !items.contains(_preview) ? null : widget.options[_preview!];
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Text(widget.title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: headingFont, fontSize: 18 * k, fontWeight: FontWeight.w700, color: HubColors.gold, shadows: const [Shadow(blurRadius: 6)])),
          ),
          for (var n = 0; n < items.length; n++)
            Positioned(
              left: slot(n).dx - btn / 2,
              top: slot(n).dy - btn / 2,
              width: btn,
              height: btn,
              child: _button(s, items[n], btn, k),
            ),
          // Centro: nome e descrição da opção mostrada (ou a dica).
          Positioned(
            left: mid - r + btn / 2 + 4 * k,
            width: 2 * (r - btn / 2 - 4 * k),
            top: cy - r + btn / 2 + 4 * k,
            height: 2 * (r - btn / 2 - 4 * k),
            child: Center(
              child: shown == null
                  ? Text(items.isEmpty ? s.t('cond.noMatch') : (_touch ? s.t('radial.tapHint') : s.t('radial.clickHint')),
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 11 * k, color: HubColors.textMuted))
                  : SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(s.pick(shown.name),
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 13 * k, fontWeight: FontWeight.w800, color: HubColors.gold)),
                        SizedBox(height: 4 * k),
                        Text(s.pick(shown.description), textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5 * k)),
                        SizedBox(height: 4 * k),
                        Text(s.t('cond.tapAgain'), style: TextStyle(fontSize: 10 * k, color: HubColors.textMuted)),
                      ]),
                    ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: cy + r + btn / 2 + 6 * k,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _small(Icons.chevron_left, s.t('cond.prev'), page > 0 ? () => setState(() => _page = page - 1) : null, k, '${widget.keyPrefix}-prev'),
              SizedBox(width: 8 * k),
              _small(Icons.close, s.t('common.close'), () => widget.onPick(null), k, '${widget.keyPrefix}-close'),
              SizedBox(width: 8 * k),
              _small(Icons.chevron_right, s.t('cond.next'), page < pages - 1 ? () => setState(() => _page = page + 1) : null, k, '${widget.keyPrefix}-next'),
            ]),
          ),
          if (widget.search)
            Positioned(
              left: mid - 120 * k,
              width: 240 * k,
              top: cy + r + btn / 2 + 46 * k,
              child: Material(
                color: HubColors.panel.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(10 * k),
                child: TextField(
                  key: ValueKey('${widget.keyPrefix}-search'),
                  controller: _query,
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
        ]),
      ),
    );
  }

  Widget _button(AppStrings s, int i, double btn, double k) {
    final o = widget.options[i];
    final picked = i == _preview;
    final Widget inner = o.image != null
        // Arte do app (assets/...) ou imagem escolhida pelo jogador (arquivo).
        ? ClipOval(child: o.image!.startsWith('assets/') || kIsWeb
            ? Image.asset(o.image!, fit: BoxFit.cover, width: btn, height: btn, errorBuilder: (_, _, _) => Icon(o.icon ?? Icons.person, size: btn * 0.5))
            : Image.file(File(o.image!), fit: BoxFit.cover, width: btn, height: btn, errorBuilder: (_, _, _) => Icon(o.icon ?? Icons.person, size: btn * 0.5)))
        : o.badge != null
            ? Center(child: Text(o.badge!, style: TextStyle(fontSize: btn * 0.36, fontWeight: FontWeight.w900, color: HubColors.gold)))
            : Icon(o.icon ?? Icons.help_outline, size: btn * 0.5, color: HubColors.gold);
    final button = Material(
      key: ValueKey('${widget.keyPrefix}-$i'),
      color: HubColors.panel.withValues(alpha: 0.95),
      shape: CircleBorder(side: BorderSide(color: picked ? Colors.white : HubColors.gold.withValues(alpha: 0.75), width: (picked ? 2.5 : 1.5) * k)),
      elevation: 3,
      clipBehavior: Clip.antiAlias,
      child: InkWell(customBorder: const CircleBorder(), onTap: () => _tap(i), child: inner),
    );
    final label = s.pick(o.name);
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(
        child: _touch
            ? button
            : Tooltip(
                richMessage: TextSpan(children: [
                  TextSpan(text: label, style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (o.description != null) TextSpan(text: '\n${s.pick(o.description)}'),
                ]),
                waitDuration: const Duration(milliseconds: 250),
                child: button,
              ),
      ),
      // Nome embaixo do círculo (imagens não dizem o nome sozinhas).
      if (o.badge == null)
        Positioned(
          left: -14 * k,
          right: -14 * k,
          top: btn - 4 * k,
          child: IgnorePointer(
            child: Text(label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 9.5 * k, fontWeight: FontWeight.w700, color: Colors.white, shadows: const [Shadow(blurRadius: 4)])),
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
            child: Padding(padding: EdgeInsets.all(6 * k), child: Icon(icon, size: 20 * k, color: onTap == null ? HubColors.textMuted : HubColors.gold)),
          ),
        ),
      );
}

/// Grau em que a magia é conjurada (José, 30/12), no seletor central.
Future<int?> showSpellRankPicker(BuildContext context, String spell, List<int> ranks, {bool ranksModel = true}) {
  final s = context.strings;
  return showRadialPicker<int>(
    context,
    title: spell,
    search: false,
    keyPrefix: 'rank',
    options: [
      for (final r in ranks) RadialOption(r, name: s.t(ranksModel ? 'spell.rankN' : 'spell.levelN', {'n': '$r'}), badge: '$r'),
    ],
  );
}
