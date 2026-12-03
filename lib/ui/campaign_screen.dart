import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'package:file_picker/file_picker.dart';
import '../rules/sheet_file.dart';
import '../audio/sfx.dart';
import '../core/dice.dart';
import '../audio/music_engine.dart';
import '../core/image_store.dart';
import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import '../games/game_system.dart';
import '../net/net_session.dart';
import '../rules/character.dart';
import '../rules/rules_engine.dart';
import '../saves/save_repository.dart';
import '../table/table_map.dart';
import 'items/item_editor.dart';
import 'join_game_screen.dart' show ConnectionErrorScreen;
import 'sheet/action_bar.dart';
import 'sheet/character_sheet.dart';
import 'sheet/creature_bar.dart';
import 'sheet/level_up_dialog.dart';
import 'sheet/new_character_dialog.dart';
import 'dice/dice3d.dart';
import 'bestiary_panel.dart';
import 'help_panel.dart';
import 'items/item_compendium.dart';
import 'music_panel.dart';
import 'table/maps_list_panel.dart';
import 'world/world_map.dart';
import 'world/world_panel.dart';
import 'game_settings_panel.dart';
import 'rules_panel.dart';
import 'table/map_editor_panel.dart';
import 'table/table_view.dart';
import 'widgets/floating_window.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Tela da campanha: fichas automatizadas, modo da mesa, regras do sistema
/// e rolador de dados, com autosave a cada 5 minutos. A mesa virtual
/// (mapa, tokens, fog of war) entra na etapa 3.
class CampaignScreen extends StatefulWidget {
  const CampaignScreen({
    super.key,
    required this.save,
    required this.system,
    required this.saves,
    this.isDm = true,
    this.playerName = 'DM',
    this.client,
  });

  final SaveGame save;
  final GameSystem system;
  final SaveRepository saves;

  /// Mestre (dono da campanha) ou jogador conectado.
  final bool isDm;
  final String playerName;

  /// Conexão com o mestre (só para jogadores).
  final ClientSession? client;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  late final Autosave _autosave = Autosave(() => _save(silent: true));
  late final RulesEngine _engine = RulesEngine(widget.system);
  final _roller = DiceRoller();
  final _diceController = TextEditingController(text: '1d20');
  late final List<Character> _characters;
  String? _selectedId;

  /// NPCs e criaturas customizadas da campanha.
  List<Map<String, dynamic>> get _customCreatures {
    final raw = _campaign['customCreatures'];
    if (raw is List<Map<String, dynamic>>) return raw;
    final l = ((raw as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    _campaign['customCreatures'] = l;
    return l;
  }

  /// Mestre: token selecionado no mapa (a hotbar segue ele).
  String? _dmTokenId;
  late TableMode _mode;
  DateTime? _lastSaved;
  late final TableController _table = TableController(_campaign, onSaved: _changed, isClient: !widget.isDm);

  Map<String, dynamic> get _campaign => widget.save.campaign;

  List<dynamic> get _rollLog =>
      (_campaign['rollLog'] as List?) ?? (_campaign['rollLog'] = <dynamic>[]);

  /// Personagem selecionado (jogadores só selecionam as próprias fichas).
  Character? get _selected {
    final pool = _visibleCharacters;
    return pool.where((c) => c.id == _selectedId).firstOrNull ?? pool.firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    creatureGlossary = widget.system.mapOf('creatureAbilityGlossary');
    _characters = ((_campaign['characters'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Character.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    _mode = TableMode.values.firstWhere(
      (m) => m.name == _campaign['tableMode'],
      orElse: () => TableMode.exploration,
    );
    _lastSaved = widget.save.updatedAt;
    // A música do Hub fica só no Hub (mestre e jogadores).
    MenuMusic.instance?.suspend();
    if (widget.isDm) _autosave.start();
    final client = widget.client;
    if (client != null) {
      _clientSub = client.states.listen(_applyRemoteState);
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkPlayerSheet());
      client.closed.then((_) {
        if (!mounted || client.closedByUser) return;
        // Queda, expulsão ou mestre encerrou: tela intermediária (sem sala fantasma).
        Navigator.of(context).pushReplacement(fadeRoute(ConnectionErrorScreen(
          reason: client.endReason,
          name: client.name,
          code: client.code,
          password: client.password,
          address: client.address,
        )));
      });
    }
  }

  // ---------------------------------------------------------------- Mapa-mundi e músicas

  late final WorldState _world = WorldState(_campaign);
  bool get _starMap => widget.system.raw['worldMap'] == 'stars' || widget.system.id == 'sf2e';
  bool _dmWorldView = false;
  String? _worldSelected;
  String? _drawingRegion;

  late final MusicEngine _engine3 = MusicEngine(onComplete: _onTrackComplete, onNearEnd: _onTrackNearEnd)..init();
  bool? _musicConsent; // jogador: null = ainda não perguntado
  String? _waitUntilChange;
  Set<String> _downedPlayers = {};
  Set<String> _downedFoes = {};
  final _rnd = Random();

  Map<String, dynamic> get _music =>
      (_campaign['music'] as Map<String, dynamic>?) ?? (_campaign['music'] = <String, dynamic>{});

  List<Map<String, dynamic>> get _tracks => ((_music['tracks'] as List?) ?? const [])
      .whereType<Map>()
      .map((m) => Map<String, dynamic>.from(m))
      .toList();

  double get _musicVolume {
    final st = AppSettingsScope.of(context);
    return st.masterVolume * st.musicVolume * (((_music['volume'] as num?) ?? 0.8).toDouble());
  }

  /// Toca (ou para) o que o estado da campanha diz que está tocando.
  void _syncMusic() {
    if (!mounted) return;
    final now = _music['now'] as Map?;
    _engine3.volume = _musicVolume;
    if (now == null) {
      if (_engine3.currentKey != null) _engine3.stop();
      return;
    }
    final key = '${now['trackId']}@${now['startedAt']}';
    if (key == _engine3.currentKey) return;
    if (!_isDm) {
      if (_musicConsent == null) {
        _askMusicConsent();
        return;
      }
      if (_musicConsent == false && _waitUntilChange == '${now['trackId']}') return;
    }
    final isFile = now['kind'] == 'file';
    var source = '${now['source']}';
    if (isFile && widget.client != null) {
      final local = widget.client!.localAsset(source);
      if (local == null) return; // ainda baixando
      source = local;
    }
    if (!isFile && !isDirectAudioUrl(source)) return; // link externo: só o mestre abre
    final started = (now['startedAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
    final offset = _isDm ? Duration.zero : Duration(milliseconds: DateTime.now().millisecondsSinceEpoch - started);
    _engine3.muted = false;
    _engine3.play(key, source, isFile: isFile, offset: offset.isNegative ? Duration.zero : offset);
  }

  /// Jogador entrando com música tocando: ouvir agora ou esperar a próxima.
  Future<void> _askMusicConsent() async {
    if (_musicConsent != null) return;
    _musicConsent = false; // silenciado até responder
    final now = _music['now'] as Map?;
    if (now == null || !mounted) return;
    final s = context.strings;
    final listen = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('music.consentTitle')),
        content: Text(s.t('music.consentText', {'title': '${now['title']}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('music.waitNext'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.headphones),
            label: Text(s.t('music.listenNow')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    _musicConsent = listen ?? false;
    _waitUntilChange = _musicConsent! ? null : '${(_music['now'] as Map?)?['trackId']}';
    setState(() {});
    _syncMusic();
  }

  /// Mestre: toca uma faixa (manual ou automático).
  Future<void> _playTrack(Map<String, dynamic> t) async {
    if (t['kind'] == 'url' && !isDirectAudioUrl('${t['source']}')) return; // só arquivos e links diretos
    _music['now'] = {
      'trackId': t['id'],
      'title': t['title'],
      'category': t['category'],
      'kind': t['kind'],
      'source': t['source'],
      'startedAt': DateTime.now().millisecondsSinceEpoch,
    };
    _changed();
    _syncMusic();
  }

  void _stopMusic() {
    _music.remove('now');
    _changed();
    _syncMusic();
  }

  /// Categoria que o automático quer agora.
  String _desiredCategory() {
    if (_mode == TableMode.combat) {
      return switch (_music['combatState']) {
        'advantage' => 'combat_advantage',
        'disadvantage' => 'combat_disadvantage',
        _ => 'combat_normal',
      };
    }
    return switch (_table.map.mood) { 'calm' || 'city' => 'calm', _ => 'exploration' };
  }

  /// Automático: toca uma faixa aleatória da categoria (se houver), sem repetir a atual.
  void _autoPlay({bool force = false}) {
    if (!mounted || !_isDm || _music['auto'] != true) return;
    final cat = _desiredCategory();
    final now = _music['now'] as Map?;
    if (!force && now?['category'] == cat) return;
    final options = _tracks
        .where((t) => t['category'] == cat && (t['kind'] == 'file' || isDirectAudioUrl('${t['source']}')))
        .toList();
    if (options.isEmpty) return;
    final pick = options.length > 1 ? options.where((t) => t['id'] != now?['trackId']).toList() : options;
    _playTrack(pick[_rnd.nextInt(pick.length)]);
  }

  /// Fim da faixa: depois de um momento vantajoso/desvantajoso, volta ao combate comum.
  void _onTrackComplete() {
    if (!mounted || !_isDm) return;
    if (_music['combatState'] == 'advantage' || _music['combatState'] == 'disadvantage') {
      _music['combatState'] = 'normal';
    }
    if (_music['auto'] == true) {
      _autoPlay(force: true);
    } else {
      _stopMusic();
    }
  }

  /// Automático: a faixa está terminando. Troca já, com crossfade, para a
  /// próxima (a vantajosa/desvantajosa volta suavemente ao combate comum).
  void _onTrackNearEnd() {
    if (!mounted || !_isDm || _music['auto'] != true) return;
    if (_music['combatState'] == 'advantage' || _music['combatState'] == 'disadvantage') {
      _music['combatState'] = 'normal';
    }
    _autoPlay(force: true);
  }

  /// Mestre: reage a PV zerados no combate. Desvantajosa: um token de
  /// jogador caiu a 0 PV. Vantajosa: uma criatura hostil caiu a 0 PV.
  void _checkCombatMusic() {
    final tokens = _table.map.tokens;
    final byId = {for (final c in _characters) c.id: c};
    bool isPlayer(MapToken t) => t.isPlayer || (byId[t.characterId]?.owner ?? 'DM') != 'DM';
    final downP = <String>{
      for (final c in _characters) if (c.owner != 'DM' && c.hp <= 0) c.id,
      for (final t in tokens)
        if (isPlayer(t) && byId[t.characterId] != null && byId[t.characterId]!.hp <= 0) t.characterId!,
    };
    int? tokenHp(MapToken t) {
      final c = byId[t.characterId];
      if (c != null) return c.hp;
      final cr = t.creature;
      if (cr == null) return null;
      return ((cr['hpNow'] ?? cr['hp']) as num?)?.toInt();
    }
    final downF = <String>{
      for (final t in tokens)
        if (!isPlayer(t) && t.attitude == 'hostile' && (tokenHp(t) ?? 1) <= 0) t.id,
    };
    if (_mode == TableMode.combat && _music['auto'] == true) {
      if (downP.difference(_downedPlayers).isNotEmpty) {
        _music['combatState'] = 'disadvantage';
        _downedPlayers = downP;
        _downedFoes = downF;
        _autoPlay(force: true);
        return;
      }
      if (downF.difference(_downedFoes).isNotEmpty && _music['combatState'] != 'disadvantage') {
        _music['combatState'] = 'advantage';
        _downedPlayers = downP;
        _downedFoes = downF;
        _autoPlay(force: true);
        return;
      }
    }
    _downedPlayers = downP;
    _downedFoes = downF;
  }

  // ---------------------------------------------------------------- Multiplayer

  HostSession? _host;
  StreamSubscription<Map<String, dynamic>>? _clientSub;
  Timer? _broadcastTimer;
  final List<Map<String, dynamic>> _pendingLog = [];
  final Set<String> _uploaded = {};

  /// Mestre: caminho no jogador → cópia gravada aqui.
  final Map<String, String> _playerUploads = {};
  late final String _roomCode = generateRoomCode();

  Map<String, dynamic> _welcome() {
    _sync();
    return {
      // Regras no original: cada jogador aplica a própria tradução.
      'system': widget.system.original ?? widget.system.raw,
      'campaign': _campaign,
      'campaignName': widget.save.campaignName,
    };
  }

  /// Mestre: jogadores que pediram para esperar uma ficha.
  final Set<String> _waitingPlayers = {};
  bool _askedSheet = false;
  bool _waitingForSheet = false;

  bool _hasOwnSheet(String player) => _characters.any(
      (c) => c.owner == player || c.name.trim().toLowerCase() == player.trim().toLowerCase());

  /// Jogador sem ficha: pergunta se cria uma ou espera a do mestre.
  Future<void> _checkPlayerSheet() async {
    if (widget.isDm || _askedSheet || !mounted || _hasOwnSheet(widget.playerName)) return;
    _askedSheet = true;
    final s = context.strings;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('player.noSheetTitle')),
        content: Text(s.t('player.noSheetText')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'wait'), child: Text(s.t('player.wait'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, 'create'),
            icon: const Icon(Icons.person_add),
            label: Text(s.t('player.create')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'create') {
      final created = await showDialog<Character>(
        context: context,
        builder: (_) => NewCharacterDialog(engine: _engine, owner: widget.playerName, lockOwner: true),
      );
      if (created != null) {
        created.owner = widget.playerName;
        setState(() {
          _characters.add(created);
          _selectedId = created.id;
          _sync();
        });
        widget.client?.send({'newCharacter': created.toJson()});
        _sendToHost(); // envia as imagens da ficha nova
        return;
      }
    }
    setState(() => _waitingForSheet = true);
    widget.client?.send({'waiting': true});
  }

  /// Mestre: cria (ou entrega) uma ficha para quem está esperando.
  Future<void> _giveSheetTo(String player) async {
    final s = context.strings;
    final free = _characters.where((c) => c.owner == 'DM').toList();
    final choice = free.isEmpty
        ? '__new'
        : await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text(s.t('player.giveTitle', {'name': player})),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, '__new'),
                  child: Text(s.t('player.createFor', {'name': player}), style: const TextStyle(color: HubColors.gold)),
                ),
                for (final c in free) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, c.id), child: Text(c.name)),
              ],
            ),
          );
    if (choice == null || !mounted) return;
    if (choice == '__new') {
      final created = await showDialog<Character>(
        context: context,
        builder: (_) => NewCharacterDialog(engine: _engine, owner: player, lockOwner: true),
      );
      if (created == null) return;
      created.owner = player;
      _characters.add(created);
    } else {
      _characters.firstWhere((c) => c.id == choice).owner = player;
    }
    _waitingPlayers.remove(player);
    _changed();
  }

  /// Mestre: ao entrar alguém cujo nome é igual ao de uma ficha do mestre,
  /// a ficha passa para os cuidados dele.
  void _onPlayersChanged() {
    var changed = false;
    for (final player in _host?.players.value ?? const <String>[]) {
      if (_characters.any((c) => c.owner == player)) continue;
      final match = _characters
          .where((c) => c.owner == 'DM' && c.name.trim().toLowerCase() == player.trim().toLowerCase())
          .firstOrNull;
      if (match != null) {
        match.owner = player;
        changed = true;
      }
    }
    _waitingPlayers.retainWhere((p) => _host?.players.value.contains(p) ?? false);
    if (changed) {
      _changed();
    } else if (mounted) {
      setState(() {});
    }
  }

  /// Jogador: aplica o estado enviado pelo mestre (sem reenviar).
  void _applyRemoteState(Map<String, dynamic> campaign) {
    if (!mounted) return;
    setState(() {
      _campaign
        ..clear()
        ..addAll(campaign);
      _characters
        ..clear()
        ..addAll(((_campaign['characters'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => Character.fromJson(Map<String, dynamic>.from(m))));
      _mode = TableMode.values.firstWhere((m) => m.name == _campaign['tableMode'], orElse: () => TableMode.exploration);
    });
    _table.reload(_campaign);
    final nowId = '${(_music['now'] as Map?)?['trackId']}';
    if (_musicConsent == false && _waitUntilChange != null && _waitUntilChange != nowId) {
      _waitUntilChange = null; // a música mudou: agora toca
      _musicConsent = true;
    }
    _syncMusic();
    if (_hasOwnSheet(widget.playerName)) {
      _waitingForSheet = false;
    } else {
      _checkPlayerSheet();
    }
  }

  /// Mestre: aplica a ação de um jogador, só no que é dele.
  Future<void> _applyPlayerAction(String player, Map<String, dynamic> msg) async {
    if (!mounted) return;
    var touched = false;
    final uploads = (msg['uploads'] as Map?) ?? const {};
    for (final e in uploads.entries) {
      try {
        final dest = await ImageStore.saveBytes(base64Decode('${e.value}'), 'players', p.extension('${e.key}'));
        _playerUploads['$player|${e.key}'] = dest;
      } catch (_) {}
    }
    if (!mounted) return;
    String? mapImage(String? path) => path == null ? null : (_playerUploads['$player|$path'] ?? path);
    if (msg['waiting'] == true && !_characters.any((c) => c.owner == player)) {
      setState(() => _waitingPlayers.add(player));
    }
    final newChar = msg['newCharacter'];
    if (newChar is Map) {
      final c = Character.fromJson(Map<String, dynamic>.from(newChar));
      if (!_characters.any((x) => x.id == c.id) && !_characters.any((x) => x.owner == player)) {
        c.owner = player;
        c.tokenImage = mapImage(c.tokenImage);
        c.portraitImage = mapImage(c.portraitImage);
        _characters.add(c);
        _waitingPlayers.remove(player);
        touched = true;
      }
    }
    for (final raw in ((msg['characters'] as List?) ?? const []).whereType<Map>()) {
      final incoming = Character.fromJson(Map<String, dynamic>.from(raw));
      final i = _characters.indexWhere((c) => c.id == incoming.id);
      if (i < 0 || _characters[i].owner != player) continue;
      incoming.owner = player; // o jogador não pode passar a ficha para outro
      incoming.tokenImage = mapImage(incoming.tokenImage);
      incoming.portraitImage = mapImage(incoming.portraitImage);
      _characters[i] = incoming;
      touched = true;
    }
    for (final raw in ((msg['tokens'] as List?) ?? const []).whereType<Map>()) {
      final map = _table.maps.where((m) => m.id == raw['mapId']).firstOrNull;
      final token = map?.tokens.where((t) => t.id == raw['id']).firstOrNull;
      final owner = _characters.where((c) => c.id == token?.characterId).firstOrNull?.owner;
      if (map == null || token == null || owner != player) continue;
      final x = (raw['x'] as num).toInt(), y = (raw['y'] as num).toInt();
      final ghost = token.translucent || _characters.any((c) => c.id == token.characterId && c.tags.contains('translucent'));
      if (map.canEnter(x, y, translucent: ghost)) {
        token
          ..x = x
          ..y = y;
        touched = true;
      }
    }
    final log = ((msg['log'] as List?) ?? const []).whereType<Map>().toList();
    for (final e in log.reversed) {
      _rollLog.insert(0, {...Map<String, dynamic>.from(e), 'player': player});
    }
    if (_rollLog.length > 100) _rollLog.removeRange(100, _rollLog.length);
    if (touched || log.isNotEmpty) _table.save(); // grava e retransmite
  }

  void _broadcastSoon() {
    final host = _host;
    if (host == null || !host.running) return;
    _broadcastTimer?.cancel();
    _engine3.dispose();
    _broadcastTimer = Timer(const Duration(milliseconds: 120), () => host.broadcastState(_campaign));
  }

  /// Jogador: manda ao mestre as próprias fichas, tokens e rolagens.
  void _sendToHost() {
    final client = widget.client;
    if (client == null) return;
    final mine = _characters.where((c) => c.owner == widget.playerName).toList();
    final ids = mine.map((c) => c.id).toSet();
    // Imagens novas das fichas do jogador vão junto (o mestre guarda uma cópia).
    final uploads = <String, String>{};
    for (final c in mine) {
      for (final path in [c.tokenImage, c.portraitImage]) {
        if (path == null || _uploaded.contains(path)) continue;
        final f = File(path);
        if (!f.existsSync() || f.lengthSync() > 8 * 1024 * 1024) continue;
        uploads[path] = base64Encode(f.readAsBytesSync());
        _uploaded.add(path);
      }
    }
    client.send({
      if (uploads.isNotEmpty) 'uploads': uploads,
      'characters': [for (final c in mine) c.toJson()],
      'tokens': [
        for (final m in _table.maps)
          for (final t in m.tokens)
            if (ids.contains(t.characterId)) {'mapId': m.id, 'id': t.id, 'x': t.x, 'y': t.y},
      ],
      'log': List.of(_pendingLog),
    });
    _pendingLog.clear();
  }

  @override
  void deactivate() {
    // Saindo do VTT: a música da mesa para na hora.
    _engine3.stop();
    super.deactivate();
  }

  @override
  void dispose() {
    if (_portraitPanel) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    }
    _autosave.stop();
    _broadcastTimer?.cancel();
    _clientSub?.cancel();
    widget.client?.close();
    _host?.stop();
    _table.dispose();
    _sync();
    if (widget.isDm) widget.saves.save(widget.save);
    _diceController.dispose();
    super.dispose();
  }

  /// Copia o estado da tela para o save (fichas e modo da mesa).
  void _sync() {
    _campaign['characters'] = _characters.map((c) => c.toJson()).toList();
    _campaign['tableMode'] = _mode.name;
  }

  void _changed() {
    setState(_sync);
    if (widget.isDm) {
      _campaign['assetPaths'] = [
        ..._world.assetPaths,
        for (final t in _tracks) if (t['kind'] == 'file') '${t['source']}',
      ];
      _checkCombatMusic();
      _autoPlay();
      _syncMusic();
      _broadcastSoon();
    } else {
      _sendToHost();
    }
  }

  Future<void> _save({bool silent = false}) async {
    _sync();
    await widget.saves.save(widget.save);
    _lastSaved = widget.save.updatedAt;
    if (!mounted) return;
    setState(() {});
    if (!silent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('campaign.saved'))));
    }
  }

  // ---------------------------------------------------------------- Dados

  void _log(Map<String, dynamic> entry) {
    final e = {...entry, 'at': DateTime.now().toIso8601String()};
    setState(() {
      _rollLog.insert(0, e);
      if (_rollLog.length > 100) _rollLog.removeRange(100, _rollLog.length);
    });
    if (widget.isDm) {
      _broadcastSoon();
    } else if (widget.client != null) {
      _pendingLog.add(e);
      _sendToHost();
    }
  }

  void _roll(String expr, {String? label}) {
    try {
      final r = _roller.roll(expr);
      _log({
        'label': ?label,
        'expr': expr,
        'total': r.total,
        'detail': r.breakdown,
        'crit': r.isNatural20 ? 'nat20' : (r.isNatural1 ? 'nat1' : null),
      });
      _show3d(label ?? expr, r); // d20: dado 3D e sons
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _rollLine(Character c, String label, StatLine line) {
    final s = context.strings;
    final who = '${c.name} · $label';
    if (line.autoFail != null) {
      _log({
        'label': who,
        'expr': s.t('sheet.autoFail', {'cond': s.pick(_engine.conditionDef(line.autoFail!)?['name'])}),
        'total': '✕',
        'detail': '',
        'crit': 'nat1',
      });
      return;
    }
    var expr = line.rollExpression(_engine.checkDice);
    // Rolagem com d20 único: detecta crítico/falha natural mesmo com modificador.
    final r = _roller.roll(expr);
    final natural = r.groups.isNotEmpty && r.groups.first.sides == 20 && r.groups.first.kept.length == 1
        ? r.groups.first.kept.first
        : null;
    final modeText = switch (line.mode) {
      RollMode.advantage => ' (${s.t('roll.advantage')})',
      RollMode.disadvantage => ' (${s.t('roll.disadvantage')})',
      RollMode.normal => '',
    };
    expr = '$expr$modeText';
    _log({
      'label': who,
      'expr': expr,
      'total': r.total,
      'detail': r.breakdown,
      'crit': natural == 20 ? 'nat20' : (natural == 1 ? 'nat1' : null),
    });
    _show3d(who, r);
  }

  /// Dado 3D para testes (d20); dano e outras rolagens não animam.
  void _show3d(String label, DiceResult r, {String? extra}) {
    final st = AppSettingsScope.of(context);
    if (r.groups.isEmpty || r.groups.first.sides != 20) return;
    final g = r.groups.first;
    final natural = g.kept.length == 1 ? g.kept.first : null;
    // Sons escolhidos pelo usuário: rolagem quando o dado começa a girar e
    // crítico só depois que o valor aparece (fim da animação).
    final vol = st.effectiveSfxVolume;
    Sfx.diceRoll(st.sfxDice, vol);
    if (natural == 20) {
      Future<void>.delayed(Duration(milliseconds: st.dice3d ? 1350 : 250), () => Sfx.criticalHit(st.sfxCrit, vol));
    }
    if (!st.dice3d) return;
    final mod = r.total - g.subtotal;
    showDiceRoll(
      context,
      naturals: g.rolls.take(2).toList(),
      sides: 20,
      label: label,
      resultText: '${g.kept.join('+')}${mod == 0 ? '' : (mod > 0 ? ' + $mod' : ' − ${-mod}')} = ${r.total}${extra ?? ''}',
      style: DiceStyle(fill: Color(st.diceFill), edge: Color(st.diceEdge), edgeWidth: st.diceEdgeWidth),
      critical: natural == 20,
      fumble: natural == 1,
    );
  }

  /// Ataque com arma: rola acerto e dano juntos (crítico natural da 5e dobra
  /// os dados) e registra os efeitos ao acertar para o mestre aplicar no alvo.
  void _rollAttack(Character c, Attack atk, String label) {
    final s = context.strings;
    final expr = atk.line.rollExpression(_engine.checkDice);
    final r = _roller.roll(expr);
    final natural = r.groups.isNotEmpty && r.groups.first.sides == 20 && r.groups.first.kept.length == 1
        ? r.groups.first.kept.first
        : null;
    final crit = natural == 20;
    var dmgExpr = atk.damage;
    if (crit && !_engine.runeModel) {
      dmgExpr = dmgExpr.replaceAllMapped(
          RegExp(r'(\d+)d(\d+)'), (m) => '${int.parse(m[1]!) * 2}d${m[2]}');
    }
    final dmg = _roller.roll(dmgExpr);
    final types = (_engine.system.raw['damageTypes'] as Map?) ?? const {};
    _log({
      'label': '${c.name} · $label',
      'expr': '$expr${atk.line.mode == RollMode.normal ? '' : ' (${s.t('roll.${atk.line.mode.name}')})'}',
      'total': r.total,
      'detail': r.breakdown,
      'crit': crit ? 'nat20' : (natural == 1 ? 'nat1' : null),
      'damage': dmg.total,
      'damageDetail': '$dmgExpr = ${dmg.breakdown} ${s.pick(types[atk.damageType] ?? atk.damageType)}',
      if (atk.onHit.isNotEmpty) 'onHit': atk.onHit,
    });
    _show3d('${c.name} · $label', r, extra: '  ·  ${s.t('atk.damage')} ${dmg.total}');
  }

  Future<void> _applyEffect(Map effect) async {
    final s = context.strings;
    final cond = _engine.conditionDef('${effect['condition']}');
    if (cond == null) return;
    final target = await showDialog<Character>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('atk.applyTo', {'cond': s.pick(cond['name'])})),
        children: [
          for (final ch in _characters)
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, ch), child: Text(ch.name)),
        ],
      ),
    );
    if (target == null || !mounted) return;
    _engine.addCondition(target, cond['id'] as String, value: (effect['value'] as num?)?.toInt() ?? 1);
    _changed();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(s.t('atk.applied', {'cond': s.pick(cond['name']), 'name': target.name}))));
  }

  List<Map<String, dynamic>> get _itemLibrary {
    final raw = _campaign['itemLibrary'];
    if (raw is List<Map<String, dynamic>>) return raw;
    final list = ((raw as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    _campaign['itemLibrary'] = list;
    return list;
  }

  // ---------------------------------------------------------------- Personagens

  Future<void> _newCharacter() async {
    final created = await showDialog<Character>(
      context: context,
      builder: (_) => NewCharacterDialog(engine: _engine),
    );
    if (created == null) return;
    _characters.add(created);
    _selectedId = created.id;
    _changed();
    if (mounted) await _openSheet(created);
  }

  Future<void> _deleteCharacter(Character c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(ctx.tr('sheet.deleteConfirm', {'name': c.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('saves.delete'))),
        ],
      ),
    );
    if (ok != true) return;
    _characters.remove(c);
    _changed();
  }

  /// Oferece o level up ao jogador. Em modo por turnos ou combate, só avisa
  /// e a oferta volta quando a mesa retornar à exploração.
  Future<void> _offerLevelUp(Character c) async {
    if (!_engine.levelUpAvailable(c) || !mounted) return;
    final s = context.strings;
    if (_engine.levelUpBlocked(_mode)) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.t('sheet.levelUpLater', {'name': c.name}))));
      return;
    }
    // Assistente: habilidades, escolhas, talentos e aumentos de atributo.
    final choices = await showLevelUpDialog(context, engine: _engine, character: c);
    if (choices == null || !mounted) return;
    final classChoice = choices.classId;
    final result = _engine.levelUp(c, _mode, classId: _engine.allowsMulticlass ? classChoice : null);
    applyLevelUpChoices(_engine, c, choices);
    // Habilidades de classe novas neste nível.
    final entry = _engine.classEntries(c).where((x) => x['classId'] == (classChoice ?? c.classId)).firstOrNull;
    final newFeatures = entry == null
        ? const <Map<String, dynamic>>[]
        : _engine.featuresFor(c, entry).where((f) => f['level'] == entry['level']).toList();
    _changed();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('sheet.levelUpDone',
            {'name': c.name, 'level': '${result.newLevel}', 'hp': '${result.hpGained}'})),
        content: result.features.isEmpty && newFeatures.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final f in newFeatures)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.workspace_premium, color: HubColors.gold),
                      title: Text(s.pick(f['name'])),
                    ),
                  for (final f in result.features)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.auto_awesome, color: HubColors.gold),
                      title: Text(s.pick(f)),
                    ),
                ],
              ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      ),
    );
    // Pode haver mais de um nível pendente (ex.: muito XP de uma vez).
    if (_engine.levelUpAvailable(c)) await _offerLevelUp(c);
  }

  Future<void> _setMode(TableMode mode) async {
    setState(() => _mode = mode);
    _music['combatState'] = 'normal';
    _sync();
    _autoPlay(force: true);
    if (mode == TableMode.exploration) {
      for (final c in List.of(_characters)) {
        await _offerLevelUp(c);
      }
    }
  }

  Future<void> _openHost() => showDialog<void>(
        context: context,
        builder: (_) => _HostDialog(
          code: _roomCode,
          session: _host,
          onStart: (password) async {
            final h = HostSession(
              code: _roomCode,
              password: password,
              welcome: _welcome,
              onAction: _applyPlayerAction,
            );
            await h.start();
            h.players.addListener(_onPlayersChanged);
            setState(() => _host = h);
            return h;
          },
          onStop: () async {
            await _host?.stop();
            setState(() => _host = null);
          },
        ),
      );

  // ---------------------------------------------------------------- Layout

  /// Painéis da barra lateral. No desktop abrem como janelas flutuantes
  /// sobre a mesa; no celular, como painel ao lado da mesa (sem nova página).
  static const _panels = ['sheets', 'rules', 'dice', 'bestiary', 'itemc', 'help', 'settings', 'items', 'maps', 'map', 'world', 'music'];
  static const _dmPanels = {'items', 'maps', 'map', 'world', 'music'};
  final List<String> _openWindows = [];
  final Map<String, Rect> _windowRects = {};
  String? _mobilePanel;
  bool _diceDocked = true;

  bool get _isDm => widget.isDm;

  IconData _panelIcon(String id) => switch (id) {
        'sheets' => Icons.badge_outlined,
        'inventory' => Icons.backpack_outlined,
        'rules' => Icons.menu_book_outlined,
        'dice' => Icons.casino_outlined,
        'items' => Icons.auto_fix_high,
        'map' => Icons.edit_location_alt_outlined,
        'settings' => Icons.tune,
        'maps' => Icons.collections_outlined,
        'world' => _starMap ? Icons.public : Icons.travel_explore,
        'music' => Icons.queue_music,
        'bestiary' => Icons.pest_control_outlined,
        'itemc' => Icons.inventory_2_outlined,
        'help' => Icons.help_outline,
        _ => Icons.circle,
      };

  bool _panelAllowed(String id) => !_dmPanels.contains(id) || _isDm;

  /// No celular, fichas e listas abrem em retrato (tela cheia); a mesa, o
  /// editor de mapa e o mapa-mundi ficam em paisagem.
  static const _portraitPanels = {'sheets', 'rules', 'dice', 'bestiary', 'itemc', 'help', 'items', 'maps', 'music', 'settings'};

  bool get _phone => Platform.isAndroid || Platform.isIOS;
  bool get _portraitPanel => _phone && _mobilePanel != null && _portraitPanels.contains(_mobilePanel);

  void _applyOrientation() {
    if (!_phone) return;
    SystemChrome.setPreferredOrientations(_portraitPanel
        ? [DeviceOrientation.portraitUp]
        : [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }

  void _setMobilePanel(String? id) {
    setState(() => _mobilePanel = id);
    _applyOrientation();
  }

  void _togglePanel(String id, {required bool desktop}) {
    if (!desktop) {
      _setMobilePanel(_mobilePanel == id ? null : id);
      return;
    }
    setState(() {
      if (id == 'dice') {
        _diceDocked = !_diceDocked;
        return;
      }
      if (_openWindows.remove(id)) return;
      _openWindows.add(id);
    });
  }

  Rect _defaultRect(String id, Size area) {
    final w = switch (id) { 'sheets' => 340.0, 'rules' => 820.0, 'items' => 520.0, 'world' => 400.0, 'music' => 420.0, _ => 380.0 };
    final h = switch (id) { 'map' => area.height - 24, 'items' => 560.0, _ => 620.0 };
    final x = id == 'map' ? area.width - w - 12 : 24.0 + _openWindows.indexOf(id) * 28;
    return Rect.fromLTWH(x.clamp(0, area.width - 200), 12.0 + (id == 'map' ? 0 : _openWindows.indexOf(id) * 28),
        w.clamp(320, area.width - 16), h.clamp(240, area.height - 16));
  }

  String _panelTitle(AppStrings s, String id) => id == 'world' && _starMap ? s.t('side.stars') : s.t('side.$id');

  Widget _panelContent(String id, {required bool desktop}) {
    switch (id) {
      case 'sheets':
        return _buildSheets(context, desktop);
      case 'rules':
        return RulesPanel(system: widget.system);
      case 'dice':
        return _dicePanel();
      case 'items':
        return ItemLibraryPanel(engine: _engine, library: _itemLibrary, characters: _characters, onChanged: _changed);
      case 'settings':
        return GameSettingsPanel(isDm: _isDm, systemId: widget.system.id);
      case 'maps':
        return MapsListPanel(controller: _table);
      case 'world':
        return WorldPanel(
          world: _world,
          stars: _starMap,
          viewing: _dmWorldView,
          onView: (v) => setState(() => _dmWorldView = v),
          selectedId: _worldSelected,
          onSelect: (id) => setState(() => _worldSelected = id),
          drawingRegion: _drawingRegion,
          onDraw: (id) => setState(() => _drawingRegion = id),
          onChanged: _changed,
        );
      case 'music':
        return MusicPanel(music: _music, onPlay: _playTrack, onStop: _stopMusic, onChanged: _changed);
      case 'map':
        return MapEditorPanel(controller: _table);
      case 'help':
        return HelpPanel(isDm: _isDm);
      case 'itemc':
        return ItemCompendiumPanel(engine: _engine, isDm: _isDm, characters: _characters, onChanged: _changed);
      case 'bestiary':
        return ListenableBuilder(
          listenable: _table,
          builder: (context, _) => BestiaryPanel(
            systemId: widget.system.id,
            isDm: _isDm,
            present: [
              for (final t in _table.map.tokens)
                if (t.creature != null && !t.hidden) {...t.creature!, 'hpNow': t.creature!['hpNow'] ?? t.creature!['hp']},
            ],
            onRoll: (label, expr) => _roll(expr, label: label),
            custom: _customCreatures,
            onCustomChanged: _changed,
          ),
        );
    }
    return const SizedBox.shrink();
  }

  Widget _dicePanel() => _DicePanel(
        system: widget.system,
        controller: _diceController,
        log: _rollLog,
        onRoll: (e) => _roll(e),
        engine: _engine,
        onApplyEffect: _applyEffect,
      );

  /// Mestre: a ficha pode ser arrastada para o mapa e vira o token do personagem.
  Widget _draggableSheet(Character ch, Widget child) {
    if (!_isDm) return child;
    final feedback = Material(
      color: Colors.transparent,
      child: Transform.translate(
        offset: const Offset(-22, -22),
        child: CircleAvatar(
          radius: 22,
          backgroundColor: HubColors.goldDeep,
          child: Text(ch.name.isEmpty ? '?' : ch.name[0].toUpperCase(),
              style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
        ),
      ),
    );
    return _phoneDrag
        ? LongPressDraggable<CharacterDrag>(
            data: CharacterDrag(ch.id),
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: feedback,
            child: child,
          )
        : Draggable<CharacterDrag>(
            data: CharacterDrag(ch.id),
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: feedback,
            child: child,
          );
  }

  bool get _phoneDrag => Platform.isAndroid || Platform.isIOS;


  /// Jogadores só veem/editam as próprias fichas; o mestre vê todas.
  List<Character> get _visibleCharacters =>
      _isDm ? _characters : _characters.where((c) => c.owner == widget.playerName).toList();

  Widget _tableView(Character? c) => TableView(
        controller: _table,
        engine: _engine,
        campaign: _campaign,
        campaignId: widget.save.id,
        characters: _characters,
        mode: _mode,
        selectedCharacterId: c?.id,
        onSelectCharacter: (id) => setState(() => _selectedId = id),
        onLog: _log,
        onSelectToken: (id) {
          if (_dmTokenId != id) setState(() => _dmTokenId = id);
        },
        isDm: _isDm,
        playerName: widget.playerName,
      );

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final sys = widget.system;
    final size = MediaQuery.sizeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _engine3.volume = _musicVolume;
    });
    final desktop = !isMobile && size.width > 1000;
    CampaignItems.library = _itemLibrary;
    CampaignItems.onChanged = _changed;
    final t = _lastSaved;
    final savedLabel = t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final c = _selected;

    // Mestre: a hotbar é a do token selecionado (personagem ou criatura);
    // sem token selecionado, sem hotbar. Jogadores: o próprio personagem.
    final dmToken = _isDm ? _table.map.tokens.where((t) => t.id == _dmTokenId).firstOrNull : null;
    final barChar = _isDm ? _characters.where((x) => x.id == dmToken?.characterId).firstOrNull : c;
    final bar = _isDm && dmToken?.creature != null && barChar == null
        ? CreatureBar(
            key: ValueKey('cbar-${dmToken!.id}'),
            engine: _engine,
            token: dmToken,
            mode: _mode,
            onRoll: (label, expr) => _roll(expr, label: label),
            onLog: _log,
            onChanged: () => _table.save(),
            collapsible: !desktop,
          )
        : barChar == null
        ? const SizedBox.shrink()
        : ActionBar(
            key: ValueKey('bar-${barChar.id}'),
            engine: _engine,
            character: barChar,
            mode: _mode,
            onRoll: (label, line) => _rollLine(barChar, label, line),
            onChanged: _changed,
            collapsible: !desktop,
            onAttack: (atk, label) => _rollAttack(barChar, atk, label),
            onOpenSheet: () => _openSheet(barChar),
            onLog: _log,
            combat: _campaign['combat'] as Map<String, dynamic>?,
          );

    final showWorld = _isDm ? _dmWorldView : _world.shown;
    final table = showWorld
        ? WorldMapView(
            key: ValueKey('world-${_world.data.hashCode}'),
            world: _world,
            stars: _starMap,
            isDm: _isDm,
            onChanged: _changed,
            resolve: widget.client?.localAsset,
            drawingRegion: _isDm ? _drawingRegion : null,
            onRegionPoint: (pt) {
              final r = _world.regions.where((x) => x['id'] == _drawingRegion).firstOrNull;
              if (r == null) return;
              final pts = ((r['points'] as List?) ?? const []).toList()..add([pt.dx, pt.dy]);
              r['points'] = pts;
              _changed();
            },
            selectedId: _worldSelected,
            onSelect: (id) => setState(() => _worldSelected = id),
          )
        : _tableView(c);

    final sidebar = Container(
      width: 60,
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: HubColors.panel.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.3)),
      ),
      child: SingleChildScrollView(
        child: Column(children: [
          for (final id in _panels.where(_panelAllowed)) ...[
            if (id == 'items') const Divider(indent: 12, endIndent: 12),
            Tooltip(
              message: '${_panelTitle(s, id)}${_dmPanels.contains(id) ? ' · ${s.t('side.dmOnly')}' : ''}',
              child: IconButton(
                key: ValueKey('side-$id'),
                isSelected: desktop
                    ? (id == 'dice' ? _diceDocked : _openWindows.contains(id))
                    : _mobilePanel == id,
                style: IconButton.styleFrom(
                  backgroundColor: (desktop
                          ? (id == 'dice' ? _diceDocked : _openWindows.contains(id))
                          : _mobilePanel == id)
                      ? HubColors.gold.withValues(alpha: 0.22)
                      : null,
                ),
                icon: Icon(_panelIcon(id), color: _dmPanels.contains(id) ? const Color(0xFFE8A0FF) : HubColors.gold),
                onPressed: () => _togglePanel(id, desktop: desktop),
              ),
            ),
            const SizedBox(height: 4),
          ],
        ]),
      ),
    );

    Widget main;
    if (desktop) {
      main = LayoutBuilder(builder: (context, box) {
        final area = Size(box.maxWidth, box.maxHeight);
        return Stack(children: [
          Positioned.fill(child: table),
          for (final id in _openWindows)
            FloatingWindow(
              key: ValueKey('win-$id'),
              title: _panelTitle(s, id),
              icon: _panelIcon(id),
              rect: _windowRects[id] ?? _defaultRect(id, area),
              onMove: (r) => setState(() => _windowRects[id] = r),
              onClose: () => setState(() => _openWindows.remove(id)),
              onFocus: () {
                if (_openWindows.last != id) {
                  setState(() => _openWindows
                    ..remove(id)
                    ..add(id));
                }
              },
              child: _panelContent(id, desktop: true),
            ),
        ]);
      });
    } else {
      final full = _portraitPanel;
      final panelWidth = full ? size.width : (size.width * 0.55).clamp(300.0, 560.0);
      main = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_mobilePanel != null)
          Container(
            width: full ? null : panelWidth,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: HubColors.panel.withValues(alpha: 0.97),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: HubColors.gold.withValues(alpha: 0.35)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              Container(
                height: 36,
                color: HubColors.panelLight,
                padding: const EdgeInsets.only(left: 10),
                child: Row(children: [
                  Icon(_panelIcon(_mobilePanel!), size: 16, color: HubColors.gold),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_panelTitle(s, _mobilePanel!), overflow: TextOverflow.ellipsis)),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => _setMobilePanel(null),
                  ),
                ]),
              ),
              Expanded(child: _panelContent(_mobilePanel!, desktop: false)),
            ]),
          ),
        if (full) const SizedBox.shrink() else Expanded(child: table),
      ]);
      if (full) {
        // Retrato: o painel ocupa a largura toda ao lado da barra lateral.
        main = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: (main as Row).children.first),
        ]);
      }
    }

    return HubScaffold(
      inGame: true,
      title: '${widget.save.campaignName} · ${sys.shortName}${_isDm ? '' : ' · ${widget.playerName}'}',
      maxWidth: 4000,
      actions: [
        if (_isDm)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Tooltip(
              message: s.t('campaign.autosave'),
              child: Row(children: [
                const Icon(Icons.autorenew, size: 18, color: HubColors.textMuted),
                const SizedBox(width: 4),
                Text(savedLabel, style: const TextStyle(color: HubColors.textMuted)),
              ]),
            ),
          ),
        if (_isDm) IconButton(tooltip: s.t('common.save'), onPressed: _save, icon: const Icon(Icons.save)),
        if (_isDm)
          ValueListenableBuilder<List<String>>(
            valueListenable: _host?.players ?? ValueNotifier(const []),
            builder: (context, players, _) => IconButton(
              tooltip: _host == null ? s.t('campaign.host') : s.t('net.playersOnline', {'n': '${players.length}'}),
              onPressed: _openHost,
              icon: Badge(
                isLabelVisible: _host != null,
                label: Text('${players.length}'),
                child: Icon(Icons.wifi_tethering, color: _host != null ? const Color(0xFF4CD964) : null),
              ),
            ),
          ),
        const SizedBox(width: 8),
      ],
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          sidebar,
          Expanded(
            child: Column(children: [
              if (_isDm)
                _ModeBar(mode: _mode, onChanged: _setMode)
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: Chip(label: Text('${s.t('mode.title')}: ${s.t('mode.${_mode.name}')}')),
                ),
              if (_isDm)
                for (final player in _waitingPlayers)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: HubColors.arcane.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(children: [
                      const Icon(Icons.hourglass_top, size: 18, color: HubColors.gold),
                      const SizedBox(width: 8),
                      Expanded(child: Text(s.t('player.waitingDm', {'name': player}))),
                      FilledButton.tonal(onPressed: () => _giveSheetTo(player), child: Text(s.t('player.giveSheet'))),
                    ]),
                  ),
              if (!_isDm && _waitingForSheet && !_hasOwnSheet(widget.playerName))
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: HubColors.arcane.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(children: [
                    const Icon(Icons.hourglass_top, size: 18, color: HubColors.gold),
                    const SizedBox(width: 8),
                    Expanded(child: Text(s.t('player.waitingSelf'))),
                    TextButton(
                      onPressed: () {
                        _askedSheet = false;
                        _checkPlayerSheet();
                      },
                      child: Text(s.t('player.create')),
                    ),
                  ]),
                ),
              if (_music['now'] is Map)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Chip(
                      avatar: Icon(_engine3.muted ? Icons.volume_off : Icons.graphic_eq, size: 16, color: HubColors.gold),
                      label: Text('♪ ${(_music['now'] as Map)['title']}'),
                    ),
                  ),
                ),
              if (!_isDm && _world.shown)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(s.t('world.playersHint'), style: const TextStyle(color: HubColors.textMuted, fontSize: 12)),
                ),
              const SizedBox(height: 6),
              Expanded(child: main),
              bar,
            ]),
          ),
          if (desktop && _diceDocked) ...[
            const SizedBox(width: 8),
            SizedBox(width: 320, child: _dicePanel()),
          ],
        ]),
      ),
    );
  }

  Widget _buildSheets(BuildContext context, bool wide) {
    final s = context.strings;
    final c = _selected;
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        if (_visibleCharacters.isEmpty)
          Padding(padding: const EdgeInsets.all(12), child: Text(s.t('sheet.none'))),
        for (final ch in _visibleCharacters)
          _draggableSheet(
            ch,
            _SheetListTile(
              character: ch,
              selected: ch.id == c?.id,
              levelUp: _engine.levelUpAvailable(ch),
              onTap: () => setState(() => _selectedId = ch.id),
              onOpen: () => _openSheet(ch),
              onExport: () => _exportCharacter(ch),
              onDelete: _isDm ? () => _deleteCharacter(ch) : null,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text(s.t(_isDm ? 'sheet.listHintDm' : 'sheet.listHint'),
              style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ),
        if (_isDm)
          OutlinedButton.icon(
            onPressed: _newCharacter,
            icon: const Icon(Icons.person_add),
            label: Text(s.t('sheet.new')),
          ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: _importCharacter,
          icon: const Icon(Icons.file_open_outlined),
          label: Text(s.t('sheet.import')),
        ),
      ],
    );
  }

  /// Salva a ficha num arquivo (com as imagens), para levar a outra mesa.
  Future<void> _exportCharacter(Character ch) async {
    final s = context.strings;
    final text = SheetFile.encode(ch, widget.system.id);
    final name = '${ch.name.replaceAll(RegExp(r'[^\w\- ]'), '').trim().replaceAll(' ', '_')}.hubsheet.json';
    try {
      final uri = await FilePicker.saveFile(
        dialogTitle: s.t('sheet.export'),
        fileName: name.isEmpty ? 'ficha.hubsheet.json' : name,
        bytes: utf8.encode(text),
      );
      final path = uri == null ? null : (uri.scheme == 'file' ? uri.toFilePath() : uri.toString());
      if (path != null && isDesktop && uri!.scheme == 'file' && !File(path).existsSync()) await File(path).writeAsString(text);
      if (path != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('sheet.exported', {'path': path}))));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Abre um arquivo de ficha. O jogador importa para si; o mestre, para a mesa.
  Future<void> _importCharacter() async {
    final s = context.strings;
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final path = picked.firstOrNull?.path;
    if (path == null || !mounted) return;
    try {
      final bytes = await File(path).readAsBytes();
      final r = await SheetFile.decode(utf8.decode(bytes), (b, ext) => ImageStore.saveBytes(b, 'characters', ext));
      if (!mounted) return;
      if (r.systemId.isNotEmpty && r.systemId != widget.system.id) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: Text(s.t('sheet.importOtherSystem', {'system': r.systemId})),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.confirm'))),
            ],
          ),
        );
        if (ok != true) return;
      }
      final ch = r.character;
      if (!_isDm) {
        ch.owner = widget.playerName;
        setState(() {
          _characters.add(ch);
          _selectedId = ch.id;
          _sync();
        });
        widget.client?.send({'newCharacter': ch.toJson()});
        _sendToHost();
      } else {
        setState(() {
          _characters.add(ch);
          _selectedId = ch.id;
        });
        _changed();
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('sheet.imported', {'name': ch.name}))));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('sheet.importFailed'))));
    }
  }

  /// Abre a ficha inteira numa janela (duplo clique na lista ou na hotbar).
  Future<void> _openSheet(Character ch) async {
    setState(() => _selectedId = ch.id);
    final size = MediaQuery.sizeOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          insetPadding: EdgeInsets.all(size.width < 700 ? 8 : 24),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: min(1000, size.width - 16),
            height: size.height - 48,
            child: Stack(children: [
              Positioned.fill(
                child: CharacterSheet(
                  key: ValueKey('dlg-${ch.id}'),
                  engine: _engine,
                  character: ch,
                  mode: _mode,
                  onChanged: () {
                    _changed();
                    setLocal(() {});
                  },
                  onRoll: (label, line) => _rollLine(ch, label, line),
                  onLevelUp: () async {
                    await _offerLevelUp(ch);
                    setLocal(() {});
                  },
                  onDelete: () async {
                    Navigator.pop(ctx);
                    await _deleteCharacter(ch);
                  },
                  onLog: _log,
                  isDm: _isDm,
                ),
              ),
              Positioned(
                right: 4,
                top: 4,
                child: IconButton.filledTonal(
                  tooltip: ctx.tr('common.close'),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

/// Item da lista de fichas: imagem do token (se houver) e nome.
class _SheetListTile extends StatelessWidget {
  const _SheetListTile({
    required this.character,
    required this.selected,
    required this.levelUp,
    required this.onTap,
    required this.onOpen,
    required this.onExport,
    this.onDelete,
  });

  final Character character;
  final bool selected;
  final bool levelUp;
  final VoidCallback onTap;
  final VoidCallback onOpen;
  final VoidCallback onExport;

  /// Só o mestre apaga fichas.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = character;
    final img = c.tokenImage;
    final hasImg = img != null && File(img).existsSync();
    return Card(
      color: selected ? HubColors.panelLight : HubColors.panel,
      child: GestureDetector(
        onDoubleTap: onOpen,
        child: ListTile(
          dense: true,
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: HubColors.goldDeep,
            backgroundImage: hasImg ? FileImage(File(img)) : null,
            child: hasImg
                ? null
                : Text(c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
          ),
          title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: c.owner == 'DM' ? null : Text(c.owner, style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (levelUp) const Icon(Icons.upgrade, size: 18, color: HubColors.gold),
            IconButton(
              tooltip: context.tr('sheet.open'),
              icon: const Icon(Icons.open_in_full, size: 18),
              onPressed: onOpen,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 18),
              onSelected: (v) => v == 'export' ? onExport() : onDelete?.call(),
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: 'export',
                  child: ListTile(dense: true, leading: const Icon(Icons.save_alt), title: Text(ctx.tr('sheet.export'))),
                ),
                if (onDelete != null)
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.delete_outline, color: HubColors.ember),
                      title: Text(ctx.tr('sheet.delete'), style: const TextStyle(color: HubColors.ember)),
                    ),
                  ),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

class _ModeBar extends StatelessWidget {
  const _ModeBar({required this.mode, required this.onChanged});
  final TableMode mode;
  final ValueChanged<TableMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    IconData icon(TableMode m) => switch (m) {
          TableMode.exploration => Icons.explore,
          TableMode.turns => Icons.hourglass_bottom,
          TableMode.combat => Icons.sports_kabaddi,
        };
    return Row(children: [
      Text(s.t('mode.title'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(width: 12),
      Flexible(
        // Em telas estreitas encolhe em vez de estourar.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SegmentedButton<TableMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in TableMode.values)
                ButtonSegment(value: m, icon: Icon(icon(m)), label: Text(s.t('mode.${m.name}'))),
            ],
            selected: {mode},
            onSelectionChanged: (v) => onChanged(v.first),
          ),
        ),
      ),
    ]);
  }
}

class _DicePanel extends StatelessWidget {
  const _DicePanel({
    required this.system,
    required this.controller,
    required this.log,
    required this.onRoll,
    required this.engine,
    required this.onApplyEffect,
  });

  final GameSystem system;
  final TextEditingController controller;
  final List<dynamic> log;
  final ValueChanged<String> onRoll;
  final RulesEngine engine;
  final ValueChanged<Map> onApplyEffect;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final types = ((system.dice['types'] as List?) ??
            const ['d4', 'd6', 'd8', 'd10', 'd12', 'd20', 'd100'])
        .map((e) => e.toString())
        .toList();
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(s.t('campaign.dice')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final d in types)
                ActionChip(
                  avatar: const Icon(Icons.casino, size: 16),
                  label: Text(d),
                  onPressed: () => onRoll('1$d'),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9dDkKhHlL+\-% ]')),
                  ],
                  decoration: InputDecoration(isDense: true, hintText: s.t('campaign.rollHint')),
                  onSubmitted: onRoll,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => onRoll(controller.text), child: Text(s.t('campaign.roll'))),
            ]),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: log.length,
                itemBuilder: (_, i) {
                  final e = log[i] as Map;
                  final crit = e['crit'];
                  final color = crit == 'nat20'
                      ? HubColors.gold
                      : crit == 'nat1'
                          ? HubColors.ember
                          : HubColors.text;
                  return Opacity(
                    opacity: max(0.4, 1 - i * 0.07),
                    child: ListTile(
                      dense: true,
                      leading: SizedBox(
                        width: 44,
                        child: Text('${e['total']}',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
                      ),
                      title: Text(e['label'] as String? ?? '${e['expr']}'),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text([
                          if (e['label'] != null) '${e['expr']}',
                          if ('${e['detail']}'.isNotEmpty) '${e['detail']}',
                        ].join('  ')),
                        if (e['damage'] != null)
                          Text(
                            '${s.t('atk.damage')}: ${e['damage']}${crit == 'nat20' ? ' (${s.t('atk.crit')})' : ''}  ·  ${e['damageDetail']}',
                            style: const TextStyle(color: HubColors.ember, fontWeight: FontWeight.w600),
                          ),
                        for (final h in ((e['onHit'] as List?) ?? const []).whereType<Map>())
                          Builder(builder: (context) {
                            final cond = engine.conditionDef('${h['condition']}');
                            final save = h['save'] as Map?;
                            final saveDef = engine.saves.where((sv) => sv['id'] == save?['attribute']).firstOrNull;
                            final name = s.pick(cond?['name'] ?? h['condition']);
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: ActionChip(
                                avatar: const Icon(Icons.flash_on, size: 16, color: HubColors.ember),
                                label: Text([
                                  s.t('atk.apply', {'cond': '$name${(h['value'] ?? 1) != 1 ? ' ${h['value']}' : ''}'}),
                                  if (save != null)
                                    s.t('atk.saveDc', {'save': s.pick(saveDef?['name'] ?? save['attribute']), 'dc': '${save['dc'] ?? '?'}'}),
                                ].join(' · ')),
                                onPressed: () => onApplyEffect(h),
                              ),
                            );
                          }),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HostDialog extends StatefulWidget {
  const _HostDialog({required this.code, required this.session, required this.onStart, required this.onStop});
  final String code;
  final HostSession? session;
  final Future<HostSession> Function(String password) onStart;
  final Future<void> Function() onStop;

  @override
  State<_HostDialog> createState() => _HostDialogState();
}

class _HostDialogState extends State<_HostDialog> {
  final _password = TextEditingController();
  late HostSession? _session = widget.session;
  List<String> _ips = const [];
  List<String> _ipv6 = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    HostSession.localAddresses().then((v) {
      if (mounted) setState(() => _ips = v);
    });
    HostSession.globalIPv6().then((v) {
      if (mounted) setState(() => _ipv6 = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final running = _session?.running ?? false;
    return AlertDialog(
      title: Text(s.t('host.title')),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.t('host.code'), style: const TextStyle(color: HubColors.textMuted)),
          Row(children: [
            SelectableText(widget.code,
                style: const TextStyle(fontFamily: headingFont, fontSize: 34, letterSpacing: 6, color: HubColors.gold)),
            IconButton(
              icon: const Icon(Icons.copy),
              onPressed: () => Clipboard.setData(ClipboardData(text: widget.code)),
            ),
          ]),
          const SizedBox(height: 8),
          if (!running)
            TextField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(labelText: s.t('host.password')),
              onChanged: (_) => setState(() {}),
            )
          else ...[
            Text(s.t('net.addresses'), style: const TextStyle(color: HubColors.textMuted)),
            SelectableText(
              [for (final ip in _ips) '$ip:${_session!.port}', '127.0.0.1:${_session!.port}'].join('\n'),
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            const SizedBox(height: 8),
            Text(s.t('net.internet'), style: const TextStyle(color: HubColors.textMuted)),
            ValueListenableBuilder<String>(
              valueListenable: _session!.routerStatus,
              builder: (context, status, _) => ValueListenableBuilder<String?>(
                valueListenable: _session!.publicIp,
                builder: (context, ip, _) {
                  final addr = ip == null ? null : '$ip:${_session!.port}';
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (addr != null && status == 'ok')
                      Row(children: [
                        SelectableText(addr, style: const TextStyle(fontFamily: 'monospace', color: HubColors.gold)),
                        IconButton(
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () => Clipboard.setData(ClipboardData(text: addr)),
                        ),
                      ]),
                    ValueListenableBuilder<String>(
                      valueListenable: _session!.p2pStatus,
                      builder: (context, p2p, _) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(children: [
                          Icon(
                            p2p == 'ready' ? Icons.check_circle : (p2p == 'starting' ? Icons.hourglass_top : Icons.error_outline),
                            size: 16,
                            color: p2p == 'ready' ? const Color(0xFF4CAF50) : (p2p == 'starting' ? HubColors.textMuted : HubColors.ember),
                          ),
                          const SizedBox(width: 6),
                          Expanded(child: Text(s.t('net.p2p.$p2p'), style: const TextStyle(fontSize: 12))),
                        ]),
                      ),
                    ),
                    if (_ipv6.isNotEmpty) ...[
                      Text(s.t('net.ipv6'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                      SelectableText(
                        _ipv6.map((a) => '[$a]:${_session!.port}').join('\n'),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      ),
                    ],
                    Text(
                      s.t('net.router.$status', {'port': '${_session!.port}'}),
                      style: TextStyle(
                        fontSize: 12,
                        color: status == 'ok' ? const Color(0xFF4CAF50) : (status == 'trying' ? HubColors.textMuted : HubColors.ember),
                      ),
                    ),
                  ]);
                },
              ),
            ),
            const SizedBox(height: 8),
            Text(s.t('net.players'), style: const TextStyle(color: HubColors.textMuted)),
            ValueListenableBuilder<List<String>>(
              valueListenable: _session!.players,
              builder: (context, players, _) => players.isEmpty
                  ? Text(s.t('net.noPlayers'))
                  : Wrap(spacing: 6, children: [
                      for (final pl in players)
                        Chip(
                          avatar: const Icon(Icons.person, size: 16),
                          label: Text(pl),
                          deleteIcon: const Icon(Icons.person_remove, size: 16),
                          deleteButtonTooltipMessage: s.t('net.kick'),
                          onDeleted: () => _session!.kick(pl),
                        ),
                    ]),
            ),
          ],
          const SizedBox(height: 12),
          Text(s.t('net.hostNote'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.close'))),
        if (running)
          TextButton(
            onPressed: () async {
              await widget.onStop();
              if (mounted) setState(() => _session = null);
            },
            child: Text(s.t('net.stop'), style: const TextStyle(color: HubColors.ember)),
          )
        else
          FilledButton(
            onPressed: _password.text.length >= 4 && !_busy
                ? () async {
                    setState(() => _busy = true);
                    try {
                      final session = await widget.onStart(_password.text);
                      if (mounted) setState(() => _session = session);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                      }
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  }
                : null,
            child: Text(s.t('host.start')),
          ),
      ],
    );
  }
}
