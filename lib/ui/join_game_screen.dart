import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Tela intermediária de login para entrar na partida de um DM.
class JoinGameScreen extends StatefulWidget {
  const JoinGameScreen({super.key});

  @override
  State<JoinGameScreen> createState() => _JoinGameScreenState();
}

class _JoinGameScreenState extends State<JoinGameScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();

  static String? validateName(String? v, AppStrings s) {
    final name = (v ?? '').trim();
    if (name.isEmpty) return s.t('join.err.name');
    if (name.toUpperCase() == 'DM') return s.t('join.err.nameDm');
    return null;
  }

  static String? validateCode(String? v, AppStrings s) =>
      RegExp(r'^[A-Z0-9]{8}$').hasMatch(v ?? '') ? null : s.t('join.err.code');

  static String? validatePassword(String? v, AppStrings s) =>
      (v ?? '').length >= 4 ? null : s.t('join.err.password');

  void _connect() {
    if (!_form.currentState!.validate()) return;
    Navigator.pushReplacement(context, fadeRoute(const AssetLoadingScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return HubScaffold(
      title: s.t('join.title'),
      maxWidth: 460,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _name,
                    maxLength: 24,
                    decoration: InputDecoration(
                      labelText: s.t('join.name'),
                      prefixIcon: const Icon(Icons.person),
                    ),
                    validator: (v) => validateName(v, s),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _code,
                    maxLength: 8,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                      TextInputFormatter.withFunction((_, n) =>
                          n.copyWith(text: n.text.toUpperCase())),
                    ],
                    style: const TextStyle(
                        fontFamily: headingFont, letterSpacing: 4, fontSize: 20),
                    decoration: InputDecoration(
                      labelText: s.t('join.code'),
                      prefixIcon: const Icon(Icons.tag),
                    ),
                    validator: (v) => validateCode(v, s),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: s.t('join.password'),
                      prefixIcon: const Icon(Icons.lock),
                    ),
                    validator: (v) => validatePassword(v, s),
                    onFieldSubmitted: (_) => _connect(),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16)),
                    onPressed: _connect,
                    icon: const Icon(Icons.login),
                    label: Text(s.t('join.connect')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tela de carregamento antes de entrar na partida do DM, para evitar
/// erros visuais com assets ainda não baixados.
class AssetLoadingScreen extends StatefulWidget {
  const AssetLoadingScreen({super.key});

  @override
  State<AssetLoadingScreen> createState() => _AssetLoadingScreenState();
}

class _AssetLoadingScreenState extends State<AssetLoadingScreen>
    with SingleTickerProviderStateMixin {
  static const _steps = [
    'loading.step.connect',
    'loading.step.system',
    'loading.step.maps',
    'loading.step.audio',
  ];

  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..forward();

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return HubScaffold(
      title: s.t('loading.title'),
      maxWidth: 520,
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, _) {
          final v = _progress.value;
          final done = v >= 1;
          final current = (v * _steps.length).floor().clamp(0, _steps.length - 1);
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: v, minHeight: 8),
                const SizedBox(height: 20),
                for (var i = 0; i < _steps.length; i++)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      i < current || done
                          ? Icons.check_circle
                          : i == current
                              ? Icons.downloading
                              : Icons.radio_button_unchecked,
                      color: i <= current || done ? HubColors.gold : HubColors.textMuted,
                    ),
                    title: Text(s.t(_steps[i])),
                  ),
                if (done) ...[
                  const SizedBox(height: 16),
                  Text(s.t('loading.offline'), textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(s.t('common.back')),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
