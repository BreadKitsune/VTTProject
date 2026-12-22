import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/frame_stats.dart';

import '../../core/l10n.dart';
import '../../rules/rules_engine.dart' show TableMode;
import '../theme.dart';

/// Batida comum dos relógios de turno (~30 quadros por segundo). Usa um
/// Timer, não um Ticker: continua rodando mesmo sem nada mudar na mesa.
class ClockTick extends ChangeNotifier {
  ClockTick._();
  static final instance = ClockTick._();
  Timer? _timer;
  int _listeners = 0;
  int _mode = -1; // limite de FPS em uso (0 = quadros do monitor)

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_listeners++ == 0) _start();
  }

  void _start() {
    _stop();
    _mode = FrameCap.fps;
    // Batida pelo relógio no limite escolhido; sem limite, na taxa do
    // monitor (os quadros saem sempre no VSync).
    _timer = Timer.periodic(FrameCap.beat, (_) => _beat());
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _beat() {
    // Limite trocado nas configurações: troca o compasso.
    if (FrameCap.fps != _mode) return _start();
    // Janela minimizada/escondida: nada na tela, nada a animar.
    final s = WidgetsBinding.instance.lifecycleState;
    if (s == AppLifecycleState.hidden || s == AppLifecycleState.paused) return;
    notifyListeners();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (--_listeners <= 0) {
      _listeners = 0;
      _stop();
    }
  }
}

/// Relógio de turno. Na exploração gira sem parar e completa uma volta a
/// cada 6 s (relógio do sistema, igual para mestre e jogadores, no compasso
/// das patrulhas). Em turnos/combate mostra a rodada, de quem é a vez e um
/// anel com um pedaço por participante.
class TurnClock extends StatelessWidget {
  const TurnClock({super.key, required this.mode, this.combat, this.characterName, this.size = 88});
  final TableMode mode;
  final Map<String, dynamic>? combat;
  final String? characterName;
  final double size;

  /// Duração de uma volta (um turno de exploração).
  static const period = Duration(seconds: 6);

  static bool _paused = false;
  static double _frozen = 0;

  /// Tempo parado (mestre no modo de edição): o relógio congela, as
  /// patrulhas e a volta das ações da exploração esperam.
  static bool get paused => _paused;
  static set paused(bool v) {
    if (v == _paused) return;
    if (v) _frozen = phase();
    _paused = v;
  }

  /// Fração da volta atual pelo relógio do sistema (0 a 1).
  static double phase() => _paused
      ? _frozen
      : (DateTime.now().millisecondsSinceEpoch % period.inMilliseconds) / period.inMilliseconds;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final explore = mode == TableMode.exploration;
    final order = ((combat?['order'] as List?) ?? const []).whereType<Map>().toList();
    final cur = order.isEmpty ? 0 : ((combat?['current'] as int?) ?? 0).clamp(0, order.length - 1);
    final current = order.isEmpty ? null : order[cur];
    final round = (combat?['round'] as int?) ?? 1;
    final mine = current != null && characterName != null && '${current['name']}' == characterName;
    final small = size < 80;
    return Tooltip(
      message: _paused
          ? s.t('clock.paused')
          : explore
          ? s.t('clock.exploreHint')
          : s.t('clock.combatHint', {'round': '$round', 'name': '${current?['name'] ?? '—'}'}),
      child: RepaintBoundary(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _ClockPainter(
              explore: explore,
              segments: order.length,
              current: cur,
              mine: mine,
            ),
            child: Center(
              child: explore
                  ? Icon(_paused ? Icons.pause : Icons.explore, color: HubColors.gold, size: size * 0.3)
                  : Padding(
                      padding: EdgeInsets.all(size * 0.2),
                      // Nome longo em relógio pequeno (hotbar): encolhe em vez de vazar.
                      child: FittedBox(fit: BoxFit.scaleDown, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: size * 0.6), child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(s.t('clock.round', {'n': '$round'}),
                            style: TextStyle(fontSize: small ? 9 : 11, color: HubColors.textMuted)),
                        Text(mine ? s.t('clock.yourTurn') : '${current?['name'] ?? '—'}',
                            maxLines: small ? 1 : 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: small ? 10 : 12,
                                fontWeight: FontWeight.w800,
                                color: mine ? const Color(0xFF4CD964) : null)),
                      ]))),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClockPainter extends CustomPainter {
  _ClockPainter({required this.explore, required this.segments, required this.current, required this.mine})
      : super(repaint: ClockTick.instance);

  final bool explore;
  final int segments;
  final int current;
  final bool mine;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final ms = DateTime.now().millisecondsSinceEpoch;
    final phase = TurnClock.phase();
    const top = -pi / 2;

    // Mostrador.
    canvas.drawCircle(c, r - 1, Paint()..color = Colors.black.withValues(alpha: 0.55));
    canvas.drawCircle(
        c,
        r * 0.8,
        Paint()
          ..shader = RadialGradient(colors: [HubColors.panelLight, HubColors.panel])
              .createShader(Rect.fromCircle(center: c, radius: r * 0.8)));
    canvas.drawCircle(
        c,
        r * 0.8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = HubColors.gold.withValues(alpha: 0.55));
    final ringR = r * 0.9;
    final ringW = r * 0.13;

    if (explore) {
      // Anel que enche em 6 s, com brilho na ponta e 6 marcas (1 por segundo).
      final rect = Rect.fromCircle(center: c, radius: ringR);
      canvas.drawCircle(
          c,
          ringR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = ringW
            ..color = Colors.white.withValues(alpha: 0.08));
      final sweep = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ringW
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: pi * 2,
          colors: const [Color(0xFF8A6A2A), HubColors.gold, Color(0xFFFFF1B8)],
          stops: const [0, 0.85, 1],
          transform: const GradientRotation(top),
        ).createShader(rect);
      canvas.drawArc(rect, top, max(0.02, phase * pi * 2), false, sweep);
      final tip = c + Offset(cos(top + phase * pi * 2), sin(top + phase * pi * 2)) * ringR;
      canvas.drawCircle(tip, ringW * 0.9, Paint()..color = const Color(0xFFFFF1B8).withValues(alpha: 0.35));
      canvas.drawCircle(tip, ringW * 0.45, Paint()..color = Colors.white);
      final second = (phase * 6).floor();
      for (var i = 0; i < 6; i++) {
        final a = top + i * pi / 3;
        final dir = Offset(cos(a), sin(a));
        canvas.drawLine(
          c + dir * r * 0.66,
          c + dir * r * 0.76,
          Paint()
            ..strokeWidth = 2.5
            ..strokeCap = StrokeCap.round
            ..color = i <= second ? HubColors.gold : Colors.white24,
        );
      }
      // Ponteiro.
      final hand = c + Offset(cos(top + phase * pi * 2), sin(top + phase * pi * 2)) * r * 0.6;
      canvas.drawLine(
          c,
          hand,
          Paint()
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..color = HubColors.gold.withValues(alpha: 0.85));
      canvas.drawCircle(c, 3, Paint()..color = HubColors.gold);
      // Virada da volta: um pulso que se espalha.
      if (phase < 0.15) {
        final t = phase / 0.15;
        canvas.drawCircle(
            c,
            ringR + t * r * 0.25,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3 * (1 - t)
              ..color = Colors.white.withValues(alpha: 0.8 * (1 - t)));
      }
      return;
    }

    // Turnos/combate: um pedaço do anel por participante.
    final n = max(1, segments);
    const gap = 0.08;
    final seg = pi * 2 / n;
    final rect = Rect.fromCircle(center: c, radius: ringR);
    final pulse = 0.5 + 0.5 * sin(ms / 220);
    for (var i = 0; i < n; i++) {
      final active = i == current && segments > 0;
      final color = active
          ? (mine ? const Color(0xFF4CD964) : HubColors.ember)
          : (i < current ? Colors.white.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.12));
      final start = top + i * seg + (n > 1 ? gap / 2 : 0);
      final sweepA = seg - (n > 1 ? gap : 0);
      if (active) {
        canvas.drawArc(
            rect,
            start,
            sweepA,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = ringW * 2
              ..color = color.withValues(alpha: 0.25 * pulse));
      }
      canvas.drawArc(
          rect,
          start,
          sweepA,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = ringW
            ..strokeCap = StrokeCap.butt
            ..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _ClockPainter old) =>
      old.explore != explore || old.segments != segments || old.current != current || old.mine != mine;
}
