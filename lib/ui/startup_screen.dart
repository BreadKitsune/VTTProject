import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/integrity.dart';
import '../core/l10n.dart';
import '../core/platform.dart';
import '../games/creature_terms.dart';
import '../games/game_repository.dart';
import 'items/item_compendium.dart' show loadAmmoBook;
import 'theme.dart';

/// Abertura do app (José, 28/12): aviso → verificação e carga dos
/// sistemas → [child] (o menu). O aviso passa sozinho ou com qualquer
/// clique/tecla; a verificação usa os resumos (core/integrity.dart) e, se
/// algo do app não confere, pergunta se repara pelo GitHub.
class StartupGate extends StatefulWidget {
  const StartupGate({super.key, required this.child, this.warningTime = const Duration(seconds: 8)});
  final Widget child;
  final Duration warningTime;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

enum _Stage { warning, loading, done }

class _StartupGateState extends State<StartupGate> {
  var _stage = _Stage.warning;
  double? _progress;
  String _status = '';
  late final Future<void> _work;

  @override
  void initState() {
    super.initState();
    // A verificação já começa por trás do aviso; a tela de carga só espera.
    _work = _verify();
  }

  void _toLoading() {
    if (_stage != _Stage.warning) return;
    setState(() => _stage = _Stage.loading);
    _work.whenComplete(() {
      if (mounted) setState(() => _stage = _Stage.done);
    });
  }

  void _show(double? progress, String status) {
    if (!mounted) return;
    setState(() {
      _progress = progress;
      _status = status;
    });
  }

  Future<List<Directory>> _modFolders() async => [
        ?await GameRepository().userGamesFolder(),
        if (isDesktop) Directory(p.join(p.dirname(Platform.resolvedExecutable), 'games')),
      ];

  Future<void> _verify() async {
    try {
      var report = await Integrity.run(
        modFolders: await _modFolders(),
        onProgress: (f, g) => _show(f * 0.5, g.isEmpty ? '' : context.strings.t('startup.checking', {'g': g})),
      );
      if (!report.ok) {
        // A pergunta só aparece depois do aviso, na tela de carga.
        while (_stage == _Stage.warning && mounted) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (!mounted) return;
        if (await _askRepair(report)) {
          final failed = await Integrity.repair(report.problems,
              onProgress: (f, k) => _show(0.5 * f, context.strings.t('startup.repairing', {'f': p.posix.basename(k)})));
          if (!mounted) return;
          if (failed.isNotEmpty) await _repairFailed(failed);
          report = await Integrity.run(modFolders: await _modFolders());
        }
      }
      if (!mounted) return;
      _show(0.6, context.strings.t('startup.loading'));
      await Future.wait([CreatureTerms.load(), loadAmmoBook()]);
      // Monta a lista de jogos agora: o menu e as mesas abrem sem esperar.
      await GameRepository().loadAll();
      _show(1, '');
    } catch (_) {
      // Falha na verificação não impede abrir o app.
    }
  }

  Future<bool> _askRepair(IntegrityReport r) async {
    final s = context.strings;
    final lines = [
      for (final x in r.problems.take(10)) '• ${x.path} (${s.t(x.kind == 'missing' ? 'startup.missing' : 'startup.changed')})',
      if (r.problems.length > 10) '… +${r.problems.length - 10}',
    ];
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('startup-problems'),
        title: Text(s.t('startup.problemsTitle')),
        content: SingleChildScrollView(
          child: Text('${s.t(r.canRepair ? 'startup.problemsAsk' : 'startup.reinstall')}\n\n${lines.join('\n')}'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('startup.continue'))),
          if (r.canRepair)
            FilledButton(key: const ValueKey('startup-repair'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('startup.repair'))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _repairFailed(List<String> failed) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.strings.t('startup.repairFailed', {'n': '${failed.length}'})),
          content: SingleChildScrollView(child: Text(failed.join('\n'))),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.strings.t('startup.continue')))],
        ),
      );

  @override
  Widget build(BuildContext context) => switch (_stage) {
        _Stage.warning => WarningScreen(onDone: _toLoading, duration: widget.warningTime),
        _Stage.loading => _LoadingScreen(progress: _progress, status: _status),
        _Stage.done => widget.child,
      };
}

/// Aviso em inglês (texto do José). Passa após [duration] ou com qualquer
/// clique ou tecla.
class WarningScreen extends StatefulWidget {
  const WarningScreen({super.key, required this.onDone, this.duration = const Duration(seconds: 8)});
  final VoidCallback onDone;
  final Duration duration;

  static const text = 'This is a fanmade project made for personal purposes. We do not own or are affiliated with the TTRPG '
      'systems we are currently using, as this is purely for personal non-proffessional use. This application was '
      'vibe-coded with Claude Code, and is not for sale. If you bought this application, you have been scammed.';

  @override
  State<WarningScreen> createState() => _WarningScreenState();
}

class _WarningScreenState extends State<WarningScreen> with SingleTickerProviderStateMixin {
  late final _timer = AnimationController(vsync: this, duration: widget.duration)
    ..addStatusListener((st) {
      if (st == AnimationStatus.completed) _done();
    })
    ..forward();
  var _gone = false;

  void _done() {
    if (_gone) return;
    _gone = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent) _done();
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        key: const ValueKey('startup-warning'),
        behavior: HitTestBehavior.opaque,
        onTap: _done,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.warning_amber_rounded, color: Color(0xFFE53935), size: 64),
                  const SizedBox(height: 8),
                  const Text('WARNING',
                      style: TextStyle(color: Color(0xFFE53935), fontSize: 56, fontWeight: FontWeight.bold, letterSpacing: 6, fontFamily: headingFont)),
                  const SizedBox(height: 24),
                  const Text(WarningScreen.text, textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 18, height: 1.5)),
                  const SizedBox(height: 32),
                  AnimatedBuilder(
                    animation: _timer,
                    builder: (_, _) => LinearProgressIndicator(value: _timer.value, color: const Color(0xFFE53935), backgroundColor: Colors.white12),
                  ),
                  const SizedBox(height: 12),
                  const Text('Click or press any key to continue', style: TextStyle(color: Colors.white54, fontSize: 13)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen({required this.progress, required this.status});
  final double? progress;
  final String status;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('startup-loading'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(AppStrings.appTitle, textAlign: TextAlign.center, style: const TextStyle(fontFamily: headingFont, fontSize: 26, color: HubColors.gold)),
              const SizedBox(height: 24),
              LinearProgressIndicator(value: progress, color: HubColors.gold),
              const SizedBox(height: 12),
              Text(status.isEmpty ? context.strings.t('startup.loading') : status, style: const TextStyle(color: HubColors.textMuted)),
            ]),
          ),
        ),
      ),
    );
  }
}
