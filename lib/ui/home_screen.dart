import '../core/settings.dart';
import 'game_settings_panel.dart';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/last_server.dart';
import '../core/app_version.dart';
import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../core/platform.dart';
import 'start_game_screen.dart';
import 'join_game_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'update_dialog.dart';
import 'widgets/arcane_background.dart';
import 'widgets/confirm.dart';
import 'widgets/hub_widgets.dart';

/// Linha do tempo da introdução, em milissegundos.
/// Mexa aqui para ajustar o ritmo da abertura.
class IntroTiming {
  static const total = 5400.0;
  static const blackUntil = 500.0; // tela preta
  static const flash1 = (500.0, 600.0); // 1º flash (0,1 s)
  static const flash2 = (650.0, 750.0); // 2º flash (0,1 s)
  static const titlePunch = (750.0, 1500.0); // título "bate" na tela
  static const move = (2500.0, 4300.0); // título encolhe e sobe
  static const menu = (3900.0, 5000.0); // menu aparece
  static const musicFade = (500.0, 3200.0);
  static const blurStart = 24.0; // desfoque do fundo atrás do título
  // Sem desfoque no fim: desfocar o fundo animado a cada quadro pesava
  // muito (principalmente no Linux) enquanto o menu ficava aberto.
  static const blurEnd = 0.0; // desfoque final do menu
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.music});

  final MenuMusic music;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: IntroTiming.total ~/ 1),
  )..addListener(_onTick);

  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..repeat();

  final FocusNode _focus = FocusNode();
  bool _musicStarted = false;

  /// Versão nova no GitHub (só avisa; atualizar depende do usuário).
  ReleaseInfo? _update;

  @override
  void initState() {
    super.initState();
    _intro.forward();
    // Conferência dupla: a versão instalada chegou mesmo na que foi baixada?
    final failed = UpdateChecker.checkLastAttempt();
    if (failed != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 12),
          content: Text(context.strings.t('update.notApplied', {'v': failed, 'cur': appVersion})),
        ));
      });
    }
    UpdateChecker.newer().then((r) {
      if (mounted && r != null) setState(() => _update = r);
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _float.dispose();
    _focus.dispose();
    super.dispose();
  }

  double get _ms => _intro.value * IntroTiming.total;

  double _interval((double, double) w, [Curve curve = Curves.linear]) {
    final v = ((_ms - w.$1) / (w.$2 - w.$1)).clamp(0.0, 1.0);
    return curve.transform(v);
  }

  void _onTick() {
    if (!_musicStarted && _ms >= IntroTiming.blackUntil) {
      _musicStarted = true;
      widget.music.play();
    }
    widget.music.fade = _interval(IntroTiming.musicFade, Curves.easeIn);
  }

  bool get _introDone => _intro.isCompleted;

  void _skipIntro() {
    if (!_introDone) {
      if (!_musicStarted) {
        _musicStarted = true;
        widget.music.play();
      }
      _intro.value = 1;
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, fadeRoute(page));
    if (mounted) {
      widget.music.resumeHub(); // volta a tocar ao retornar de um jogo
      _focus.requestFocus();
    }
  }

  Future<void> _pickLanguage() async {
    final st = AppSettingsScope.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('lang.title')),
        content: ListenableBuilder(
          listenable: st,
          builder: (ctx, _) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            LanguagePicker(settings: st),
            const SizedBox(height: 8),
            Text(ctx.tr('lang.hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('common.close')))],
      ),
    );
  }

  Future<void> _quit() async {
    if (!await AppExitGuard.confirm(context)) return;
    if (isDesktop) {
      LastServer.clear();
      await ServicesBinding.instance.exitApplication(AppExitType.required);
    } else if (Platform.isAndroid) {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: (_, event) {
          if (!_introDone && event is KeyDownEvent) {
            _skipIntro();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _introDone ? null : _skipIntro,
          child: AnimatedBuilder(
            animation: Listenable.merge([_intro, _float]),
            builder: (context, _) => LayoutBuilder(builder: _buildScene),
          ),
        ),
      ),
    );
  }

  Widget _buildScene(BuildContext context, BoxConstraints c) {
    final w = c.maxWidth, h = c.maxHeight;
    final ms = _ms;

    // Caixa do título com proporção fixa; o texto se ajusta dentro dela.
    final bw = min(w * 0.92, 1100.0);
    final bh = bw * 0.34;
    final startScale = min(1.0, h * 0.62 / bh);
    final endScale = min(0.62, h * 0.27 / bh);
    final endCenterY = 18 + bh * endScale / 2 + 10;

    final punch = _interval(IntroTiming.titlePunch, Curves.easeOutBack);
    final move = _interval(IntroTiming.move, Curves.easeInOutCubic);
    final menuT = _interval(IntroTiming.menu, Curves.easeOutCubic);

    final floatAmp = 7.0 * Curves.easeIn.transform(move);
    final floatY = sin(_float.value * 2 * pi) * floatAmp;
    final scale = _lerp(startScale * (1.18 - 0.18 * punch), endScale, move);
    final centerY = _lerp(h / 2, endCenterY, move) + floatY;
    final titleOpacity = ms < IntroTiming.flash2.$2 ? 0.0 : punch.clamp(0.0, 1.0);
    final blur = _lerp(IntroTiming.blurStart, IntroTiming.blurEnd, move);
    // O brilho pulsa só durante a introdução; depois fica fixo e o título
    // não precisa ser redesenhado (as sombras borradas do texto são caras).
    final glow = 1.6 - 0.6 * move + 0.2 * sin(_float.value * 2 * pi) * (1 - move);

    // Flashes: branco intenso que some rápido; preto até o 1º flash.
    double flash = 0;
    for (final f in [IntroTiming.flash1, IntroTiming.flash2]) {
      if (ms >= f.$1 && ms <= f.$2) {
        flash = 1 - Curves.easeOutQuad.transform((ms - f.$1) / (f.$2 - f.$1));
      }
    }
    final black = ms < IntroTiming.flash2.$2 ? 1.0 : 0.0;
    final shake = flash > 0 ? (Random().nextDouble() - 0.5) * 14 * flash : 0.0;

    final menuTop = endCenterY + bh * endScale / 2 + 20;

    return Stack(
      fit: StackFit.expand,
      children: [
        Transform.translate(
          offset: Offset(shake, -shake / 2),
          child: ArcaneBackground(blur: blur),
        ),
        // Título.
        Positioned(
          left: (w - bw) / 2,
          top: centerY - bh / 2,
          width: bw,
          height: bh,
          child: Opacity(
            opacity: titleOpacity,
            child: Transform.scale(
              scale: scale,
              child: RepaintBoundary(child: FittedBox(child: HubTitle(glow: glow))),
            ),
          ),
        ),
        // Menu.
        if (menuT > 0)
          Positioned(
            left: 0,
            right: 0,
            top: menuTop,
            bottom: 0,
            child: Opacity(
              opacity: menuT,
              child: Transform.translate(
                offset: Offset(0, 40 * (1 - menuT)),
                child: IgnorePointer(
                  ignoring: !_introDone,
                  child: _buildMenu(context),
                ),
              ),
            ),
          ),
        if (menuT > 0)
          Positioned(
            top: 12,
            right: 12,
            child: SafeArea(
              child: Opacity(
                opacity: menuT,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton.filledTonal(
                    iconSize: 30,
                    tooltip: context.tr('lang.title'),
                    onPressed: _introDone ? _pickLanguage : null,
                    icon: const Icon(Icons.translate),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    iconSize: 30,
                    tooltip: context.tr('menu.settings'),
                    onPressed: _introDone
                        ? () => _open(const SettingsScreen())
                        : null,
                    icon: const Icon(Icons.settings),
                  ),
                ]),
              ),
            ),
          ),
        if (menuT > 0 && _update != null)
          Positioned(
            top: 12,
            left: 12,
            child: SafeArea(
              child: Opacity(
                opacity: menuT,
                child: FilledButton.icon(
                  onPressed: _introDone ? () => showUpdateDialog(context, _update!) : null,
                  icon: const Icon(Icons.system_update_alt),
                  label: Text(context.tr('update.badge', {'v': _update!.version})),
                ),
              ),
            ),
          ),
        if (menuT > 0)
          Positioned(
            right: 12,
            bottom: 8,
            child: Opacity(
              opacity: menuT * 0.6,
              child: const Text('v$appVersion', style: TextStyle(fontSize: 11, color: HubColors.textMuted)),
            ),
          ),
        if (!_introDone && ms > 1200)
          Positioned(
            bottom: 24,
            left: 0,
            right: 0,
            child: Opacity(
              opacity: 0.4 + 0.3 * sin(ms / 300),
              child: Text(
                context.tr('menu.skip'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: HubColors.textMuted, letterSpacing: 1.5),
              ),
            ),
          ),
        if (black > 0 || flash > 0)
          IgnorePointer(
            child: ColoredBox(
              color: flash > 0
                  ? Color.lerp(Colors.black, Colors.white, flash)!
                  : Colors.black,
            ),
          ),
      ],
    );
  }

  Widget _buildMenu(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MenuButton(
                  icon: Icons.casino,
                  label: context.tr('menu.start'),
                  onPressed: () => _open(StartGameScreen(music: widget.music)),
                ),
                const SizedBox(height: 14),
                MenuButton(
                  icon: Icons.groups,
                  label: context.tr('menu.join'),
                  onPressed: () => _open(const JoinGameScreen()),
                ),
                if (!Platform.isIOS) ...[
                  const SizedBox(height: 14),
                  MenuButton(
                    icon: Icons.logout,
                    label: context.tr('menu.quit'),
                    onPressed: _quit,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
