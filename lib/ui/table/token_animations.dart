import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Animações dos tokens no mapa (José, 27/12).
///
/// Arquivo próprio para editar e crescer: os números de cada animação estão
/// em [TokenAnimConfig] (durações, amplitudes, cores) e o desenho de cada
/// efeito é um pintor separado ([DustPainter], [BurrowHolePainter]). As
/// animações de ações e ataques entram aqui depois, no mesmo formato: um
/// estado em [TokenMotion] e um pintor.
///
/// Hoje:
/// - voo: o token balança de um lado para o outro, um pouco acima do chão,
///   com uma sombra embaixo;
/// - escavação: o token cava um buraco soltando poeira e some no chão (fica
///   um monte de terra); ao terminar, sai do solo com outra nuvem de poeira.
///   Na exploração ele cava, anda por baixo e sai no fim de cada movimento;
///   no combate fica embaixo da terra até o fim do turno (ou até trocar de
///   modo), ocultado (teste simples CD 5 para ser atingido);
/// - natação: nada muda no token;
/// - salto: o token pula seguindo o arco (sobe, cresce um pouco, a sombra
///   fica no chão) e solta poeira ao chegar.
class TokenAnimConfig {
  TokenAnimConfig._();

  // ------------------------------------------------------------------ Voo
  /// Tempo de um balanço completo (ida e volta).
  static const flyPeriod = Duration(milliseconds: 2600);

  /// Inclinação máxima do token para cada lado, em radianos.
  static const flyTilt = 0.07;

  /// Deslocamento lateral máximo, em fração do tamanho do token.
  static const flySway = 0.05;

  /// Altura do voo (quanto o token sobe), em fração do tamanho.
  static const flyLift = 0.14;

  /// Quanto a altura oscila no balanço, em fração do tamanho.
  static const flyBob = 0.03;

  /// Sombra: largura e altura em fração do token, e opacidade.
  static const flyShadowW = 0.75;
  static const flyShadowH = 0.22;
  static const flyShadowAlpha = 0.45;

  // ------------------------------------------------------------ Escavação
  /// Cavar (afundar no chão soltando poeira).
  static const burrowDig = Duration(milliseconds: 750);

  /// Sair do solo.
  static const burrowEmerge = Duration(milliseconds: 650);

  /// Viagem completa na exploração: cava, anda por baixo e sai. A posição
  /// do token só anda entre [tripMoveStart] e [tripMoveEnd] (frações).
  static const burrowTrip = Duration(milliseconds: 1500);
  static const tripMoveStart = 0.38;
  static const tripMoveEnd = 0.72;

  /// Tremida do token cavando (radianos).
  static const digShake = 0.12;

  /// Opacidade do token embaixo da terra para quem o controla (o mestre e o
  /// dono); os outros jogadores só veem o monte de terra.
  static const undergroundGhost = 0.3;

  /// Grãos de poeira de cada nuvem e cores.
  // ---------------------------------------------------------------- Salto
  /// Duração do arco (o token anda até a casa nesse tempo).
  static const jumpArc = Duration(milliseconds: 620);

  /// Duração total: arco + poeira da chegada.
  static const jumpTotal = Duration(milliseconds: 1000);

  /// Altura do pulo e quanto o token cresce no topo, em fração do tamanho.
  static const jumpLift = 0.55;
  static const jumpGrow = 0.18;

  static const dustGrains = 18;
  static const dustColor = Color(0xFFB08A5A);
  static const dustDark = Color(0xFF6B4E2E);
  static const holeColor = Color(0xFF2A1C10);
  static const moundColor = Color(0xFF7A5A36);
}

/// Curva da posição do token numa viagem escavando: parado enquanto cava,
/// anda por baixo da terra e para antes de sair.
const burrowTripCurve = Interval(TokenAnimConfig.tripMoveStart, TokenAnimConfig.tripMoveEnd, curve: Curves.easeInOut);

/// Envolve o desenho de um token e aplica a animação do modo de movimento.
///
/// [mode]: 'fly', 'burrow', 'swim', 'climb' ou null (andando).
/// [underground]: escavando e embaixo da terra até o fim do turno (combate).
/// [cell]: casa atual; mudar de casa escavando fora do combate faz a viagem
/// completa (cava, anda por baixo, sai).
/// [seeThrough]: quem vê o token embaixo da terra (mestre e dono).
class TokenMotion extends StatefulWidget {
  const TokenMotion({
    super.key,
    required this.child,
    required this.size,
    this.mode,
    this.underground = false,
    this.jumps = 0,
    this.cell,
    this.seeThrough = false,
  });

  final Widget child;
  final double size;
  final String? mode;
  final bool underground;

  /// Contador de saltos do token: mudou = pula.
  final int jumps;
  final Point<int>? cell;
  final bool seeThrough;

  @override
  State<TokenMotion> createState() => _TokenMotionState();
}

enum _Burrow { none, digging, under, emerging, trip }

class _TokenMotionState extends State<TokenMotion> with TickerProviderStateMixin {
  AnimationController? _fly;
  late final AnimationController _burrow = AnimationController(vsync: this);
  late final AnimationController _jump = AnimationController(vsync: this, duration: TokenAnimConfig.jumpTotal);
  _Burrow _phase = _Burrow.none;
  final _seed = Random().nextInt(1 << 20);

  bool get _flying => widget.mode == 'fly';

  @override
  void initState() {
    super.initState();
    _syncFly();
    // Já está embaixo da terra ao aparecer (abrir a mesa, outro jogador).
    if (widget.underground) _phase = _Burrow.under;
    _burrow.addStatusListener(_onBurrowStatus);
  }

  void _syncFly() {
    if (_flying && _fly == null) {
      _fly = AnimationController(vsync: this, duration: TokenAnimConfig.flyPeriod)..repeat();
    } else if (!_flying && _fly != null) {
      _fly!.dispose();
      _fly = null;
    }
  }

  void _play(_Burrow phase, Duration d) {
    setState(() => _phase = phase);
    _burrow
      ..duration = d
      ..forward(from: 0);
  }

  void _onBurrowStatus(AnimationStatus s) {
    if (s != AnimationStatus.completed || !mounted) return;
    setState(() => _phase = switch (_phase) {
          _Burrow.digging => _Burrow.under,
          _Burrow.under => _Burrow.under,
          _ => _Burrow.none,
        });
  }

  @override
  void didUpdateWidget(covariant TokenMotion old) {
    super.didUpdateWidget(old);
    _syncFly();
    if (widget.jumps != old.jumps) _jump.forward(from: 0);
    if (widget.underground && !old.underground) {
      _play(_Burrow.digging, TokenAnimConfig.burrowDig);
    } else if (!widget.underground && old.underground) {
      _play(_Burrow.emerging, TokenAnimConfig.burrowEmerge);
    } else if (!widget.underground &&
        widget.mode == 'burrow' &&
        old.cell != null &&
        widget.cell != null &&
        old.cell != widget.cell) {
      _play(_Burrow.trip, TokenAnimConfig.burrowTrip);
    }
  }

  @override
  void dispose() {
    _fly?.dispose();
    _burrow.dispose();
    _jump.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_phase == _Burrow.none && _fly == null && !_jump.isAnimating) return widget.child;
    return _animated(widget.child);
  }

  Widget _animated(Widget child) {
    final s = widget.size;
    return AnimatedBuilder(
      animation: Listenable.merge([_burrow, _jump, ?_fly]),
      builder: (context, child) {
        final layers = <Widget>[];
        var token = child!;
        // ------------------------------------------------------------ Voo
        if (_fly != null) {
          final a = _fly!.value * 2 * pi;
          final lift = s * (TokenAnimConfig.flyLift + TokenAnimConfig.flyBob * sin(a * 2));
          layers.add(Positioned(
            left: s * (1 - TokenAnimConfig.flyShadowW) / 2,
            width: s * TokenAnimConfig.flyShadowW,
            top: s * (0.92 - TokenAnimConfig.flyShadowH / 2),
            height: s * TokenAnimConfig.flyShadowH,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(Radius.elliptical(s, s * TokenAnimConfig.flyShadowH)),
                  color: Colors.black.withValues(alpha: TokenAnimConfig.flyShadowAlpha * (1 - 0.3 * lift / s)),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: s * 0.08)],
                ),
              ),
            ),
          ));
          token = Transform.translate(
            offset: Offset(s * TokenAnimConfig.flySway * sin(a), -lift),
            child: Transform.rotate(angle: TokenAnimConfig.flyTilt * sin(a), child: token),
          );
        }
        // ------------------------------------------------------ Escavação
        final (sink, hole, dust, hidden) = _burrowState();
        if (hole > 0) {
          layers.add(Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: BurrowHolePainter(hole, mound: _phase == _Burrow.under || hidden))),
          ));
        }
        if (sink > 0 || hidden) {
          final shake = _phase == _Burrow.digging || (_phase == _Burrow.trip && _burrow.value < TokenAnimConfig.tripMoveStart)
              ? TokenAnimConfig.digShake * sin(_burrow.value * 40) * (1 - sink)
              : 0.0;
          final opacity = hidden ? (widget.seeThrough ? TokenAnimConfig.undergroundGhost : 0.0) : 1.0;
          token = Opacity(
            opacity: opacity,
            child: ClipRect(
              clipper: _SinkClipper(hidden ? 0 : sink),
              child: Transform.translate(
                offset: Offset(0, s * 0.45 * (hidden ? 0 : sink)),
                child: Transform.rotate(angle: shake, child: Transform.scale(scale: hidden ? 1 : 1 - 0.35 * sink, child: token)),
              ),
            ),
          );
        }
        // ---------------------------------------------------------- Salto
        var landDust = 0.0;
        if (_jump.isAnimating) {
          final arcEnd = TokenAnimConfig.jumpArc.inMilliseconds / TokenAnimConfig.jumpTotal.inMilliseconds;
          final v = _jump.value;
          if (v < arcEnd) {
            final p = sin(pi * v / arcEnd);
            layers.add(Positioned(
              left: s * 0.15,
              width: s * 0.7,
              top: s * 0.82,
              height: s * 0.2,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.elliptical(s, s * 0.2)),
                    color: Colors.black.withValues(alpha: 0.4 * (1 - 0.5 * p)),
                  ),
                ),
              ),
            ));
            token = Transform.translate(
              offset: Offset(0, -s * TokenAnimConfig.jumpLift * p),
              child: Transform.scale(scale: 1 + TokenAnimConfig.jumpGrow * p, child: token),
            );
          } else {
            landDust = (v - arcEnd) / (1 - arcEnd);
          }
        }
        layers.add(token);
        if (dust > 0) {
          layers.add(Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: DustPainter(dust, seed: _seed)))));
        }
        if (landDust > 0) {
          layers.add(Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: DustPainter(landDust, seed: _seed + widget.jumps)))));
        }
        return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: layers);
      },
      child: child,
    );
  }

  /// (afundado 0-1, buraco 0-1, nuvem de poeira 0-1 (progresso), embaixo).
  (double, double, double, bool) _burrowState() {
    final v = _burrow.value;
    switch (_phase) {
      case _Burrow.none:
        return (0, 0, 0, false);
      case _Burrow.under:
        return (0, 1, 0, true);
      case _Burrow.digging:
        return (Curves.easeIn.transform(v), min(1, v * 2), v, false);
      case _Burrow.emerging:
        final up = Curves.easeOutBack.transform(v).clamp(0.0, 1.1);
        return ((1 - up).clamp(0.0, 1.0), 1 - v, v, false);
      case _Burrow.trip:
        const a = TokenAnimConfig.tripMoveStart, b = TokenAnimConfig.tripMoveEnd;
        if (v < a) {
          final p = v / a;
          return (Curves.easeIn.transform(p), min(1, p * 2), p, false);
        }
        if (v < b) return (0, 1, 0, true);
        final p = (v - b) / (1 - b);
        return ((1 - Curves.easeOutBack.transform(p)).clamp(0.0, 1.0), 1 - p, p, false);
    }
  }
}

/// Corta a parte do token que já entrou no chão (a borda de baixo sobe).
class _SinkClipper extends CustomClipper<Rect> {
  _SinkClipper(this.sink);
  final double sink;

  /// Linha do chão (borda do buraco), em fração da altura do token.
  static const ground = 0.78;

  @override
  Rect getClip(Size size) {
    // Antes de afundar não corta nada; afundando, corta na linha do chão.
    final bottom = sink <= 0 ? size.height * 2 : size.height * (ground + (1 - min(1.0, sink * 3)) * 0.8);
    return Rect.fromLTRB(-size.width, -size.height, size.width * 2, bottom);
  }

  @override
  bool shouldReclip(_SinkClipper old) => old.sink != sink;
}

/// Buraco (ao cavar e ao sair) ou monte de terra (embaixo do chão).
class BurrowHolePainter extends CustomPainter {
  BurrowHolePainter(this.t, {this.mound = false});

  /// Tamanho do buraco 0-1.
  final double t;
  final bool mound;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final w = size.width * 0.9 * t, h = size.height * 0.42 * t;
    if (w <= 0) return;
    final oval = Rect.fromCenter(center: c + Offset(0, size.height * 0.22), width: w, height: h);
    if (mound) {
      // Monte de terra: elipse marrom com sombra e torrões.
      canvas.drawOval(oval.shift(Offset(0, h * 0.12)), Paint()..color = Colors.black38);
      canvas.drawOval(oval, Paint()..color = TokenAnimConfig.moundColor);
      final rnd = Random(7);
      final clod = Paint()..color = TokenAnimConfig.dustDark;
      for (var i = 0; i < 9; i++) {
        final a = rnd.nextDouble() * 2 * pi, r = rnd.nextDouble() * 0.38;
        canvas.drawCircle(oval.center + Offset(cos(a) * w * r, sin(a) * h * r), size.width * 0.035, clod);
      }
      canvas.drawOval(oval.deflate(w * 0.18), Paint()..color = TokenAnimConfig.holeColor.withValues(alpha: 0.55));
      return;
    }
    canvas.drawOval(oval.inflate(w * 0.06), Paint()..color = TokenAnimConfig.dustDark.withValues(alpha: 0.8));
    canvas.drawOval(oval, Paint()..color = TokenAnimConfig.holeColor);
  }

  @override
  bool shouldRepaint(BurrowHolePainter old) => old.t != t || old.mound != mound;
}

/// Nuvem de poeira saindo do buraco: grãos voam para fora e somem.
class DustPainter extends CustomPainter {
  DustPainter(this.t, {this.seed = 0});

  /// Progresso da nuvem 0-1.
  final double t;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final rnd = Random(seed);
    final base = size.center(Offset(0, size.height * 0.22));
    final fade = (1 - t) * (t < 0.15 ? t / 0.15 : 1);
    for (var i = 0; i < TokenAnimConfig.dustGrains; i++) {
      final a = -pi * rnd.nextDouble(); // para cima e para os lados
      final speed = 0.35 + rnd.nextDouble() * 0.5;
      final d = size.width * speed * Curves.easeOut.transform(t);
      final p = base + Offset(cos(a) * d * 1.2, sin(a) * d * 0.8 + size.height * 0.25 * t * t);
      final r = size.width * (0.04 + rnd.nextDouble() * 0.06) * (1 + t);
      final color = (i.isEven ? TokenAnimConfig.dustColor : TokenAnimConfig.dustDark).withValues(alpha: 0.75 * fade);
      canvas.drawCircle(p, r, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(DustPainter old) => old.t != t;
}
