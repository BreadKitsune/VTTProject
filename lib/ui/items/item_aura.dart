import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/item_tier.dart';
import '../theme.dart';
import 'item_editor.dart' show itemIcon;
import 'item_icons.dart';

/// Quem está olhando os itens nesta tela (a campanha define ao abrir).
/// O mestre vê tudo; o jogador vê "não identificado" nos itens escondidos.
abstract final class ItemView {
  static bool isDm = true;

  /// Sistema da campanha aberta (ícones padrão dos itens do SF2e).
  static String? system;

  /// Auras animadas (desligadas nos testes, que esperam a tela parar).
  static bool animate = !Platform.environment.containsKey('FLUTTER_TEST');
}

/// Cor do tier (null: comum, sem aura).
Color? tierColor(int tier) => switch (tier) {
      tierCursed => const Color(0xFF6B1FA8),
      1 => const Color(0xFFF4F4F4),
      2 => const Color(0xFFFFD54A),
      3 => const Color(0xFFB466FF),
      4 => const Color(0xFF4FA3FF),
      5 => const Color(0xFFFF4A4A),
      _ => null,
    };

const _rainbow = [Color(0xFFFF4A4A), Color(0xFFFFD54A), Color(0xFFF4F4F4), Color(0xFF4FA3FF), Color(0xFFB466FF), Color(0xFFFF4A4A)];

/// Nome que quem olha pode ver.
String shownItemName(AppStrings s, Map item) => hiddenFor(item, isDm: ItemView.isDm)
    ? s.t('item.unidentifiedName', {'kind': s.t('item.kind.${item['kind'] ?? 'gear'}')})
    : '${item['name']}';

/// Ícone próprio do item (`item['icon']`: asset do app ou arquivo) ou o do
/// pacote do sistema (SF2e), por cima do ícone genérico. Item não
/// identificado para o jogador não mostra o do pacote (entregaria o que é).
/// Imagem importada pelo mestre no assistente de itens (PNG pequeno em
/// base64 dentro do item: vai para todos junto com o item). Decodificada uma vez.
final _iconBytes = <String, Uint8List>{};

Uint8List? itemIconBytes(Map item) {
  final data = item['iconData'];
  if (data is! String || data.isEmpty) return null;
  return _iconBytes.putIfAbsent(data, () => base64Decode(data));
}

Widget? customItemIcon(Map item, double size) {
  final bytes = itemIconBytes(item);
  if (bytes != null) {
    return SizedBox(width: size, height: size, child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()));
  }
  final own = item['icon'];
  final path = own is String && own.isNotEmpty
      ? own
      : (hiddenFor(item, isDm: ItemView.isDm) ? null : defaultItemIconPath(item, system: ItemView.system));
  if (path == null) return null;
  final img = path.startsWith('assets/')
      ? Image.asset(path, width: size, height: size, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink())
      : Image.file(File(path), width: size, height: size, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink());
  return SizedBox(width: size, height: size, child: img);
}

/// Lâmpada brilhando no canto de cima à esquerda: fonte de luz acesa.
class LitBadge extends StatelessWidget {
  const LitBadge({super.key, required this.lit, required this.child, this.size = 12});
  final bool lit;
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (!lit) return child;
    return Stack(clipBehavior: Clip.none, children: [
      child,
      Positioned(
        left: -size * 0.35,
        top: -size * 0.35,
        child: Icon(Icons.lightbulb, size: size, color: const Color(0xFFFFE27A), shadows: const [
          Shadow(color: Color(0xFFFFC23A), blurRadius: 8),
          Shadow(color: Color(0xFFFFC23A), blurRadius: 3),
        ]),
      ),
    ]);
  }
}

/// Ícone do item: o próprio/do pacote, senão o genérico pelo tipo.
Widget itemIconWidget(Map item, {double size = 24, Color color = HubColors.gold}) =>
    customItemIcon(item, size) ?? Icon(itemIcon(Map<String, dynamic>.from(item)), color: color, size: size);

/// Aura do tier atrás do ícone: sai do centro e se expande. Não identificado:
/// passa por todas as cores. Comum: nada.
class ItemAura extends StatefulWidget {
  const ItemAura({super.key, required this.item, required this.size});
  final Map item;
  final double size;

  @override
  State<ItemAura> createState() => _ItemAuraState();
}

class _ItemAuraState extends State<ItemAura> with SingleTickerProviderStateMixin {
  AnimationController? _ctl;

  bool get _rainbowMode => hiddenFor(widget.item, isDm: ItemView.isDm);
  Color? get _color => tierColor(itemTier(widget.item));
  bool get _shown => _rainbowMode || _color != null;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(ItemAura old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_shown && ItemView.animate) {
      _ctl ??= AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
    } else {
      _ctl?.dispose();
      _ctl = null;
    }
  }

  @override
  void dispose() {
    _ctl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    final ctl = _ctl;
    final painter = ctl == null
        ? _AuraPainter(t: 0.55, color: _color, rainbow: _rainbowMode)
        : null;
    return IgnorePointer(
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: ctl == null
              ? CustomPaint(painter: painter)
              : AnimatedBuilder(
                  animation: ctl,
                  builder: (_, _) => CustomPaint(painter: _AuraPainter(t: ctl.value, color: _color, rainbow: _rainbowMode)),
                ),
        ),
      ),
    );
  }
}

class _AuraPainter extends CustomPainter {
  _AuraPainter({required this.t, required this.color, required this.rainbow});
  final double t;
  final Color? color;
  final bool rainbow;

  Color _at(double k) {
    final x = (k % 1) * (_rainbow.length - 1);
    final i = x.floor();
    return Color.lerp(_rainbow[i], _rainbow[i + 1], x - i)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;
    final base = rainbow ? _at(t) : color!;
    // Brilho fixo no centro + duas ondas que saem e somem na borda.
    canvas.drawCircle(
        c,
        maxR * 0.62,
        Paint()
          ..shader = RadialGradient(colors: [base.withValues(alpha: 0.42), base.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: maxR * 0.62)));
    for (final phase in const [0.0, 0.5]) {
      final k = (t + phase) % 1;
      final r = maxR * (0.25 + 0.75 * k);
      final a = (1 - k) * 0.7;
      final col = rainbow ? _at(t + phase) : base;
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.2, maxR * 0.08 * (1 - k))
            ..color = col.withValues(alpha: a));
    }
  }

  @override
  bool shouldRepaint(_AuraPainter old) => old.t != t || old.color != color || old.rainbow != rainbow;
}

/// Descrição para quem olha: o jogador não vê a de um item não identificado.
String itemDetailsFor(AppStrings s, Map item, String Function() full) =>
    hiddenFor(item, isDm: ItemView.isDm) ? s.t('item.unidentifiedHint') : full();

/// Mestre: escolhe o tier do item (`(null,)` volta ao automático).
Future<(int?,)?> pickItemTier(BuildContext context, Map item) {
  final s = context.strings;
  final auto = autoTier(item);
  return showDialog<(int?,)>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(s.t('item.tierTitle')),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, (null,)),
          child: Text(s.t('item.tierAuto', {'tier': s.t(tierKey(auto))}),
              style: TextStyle(fontWeight: item['tier'] == null ? FontWeight.w800 : null)),
        ),
        for (var t = tierMin; t <= tierMax; t++)
          SimpleDialogOption(
            key: ValueKey('tier-$t'),
            onPressed: () => Navigator.pop(ctx, (t,)),
            child: Row(children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tierColor(t) ?? Colors.transparent,
                  border: Border.all(color: Colors.white38),
                ),
              ),
              const SizedBox(width: 10),
              Text(s.t(tierKey(t)), style: TextStyle(fontWeight: item['tier'] == t ? FontWeight.w800 : null)),
            ]),
          ),
      ],
    ),
  );
}
