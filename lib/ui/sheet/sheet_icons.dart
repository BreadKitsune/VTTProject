import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'sheet_style.dart';

/// Título de seção no estilo do sistema (faixa, linha ou o do app).
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final skin = SheetStyle.of(context);
    final p = skin.palette;
    final label = skin.titleUpper ? text.toUpperCase() : text;
    switch (skin.titleStyle) {
      case SheetTitleStyle.plain:
        return SectionTitle(text);
      case SheetTitleStyle.band:
        return Container(
          margin: const EdgeInsets.only(top: 16, bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: p.header,
            border: Border(bottom: BorderSide(color: p.accent, width: 3)),
          ),
          child: Text(label,
              style: TextStyle(fontFamily: skin.titleFont, fontWeight: FontWeight.w800, letterSpacing: 1.6, fontSize: 13, color: p.headerInk)),
        );
      case SheetTitleStyle.rule:
        return Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          // Título longo quebra linha no celular em vez de estourar.
          child: Row(children: [
            Flexible(
              child: Text(label,
                  style: TextStyle(fontFamily: skin.titleFont, fontWeight: FontWeight.w700, letterSpacing: 1.2, fontSize: 16, color: p.headerInk)),
            ),
            const SizedBox(width: 6),
            Expanded(child: Container(height: 3, color: p.header)),
          ]),
        );
    }
  }
}

/// Proficiência em caixinhas com a letra do grau (T/E/M/L), marcadas até o
/// grau atual.
class RankBoxes extends StatelessWidget {
  const RankBoxes({super.key, required this.rank, required this.letters});
  final int rank;

  /// Letras dos graus acima de destreinado, em ordem.
  final List<String> letters;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < letters.length; i++)
        Container(
          width: 14,
          height: 15,
          margin: const EdgeInsets.only(right: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: i < rank ? p.accent : p.field,
            border: Border.all(color: p.accent, width: 1.2),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Text(letters[i],
              style: TextStyle(fontSize: 9, height: 1, fontWeight: FontWeight.w800, color: i < rank ? (p.dark ? p.bg : Colors.white) : p.inkMuted)),
        ),
    ]);
  }
}

/// Letras dos graus (a inicial do nome em inglês): T, E, M, L.
List<String> rankLetters(List<Object?> names) => [
      for (final n in names.skip(1))
        (n is Map ? '${n['en'] ?? n.values.first}' : '$n').trim().characters.firstOrNull?.toUpperCase() ?? '?',
    ];

// ---------------------------------------------------------------- Ícones desenhados

/// Desenha um ícone das fichas (caminho em uma caixa de 1×1).
class _ShapePainter extends CustomPainter {
  _ShapePainter(this.path, {required this.fill, required this.stroke, this.strokeWidth = 2});
  final Path Function(Size) path;
  final Color? fill;
  final Color stroke;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final p = path(size);
    if (fill != null) canvas.drawPath(p, Paint()..color = fill!);
    canvas.drawPath(
        p,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_ShapePainter old) => old.fill != fill || old.stroke != stroke;
}

/// Forma com conteúdo no meio.
class SheetShape extends StatelessWidget {
  const SheetShape({
    super.key,
    required this.path,
    required this.size,
    this.fill,
    required this.stroke,
    this.strokeWidth = 2,
    this.child,
    this.childAlignment = Alignment.center,
  });

  final Path Function(Size) path;
  final Size size;
  final Color? fill;
  final Color stroke;
  final double strokeWidth;
  final Widget? child;
  final Alignment childAlignment;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
        size: size,
        child: CustomPaint(
          painter: _ShapePainter(path, fill: fill, stroke: stroke, strokeWidth: strokeWidth),
          child: child == null ? null : Align(alignment: childAlignment, child: child),
        ),
      );
}

/// Caminhos das formas das fichas.
abstract final class SheetPaths {
  /// Escudo com fita embaixo (CA do Pathfinder).
  static Path shieldRibbon(Size s) {
    final w = s.width, h = s.height;
    final shield = Path()
      ..moveTo(w * .5, h * .02)
      ..quadraticBezierTo(w * .78, h * .12, w * .95, h * .1)
      ..lineTo(w * .95, h * .5)
      ..quadraticBezierTo(w * .92, h * .82, w * .5, h * .98)
      ..quadraticBezierTo(w * .08, h * .82, w * .05, h * .5)
      ..lineTo(w * .05, h * .1)
      ..quadraticBezierTo(w * .22, h * .12, w * .5, h * .02)
      ..close();
    final ribbon = Path()
      ..moveTo(0, h * .62)
      ..lineTo(w, h * .62)
      ..lineTo(w * .92, h * .7)
      ..lineTo(w, h * .78)
      ..lineTo(0, h * .78)
      ..lineTo(w * .08, h * .7)
      ..close();
    return Path.combine(PathOperation.union, shield, ribbon);
  }

  /// Camiseta (CA do Starfinder).
  static Path shirt(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(w * .36, h * .06)
      ..quadraticBezierTo(w * .5, h * .18, w * .64, h * .06)
      ..lineTo(w * .97, h * .24)
      ..lineTo(w * .86, h * .46)
      ..lineTo(w * .76, h * .41)
      ..lineTo(w * .76, h * .96)
      ..lineTo(w * .24, h * .96)
      ..lineTo(w * .24, h * .41)
      ..lineTo(w * .14, h * .46)
      ..lineTo(w * .03, h * .24)
      ..close();
  }

  /// Estrela de quatro pontas (nível do Starfinder).
  static Path star4(Size s) {
    final w = s.width, h = s.height, cx = w / 2, cy = h / 2;
    return Path()
      ..moveTo(cx, 0)
      ..quadraticBezierTo(cx + w * .1, cy - h * .1, w, cy)
      ..quadraticBezierTo(cx + w * .1, cy + h * .1, cx, h)
      ..quadraticBezierTo(cx - w * .1, cy + h * .1, 0, cy)
      ..quadraticBezierTo(cx - w * .1, cy - h * .1, cx, 0)
      ..close();
  }

  /// Seta larga (deslocamento do Starfinder).
  static Path wideArrow(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(0, h * .28)
      ..lineTo(w * .62, h * .28)
      ..lineTo(w * .62, 0)
      ..lineTo(w, h * .5)
      ..lineTo(w * .62, h)
      ..lineTo(w * .62, h * .72)
      ..lineTo(0, h * .72)
      ..close();
  }

  /// Caveira (Morrendo no Starfinder).
  static Path skull(Size s) {
    final w = s.width, h = s.height;
    final head = Path()..addOval(Rect.fromLTWH(w * .08, 0, w * .84, h * .78));
    final jaw = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * .26, h * .6, w * .48, h * .38), Radius.circular(w * .08)));
    final eyes = Path()
      ..addOval(Rect.fromLTWH(w * .22, h * .3, w * .2, h * .2))
      ..addOval(Rect.fromLTWH(w * .58, h * .3, w * .2, h * .2));
    return Path.combine(PathOperation.difference, Path.combine(PathOperation.union, head, jaw), eyes);
  }

  /// Moldura do golpe corpo a corpo (asas).
  static Path meleeFrame(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(w * .3, h * .08)
      ..lineTo(w * .7, h * .08)
      ..lineTo(w * .78, 0)
      ..lineTo(w * .84, h * .2)
      ..lineTo(w, h * .32)
      ..lineTo(w * .88, h * .5)
      ..lineTo(w, h * .68)
      ..lineTo(w * .84, h * .8)
      ..lineTo(w * .7, h * .92)
      ..lineTo(w * .3, h * .92)
      ..lineTo(w * .16, h * .8)
      ..lineTo(0, h * .68)
      ..lineTo(w * .12, h * .5)
      ..lineTo(0, h * .32)
      ..lineTo(w * .16, h * .2)
      ..lineTo(w * .22, 0)
      ..close();
  }

  /// Moldura do golpe à distância (torre com ameias).
  static Path rangedFrame(Size s) {
    final w = s.width, h = s.height;
    final p = Path()..moveTo(w * .06, h);
    p.lineTo(w * .06, h * .1);
    const notches = 3;
    final step = (w * .88) / (notches * 2 - 1);
    var x = w * .06;
    for (var i = 0; i < notches * 2 - 1; i++) {
      final up = i.isEven;
      p.lineTo(x, up ? 0 : h * .14);
      x += step;
      p.lineTo(x, up ? 0 : h * .14);
      if (i < notches * 2 - 2) p.lineTo(x, up ? h * .14 : 0);
    }
    p
      ..lineTo(w * .94, h)
      ..close();
    return p;
  }
}

/// Selo da CA no estilo do sistema.
class SheetAcBadge extends StatelessWidget {
  const SheetAcBadge({super.key, required this.ac, required this.label, this.scale = 1});
  final int ac;
  final String label;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final skin = SheetStyle.of(context);
    final p = skin.palette;
    final value = Text('$ac', style: TextStyle(fontFamily: headingFont, fontSize: 20 * scale, fontWeight: FontWeight.w900, height: 1));
    final small = TextStyle(fontSize: 8 * scale, fontWeight: FontWeight.w800, height: 1, letterSpacing: .5);
    switch (skin.acIcon) {
      case SheetAcIcon.shield:
        return SizedBox(
          width: 46 * scale,
          height: 50 * scale,
          child: Stack(alignment: Alignment.center, children: [
            Icon(Icons.shield, size: 50 * scale, color: HubColors.goldDeep),
            Padding(
              padding: EdgeInsets.only(bottom: 4 * scale),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: small.copyWith(color: Colors.black)),
                DefaultTextStyle.merge(style: const TextStyle(color: Colors.black), child: value),
              ]),
            ),
          ]),
        );
      case SheetAcIcon.shieldRibbon:
        return SheetShape(
          path: SheetPaths.shieldRibbon,
          size: Size(50 * scale, 56 * scale),
          fill: p.accentDeep,
          stroke: p.accentDeep,
          childAlignment: const Alignment(0, -.25),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: small.copyWith(color: Colors.white)),
            DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: value),
          ]),
        );
      case SheetAcIcon.shirt:
        return SheetShape(
          path: SheetPaths.shirt,
          size: Size(54 * scale, 50 * scale),
          fill: p.surface,
          stroke: p.accent,
          strokeWidth: 2.4,
          childAlignment: const Alignment(0, .35),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: small.copyWith(color: p.accent)),
            DefaultTextStyle.merge(style: TextStyle(color: p.ink), child: value),
          ]),
        );
    }
  }
}

/// Selo do nível no estilo do sistema.
class SheetLevelBadge extends StatelessWidget {
  const SheetLevelBadge({super.key, required this.level, required this.label});
  final int level;
  final String label;

  @override
  Widget build(BuildContext context) {
    final skin = SheetStyle.of(context);
    final p = skin.palette;
    switch (skin.levelIcon) {
      case SheetLevelIcon.pill:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: HubColors.goldDeep, borderRadius: BorderRadius.circular(20)),
          child: Text(label, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
        );
      case SheetLevelIcon.banner:
        return Container(
          width: 58,
          decoration: BoxDecoration(color: p.field, border: Border.all(color: p.accent, width: 2)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: double.infinity,
              color: p.header,
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(label.replaceAll(RegExp(r'\s*\d+$'), '').toUpperCase(),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(fontFamily: headingFont, fontSize: 9, fontWeight: FontWeight.w800, color: p.headerInk)),
            ),
            Text('$level', style: TextStyle(fontFamily: headingFont, fontSize: 20, fontWeight: FontWeight.w900, color: p.ink, height: 1.3)),
          ]),
        );
      case SheetLevelIcon.star:
        return Tooltip(
          message: label,
          child: SheetShape(
            path: SheetPaths.star4,
            size: const Size(54, 54),
            fill: p.surface,
            stroke: p.accent,
            strokeWidth: 2.6,
            child: Text('$level', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.dark ? p.accent : p.accentDeep)),
          ),
        );
    }
  }
}

/// Morrendo: uma marca por ponto até o limite (caveiras no Starfinder).
class DyingMarks extends StatelessWidget {
  const DyingMarks({super.key, required this.value, required this.max});
  final int value;
  final int max;

  @override
  Widget build(BuildContext context) {
    final skin = SheetStyle.of(context);
    final p = skin.palette;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 1; i <= max; i++)
        Padding(
          padding: const EdgeInsets.only(right: 3),
          child: skin.dyingIcon == SheetDyingIcon.skull
              ? SheetShape(
                  path: SheetPaths.skull,
                  size: const Size(14, 15),
                  fill: i <= value ? p.danger : p.surface,
                  stroke: i <= value ? p.danger : p.inkMuted,
                  strokeWidth: 1.2,
                )
              : Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i <= value ? p.danger : Colors.transparent,
                    border: Border.all(color: i <= value ? p.danger : p.inkMuted),
                  ),
                ),
        ),
    ]);
  }
}

/// Moldura do bônus de ataque de um golpe.
class StrikeFrame extends StatelessWidget {
  const StrikeFrame({super.key, required this.ranged, required this.text});
  final bool ranged;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SheetShape(
      path: ranged ? SheetPaths.rangedFrame : SheetPaths.meleeFrame,
      size: ranged ? const Size(46, 44) : const Size(64, 40),
      fill: p.field,
      stroke: p.accent,
      strokeWidth: 2.6,
      childAlignment: ranged ? const Alignment(0, .25) : Alignment.center,
      child: Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: p.ink)),
    );
  }
}

/// Valor ao lado da seta larga (deslocamento).
class SpeedArrow extends StatelessWidget {
  const SpeedArrow({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SheetShape(
      path: SheetPaths.wideArrow,
      size: const Size(84, 40),
      fill: p.surface,
      stroke: p.accent,
      strokeWidth: 2.4,
      childAlignment: const Alignment(-.3, 0),
      child: Text(text, maxLines: 1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: p.ink)),
    );
  }
}

