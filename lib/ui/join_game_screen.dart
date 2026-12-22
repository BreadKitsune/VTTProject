import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/l10n.dart';
import '../core/last_server.dart';
import '../games/game_system.dart';
import '../games/translations.dart';
import '../core/app_version.dart';
import '../net/net_session.dart';
import '../saves/save_repository.dart';
import 'campaign_screen.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';
import '../net/client_cache.dart';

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
  final _address = TextEditingController();
  bool _hasAddress = false;

  /// Últimos 5 nomes usados (arquivo temporário).
  List<String> _recentNames = const [];

  @override
  void initState() {
    super.initState();
    ClientCache.recentNames().then((n) {
      if (!mounted) return;
      setState(() {
        _recentNames = n;
        if (_name.text.isEmpty && n.isNotEmpty) _name.text = n.first;
      });
    });
    // Último servidor desta sessão do app (apagado ao fechar o app).
    final last = LastServer.load();
    if (last != null) {
      _name.text = last['name'] ?? '';
      _code.text = last['code'] ?? '';
      _password.text = last['password'] ?? '';
      _address.text = last['address'] ?? '';
      _hasAddress = _address.text.isNotEmpty;
    }
  }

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
    ClientCache.rememberName(_name.text.trim());
    LastServer.save(
      name: _name.text.trim(),
      code: _code.text.trim(),
      password: _password.text,
      address: _address.text.trim(),
    );
    Navigator.pushReplacement(
      context,
      fadeRoute(AssetLoadingScreen(
        name: _name.text.trim(),
        code: _code.text.trim(),
        password: _password.text,
        address: _address.text.trim().isEmpty ? null : _address.text.trim(),
      )),
    );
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
                      suffixIcon: _recentNames.isEmpty
                          ? null
                          : PopupMenuButton<String>(
                              tooltip: s.t('join.recentNames'),
                              icon: const Icon(Icons.arrow_drop_down),
                              onSelected: (n) => setState(() => _name.text = n),
                              itemBuilder: (_) => [
                                for (final n in _recentNames) PopupMenuItem(value: n, child: Text(n)),
                              ],
                            ),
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
                      TextInputFormatter.withFunction((_, n) => n.copyWith(text: n.text.toUpperCase())),
                    ],
                    style: const TextStyle(fontFamily: headingFont, letterSpacing: 4, fontSize: 20),
                    decoration: InputDecoration(labelText: s.t('join.code'), prefixIcon: const Icon(Icons.tag)),
                    validator: (v) => validateCode(v, s),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    decoration: InputDecoration(labelText: s.t('join.password'), prefixIcon: const Icon(Icons.lock)),
                    validator: (v) => validatePassword(v, s),
                    onFieldSubmitted: (_) => _connect(),
                  ),
                  const SizedBox(height: 8),
                  ExpansionTile(
                    initiallyExpanded: _hasAddress,
                    tilePadding: EdgeInsets.zero,
                    title: Text(s.t('join.internet'), style: const TextStyle(fontSize: 14)),
                    children: [
                      TextFormField(
                        controller: _address,
                        decoration: InputDecoration(
                          labelText: s.t('join.address'),
                          hintText: '200.10.20.30:${NetConfig.defaultPort}',
                          prefixIcon: const Icon(Icons.public),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(s.t('join.internetHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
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

/// Carregamento antes de entrar na partida do DM: encontra a partida,
/// conecta, recebe as regras, o estado da campanha e as imagens.
class AssetLoadingScreen extends StatefulWidget {
  const AssetLoadingScreen({
    super.key,
    required this.name,
    required this.code,
    required this.password,
    this.address,
    this.reconnect = false,
  });

  final String name;
  final String code;
  final String password;
  final String? address;

  /// A conexão caiu: tenta de novo algumas vezes antes de mostrar o erro.
  final bool reconnect;

  @override
  State<AssetLoadingScreen> createState() => _AssetLoadingScreenState();
}

class _AssetLoadingScreenState extends State<AssetLoadingScreen> {
  static const _steps = ['loading.step.find', 'loading.step.connect', 'loading.step.system', 'loading.step.maps'];
  int _step = 0;
  String? _error;
  bool _p2p = false;

  /// Tentativas de reconexão (queda de conexão).
  static const _maxAttempts = 4;
  int _attempt = 0;

  /// Reconectando: espera e tenta de novo; esgotou, volta com o erro.
  Future<bool> _retry(String? error, {bool fatal = false}) async {
    if (!widget.reconnect || !mounted) return false;
    if (!fatal && _attempt < _maxAttempts) {
      _attempt++;
      setState(() {
        _step = 0;
        _error = null;
      });
      await Future<void>.delayed(Duration(seconds: [2, 3, 5, 8][_attempt - 1]));
      if (mounted) await _run();
      return true;
    }
    Navigator.pushReplacement(
      context,
      fadeRoute(ConnectionErrorScreen(
        reason: 'reconnectFailed',
        detail: error,
        name: widget.name,
        code: widget.code,
        password: widget.password,
        address: widget.address ?? '',
      )),
    );
    return true;
  }

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final s = context.strings;
    try {
      var address = widget.address;
      // Sem endereço: procura na rede local; se não achar, pela internet
      // (conexão direta pela DHT, só com o código e a senha).
      address ??= await ClientSession.discover(widget.code, timeout: const Duration(seconds: 3));
      if (!mounted) return;
      final ClientSession client;
      if (address == null) {
        setState(() => _p2p = true);
        client = await ClientSession.connectInternet(
          name: widget.name,
          code: widget.code,
          password: widget.password,
          onStep: (step) {
            if (mounted && step == 'punch') setState(() => _step = 1);
          },
        );
      } else {
        setState(() => _step = 1);
        ClientSession? direct;
        try {
          direct = await ClientSession.connect(
            address: address,
            name: widget.name,
            code: widget.code,
            password: widget.password,
          );
        } on ConnectFailed catch (e) {
          // Endereço barrado (porta fechada, firewall, CGNAT): entra pelo código
          // e senha, pelo túnel direto ou pelo servidor reserva.
          if (e.kind == 'notHub' || !mounted) rethrow;
          setState(() => _p2p = true);
          direct = await ClientSession.connectInternet(name: widget.name, code: widget.code, password: widget.password);
        }
        client = direct;
      }
      if (!mounted) return;
      client.joinAddress = widget.address;
      setState(() => _step = 2);
      final welcome = client.welcome;
      final original = Map<String, dynamic>.from(welcome['system'] as Map);
      final rules = GameTranslations.deepCopy(original);
      final sid = '${rules['id']}';
      await GameTranslations.localizeSystem(sid, rules);
      final system = GameSystem.fromJson(rules, source: GameSource.userFolder, origin: 'host:${widget.code}')
        ..original = original;
      setState(() => _step = 3);
      final tmp = await getTemporaryDirectory();
      final save = SaveGame(
        id: 'remote_${widget.code}',
        campaignName: '${welcome['campaignName'] ?? widget.code}',
        systemId: system.id,
        systemSnapshot: system.raw,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        campaign: Map<String, dynamic>.from(welcome['campaign'] as Map),
      );
      // Pequena pausa para os assets recém-gravados estarem prontos (evita "piscar").
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        fadeRoute(CampaignScreen(
          save: save,
          system: system,
          saves: SaveRepository(folder: Directory(p.join(tmp.path, 'HubAugusto', 'remote_saves'))),
          isDm: false,
          playerName: widget.name,
          client: client,
        )),
      );
    } on ConnectFailed catch (e) {
      final msg = s.t('net.fail.${e.kind}', {'address': e.address});
      if (await _retry(msg)) return;
      if (mounted) setState(() => _error = msg);
    } on JoinRejected catch (e) {
      final msg = s.t('net.reject.${e.reason}', {'host': e.hostVersion ?? '?', 'mine': appVersion});
      // Nome "em uso" logo após a queda: o mestre ainda não percebeu; tenta de novo.
      if (await _retry(msg, fatal: e.reason != 'nameTaken')) return;
      if (mounted) setState(() => _error = msg);
    } catch (e) {
      final msg = e is Exception ? '$e'.replaceFirst('Exception: ', '') : '$e';
      if (await _retry(msg)) return;
      if (mounted) setState(() => _error = msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return HubScaffold(
      title: s.t('loading.title'),
      maxWidth: 520,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(value: _error != null ? 1 : (_step + 0.5) / _steps.length, minHeight: 8),
          if (widget.reconnect) ...[
            const SizedBox(height: 12),
            Row(children: [
              const Icon(Icons.wifi_off, color: HubColors.ember),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.t('net.reconnecting', {'n': '${_attempt + 1}', 'max': '${_maxAttempts + 1}'}),
                    style: const TextStyle(color: HubColors.gold)),
              ),
            ]),
          ],
          const SizedBox(height: 20),
          for (var i = 0; i < _steps.length; i++)
            if (!(i == 0 && widget.address != null))
              ListTile(
                dense: true,
                leading: Icon(
                  i < _step ? Icons.check_circle : (i == _step && _error == null ? Icons.downloading : Icons.radio_button_unchecked),
                  color: i <= _step ? HubColors.gold : HubColors.textMuted,
                ),
                title: Text(s.t(_p2p && i < 2 ? '${_steps[i]}.p2p' : _steps[i])),
              ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: HubColors.ember)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.back'))),
          ],
        ]),
      ),
    );
  }
}

/// Tela intermediária quando a conexão com o mestre cai (ou o jogador é
/// removido): evita jogar o usuário direto no menu e não deixa sala fantasma.
class ConnectionErrorScreen extends StatelessWidget {
  const ConnectionErrorScreen({
    super.key,
    required this.reason,
    required this.name,
    required this.code,
    required this.password,
    required this.address,
    this.detail,
  });

  /// kicked, closing (mestre encerrou a sala), lost (queda de conexão) ou
  /// reconnectFailed (caiu e não deu para voltar).
  final String reason;

  /// Erro da última tentativa (reconexão).
  final String? detail;
  final String name;
  final String code;
  final String password;
  final String address;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final kicked = reason == 'kicked';
    return HubScaffold(
      title: s.t('net.errorTitle'),
      maxWidth: 520,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(kicked ? Icons.person_off : Icons.wifi_off, size: 56, color: HubColors.ember),
              const SizedBox(height: 12),
              Text(s.t('net.error.$reason'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
              if (detail != null) ...[
                const SizedBox(height: 8),
                Text(detail!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
              ],
              const SizedBox(height: 24),
              if (!kicked)
                FilledButton.icon(
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    fadeRoute(AssetLoadingScreen(name: name, code: code, password: password, address: address.isEmpty ? null : address)),
                  ),
                  icon: const Icon(Icons.refresh),
                  label: Text(s.t('net.reconnect')),
                ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                icon: const Icon(Icons.home_outlined),
                label: Text(s.t('net.backToMenu')),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
