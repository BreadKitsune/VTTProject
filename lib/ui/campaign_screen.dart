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
import '../combat/feature_effects.dart';
import '../combat/ability_actions.dart';
import '../combat/action_template.dart' show ActionCheck, ActionShape;
import '../combat/movement_modes.dart';
import '../combat/combat.dart';
import '../combat/spell_info.dart';
import '../combat/targeting.dart';
import '../games/translations.dart' show originalText;
import '../core/dice.dart';
import '../audio/music_engine.dart';
import '../core/image_store.dart';
import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import '../games/bestiary.dart';
import '../games/game_system.dart';
import '../net/net_session.dart';
import '../rules/character.dart';
import '../rules/rules_engine.dart';
import '../saves/save_repository.dart';
import '../table/table_map.dart';
import 'items/item_editor.dart';
import 'join_game_screen.dart' show AssetLoadingScreen, ConnectionErrorScreen;
import 'sheet/action_bar.dart';
import 'sheet/character_sheet.dart';
import 'sheet/creature_bar.dart';
import 'sheet/inventory_grid.dart';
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
import 'widgets/action_icon.dart' show TurnResourceIcon;
import '../combat/abilities.dart';
import '../combat/feature_effects.dart' show describeEffects;
import 'widgets/color_wheel.dart';
import 'widgets/floating_window.dart';
import 'widgets/rgb_border.dart';
import 'widgets/turn_clock.dart' show TurnClock;
import 'theme.dart';
import 'widgets/hub_widgets.dart';
import '../net/client_cache.dart';

/// Tela da campanha: fichas automatizadas, modo da mesa, regras do sistema
/// e rolador de dados, com autosave a cada 5 minutos. A mesa virtual
/// (mapa, tokens, fog of war) entra na etapa 3.
class CampaignScreen extends StatefulWidget {
  /// Sorteio fixo para testes de interface (null = aleatório).
  static Random? debugRandom;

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
  final _roller = DiceRoller(CampaignScreen.debugRandom);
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
  late final TableController _table = TableController(_campaign, onSaved: _changed, isClient: !widget.isDm)
    ..beforeTurn = (() => _snapshot(turn: true))
    ..onPing = _sendPing
    ..onLeaveReach = _onLeaveReach
    ..onCombatStart = _passivesOnCombatStart;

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
    // Compêndio de criaturas em memória: tokens antigos pegam dele as ações
    // das habilidades (ex.: sopro) que ainda não tinham.
    unawaited(Bestiary.load(widget.system.id).then((_) {
      if (mounted) setState(() {});
    }).catchError((Object _) {}));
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
        if (client.endReason == 'lost') {
          // Queda: tenta reconectar sozinho (o cache evita baixar tudo de novo).
          Navigator.of(context).pushReplacement(fadeRoute(AssetLoadingScreen(
            name: client.name,
            code: client.code,
            password: client.password,
            address: client.joinAddress,
            reconnect: true,
          )));
          return;
        }
        // Expulsão ou mestre encerrou: tela intermediária (sem sala fantasma).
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

  /// Jogador: dano/cura nos alvos e fim de turno, para o mestre aplicar.
  final List<Map<String, dynamic>> _pendingCombat = [];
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
      // Identifica a campanha para o cache do jogador.
      'campaignId': widget.save.id,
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
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, 'previous'),
            icon: const Icon(Icons.history),
            label: Text(s.t('player.previous')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, 'create'),
            icon: const Icon(Icons.person_add),
            label: Text(s.t('player.create')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'previous') unawaited(_requestPreviousSheet());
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
        widget.client?.send({'uploads': _uploadsFor([created]), 'newCharacter': _outgoing(created)});
        _sendToHost();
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

  /// Itens que o mestre deu e o jogador já viu (o primeiro estado só marca).
  final Set<String> _seenGifts = {};
  bool _giftsSeeded = false;

  /// Jogador: mostra "Você recebeu X" para os itens novos que o mestre deu.
  void _checkGifts() {
    final fresh = <(Character, Map<String, dynamic>)>[];
    final me = widget.playerName.trim().toLowerCase();
    for (final c in _characters) {
      if (c.owner != widget.playerName && c.name.trim().toLowerCase() != me) continue;
      for (final it in c.inventory) {
        final g = it['gift'];
        if (g == null) continue;
        if (_seenGifts.add('${c.id}|$g') && _giftsSeeded) fresh.add((c, it));
      }
    }
    _giftsSeeded = true;
    if (fresh.isEmpty || !mounted) return;
    final s = context.strings;
    final several = fresh.map((x) => x.$1.id).toSet().length > 1;
    final single = fresh.length == 1 && !several;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.card_giftcard, color: HubColors.gold, size: 40),
        title: Text(
          single ? s.t('gift.item', {'item': '${fresh.first.$2['name']}'}) : s.t('gift.title'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: headingFont, color: HubColors.gold),
        ),
        content: single
            ? null
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (c, it) in fresh)
                  ListTile(
                    dense: true,
                    leading: Icon(itemIcon(it), color: HubColors.gold),
                    title: Text('${(it['qty'] as num? ?? 1) > 1 ? '${it['qty']}× ' : ''}${it['name']}'),
                    subtitle: several ? Text(s.t('gift.for', {'name': c.name})) : null,
                  ),
              ]),
        actions: [
          if (single && fresh.first.$2['kind'] == 'reading')
            TextButton.icon(
              icon: const Icon(Icons.menu_book),
              label: Text(s.t('item.read')),
              onPressed: () {
                Navigator.pop(ctx);
                showReadingItem(context, fresh.first.$2);
              },
            ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      ),
    );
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
    _checkGifts();
    _checkReactionPrompts();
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
        // Fica salvo nos arquivos da campanha do mestre (não some ao fechar).
        final dest = await ImageStore.saveHashed(
            base64Decode('${e.value}'), p.join('campaigns', widget.save.id, 'players'), p.extension('${e.key}'));
        _playerUploads['$player|${e.key}'] = dest;
      } catch (_) {}
    }
    if (!mounted) return;
    // Caminho que o jogador mandou → arquivo aqui. Caminho desconhecido (do
    // computador do jogador, sem arquivo enviado): fica a imagem que já havia.
    String? mapImage(String? path, [String? current]) {
      if (path == null) return current;
      final up = _playerUploads['$player|$path'];
      if (up != null) return up;
      return File(path).existsSync() ? path : current;
    }
    final req = msg['requestSheet'];
    if (req is Map) unawaited(_askSheetRequest(player, Map<String, dynamic>.from(req), mapImage));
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
      incoming.tokenImage = mapImage(incoming.tokenImage, _characters[i].tokenImage);
      incoming.portraitImage = mapImage(incoming.portraitImage, _characters[i].portraitImage);
      _applyEffectDecisions(incoming);
      final rev = _revealedAt[incoming.id];
      if (rev != null && DateTime.now().difference(rev).inSeconds < 10) incoming.tags.remove('hiding');
      _characters[i] = incoming;
      touched = true;
      for (final fx in incoming.activeEffects.where((x) => x['pending'] == true && !_effectDecisions.containsKey(x['id']))) {
        _askEffect(player, incoming, fx);
      }
    }
    for (final raw in ((msg['tokens'] as List?) ?? const []).whereType<Map>()) {
      final map = _table.maps.where((m) => m.id == raw['mapId']).firstOrNull;
      final token = map?.tokens.where((t) => t.id == raw['id']).firstOrNull;
      final owner = _characters.where((c) => c.id == token?.characterId).firstOrNull?.owner;
      if (map == null || token == null || owner != player) continue;
      final x = (raw['x'] as num).toInt(), y = (raw['y'] as num).toInt();
      final ghost = token.translucent || _characters.any((c) => c.id == token.characterId && c.tags.contains('translucent'));
      if (token.x == x && token.y == y) continue;
      if (map.canEnter(x, y, translucent: ghost, size: token.sizeCategory, fly: fliesNow(token, _characters.where((c) => c.id == token.characterId).firstOrNull))) {
        final e = (raw['elev'] as num?)?.toInt();
        token
          ..x = x
          ..y = y
          ..elev = e != null && map.levelsAt(x, y).contains(e) ? e : null;
        touched = true;
      }
    }
    // Portas: só se abrir, não estiver trancada e houver token do jogador a 1 casa.
    for (final raw in ((msg['doors'] as List?) ?? const []).whereType<Map>()) {
      final map = _table.maps.where((m) => m.id == raw['mapId']).firstOrNull;
      final door = map?.doors.where((d) => d.id == raw['id']).firstOrNull;
      if (map == null || door == null || !door.openable) continue;
      final open = raw['open'] == true;
      if (open && door.locked) continue;
      final near = map.tokens.any((t) =>
          _characters.any((c) => c.id == t.characterId && c.owner == player) && map.nearDoor(door, t.x, t.y));
      if (!near || door.open == open) continue;
      door.open = open;
      map.layersChanged();
      touched = true;
    }
    if (((msg['combat'] as List?) ?? const []).any((a) => a is Map && a['float'] == null && a['ping'] == null)) _snapshot();
    for (final a in ((msg['combat'] as List?) ?? const []).whereType<Map>()) {
      if (a['endTurn'] == true) {
        final order = (_combatState?['order'] as List?) ?? const [];
        final cur = (_combatState?['current'] as int?) ?? 0;
        final entry = cur < order.length ? order[cur] as Map? : null;
        final tok = _table.map.tokens.where((t) => t.id == entry?['tokenId']).firstOrNull;
        final owner = _characters.where((c) => c.id == tok?.characterId).firstOrNull?.owner;
        if (owner == player) _table.requestNextTurn?.call();
        continue;
      }
      if (a['float'] is Map) {
        _pushFloat(Map<String, dynamic>.from(a['float'] as Map));
        touched = true;
        continue;
      }
      if (a['ping'] is Map) {
        _pushPing(Map<String, dynamic>.from(a['ping'] as Map)..['by'] = player);
        continue;
      }
      if (a['provoke'] is Map) {
        final pv = a['provoke'] as Map;
        final mover = _table.map.tokens.where((t) => t.id == pv['mover']).firstOrNull;
        final reactor = _table.map.tokens.where((t) => t.id == pv['reactor']).firstOrNull;
        if (mover != null && reactor != null && _canReact(reactor)) unawaited(_askCreatureReaction(reactor, mover));
        continue;
      }
      if (a['attacked'] is Map) {
        final at = a['attacked'] as Map;
        final tok = _table.map.tokens.where((t) => t.id == at['tokenId']).firstOrNull;
        if (tok != null) _notifyAttacked(tok, '${at['by']}', surprise: at['surprise'] == true, missed: at['missed'] == true, attackerId: at['byToken'] as String?);
        continue;
      }
      final tok = _table.map.tokens.where((t) => t.id == a['tokenId']).firstOrNull;
      final cb = tok == null ? null : _combatantOf(tok);
      if (cb == null) continue;
      final dmg = (a['damage'] as num?)?.toInt() ?? 0;
      final heal = (a['heal'] as num?)?.toInt() ?? 0;
      if (dmg > 0) cb.takeDamage(dmg);
      if (heal > 0) cb.heal(heal);
      if (a['condition'] is String) cb.addCondition(a['condition'] as String);
      touched = true;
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

  /// Jogador: imagens novas das fichas (escolhidas neste computador) vão
  /// junto, uma vez; as que vieram do mestre não voltam.
  Map<String, String> _uploadsFor(Iterable<Character> chars) {
    final client = widget.client;
    final uploads = <String, String>{};
    for (final c in chars) {
      for (final path in [c.tokenImage, c.portraitImage]) {
        if (path == null || _uploaded.contains(path) || client?.remoteOf(path) != null) continue;
        final f = File(path);
        if (!f.existsSync() || f.lengthSync() > 8 * 1024 * 1024) continue;
        uploads[path] = base64Encode(f.readAsBytesSync());
        _uploaded.add(path);
      }
    }
    return uploads;
  }

  /// Ficha para o mestre: imagens com o caminho dele. Imagem que ainda está
  /// chegando (null aqui) não apaga a do mestre.
  Map<String, dynamic> _outgoing(Character c) => _withRemoteImages(c.toJson(), c.id);

  Map<String, dynamic> _withRemoteImages(Map<String, dynamic> j, String id) {
    final client = widget.client;
    if (client == null) return j;
    for (final k in const ['tokenImage', 'portraitImage']) {
      final v = j[k];
      if (v is String) {
        j[k] = client.remoteOf(v) ?? v;
      } else if (v == null) {
        j[k] = client.remoteImage(id, k);
      }
    }
    return j;
  }

  Timer? _sheetsTimer;

  /// Guarda as fichas do jogador no cache (para pedir de novo depois).
  void _rememberSheetsSoon(List<Map<String, dynamic>> sheets) {
    final client = widget.client;
    if (client == null || sheets.isEmpty) return;
    _sheetsTimer?.cancel();
    _sheetsTimer = Timer(const Duration(seconds: 3), () {
      ClientCache.rememberSheets(client.cacheKey, widget.save.campaignName, [
        for (final c in _characters.where((c) => c.owner == widget.playerName)) c.toJson(),
      ]);
    });
  }

  /// Mestre: "X quer utilizar a ficha de Y, permitir?"
  Future<void> _askSheetRequest(
      String player, Map<String, dynamic> json, String? Function(String? path, [String? current]) mapImage) async {
    if (!mounted) return;
    final s = context.strings;
    final name = '${json['name'] ?? '?'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.badge_outlined, color: HubColors.gold, size: 36),
        title: Text(s.t('player.requestTitle')),
        content: Text(s.t('player.requestText', {'player': player, 'name': name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('player.deny'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('player.allow'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final existing = _characters.where((c) => c.id == json['id']).firstOrNull;
    if (existing != null) {
      // A ficha já está na campanha: só passa para o jogador.
      existing.owner = player;
    } else {
      final c = Character.fromJson(json)
        ..owner = player;
      c.tokenImage = mapImage(c.tokenImage);
      c.portraitImage = mapImage(c.portraitImage);
      _characters.add(c);
    }
    _waitingPlayers.remove(player);
    _changed();
  }

  /// Jogador esperando: escolhe uma ficha que já usou e pede ao mestre.
  Future<void> _requestPreviousSheet() async {
    final s = context.strings;
    final list = await ClientCache.sheets();
    if (!mounted) return;
    final current = widget.client?.cacheKey;
    list.sort((a, b) => (b['campaign'] == current ? 1 : 0).compareTo(a['campaign'] == current ? 1 : 0));
    final pick = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('player.previousTitle')),
        children: [
          if (list.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(s.t('player.noPrevious'))),
          for (final x in list)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, x),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.badge_outlined, color: HubColors.gold),
                title: Text('${x['name']}'),
                subtitle: Text('${x['campaignName'] ?? ''}'),
              ),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final json = Map<String, dynamic>.from(pick['json'] as Map);
    final ch = Character.fromJson(Map<String, dynamic>.from(json));
    widget.client?.send({
      'requestSheet': _withRemoteImages(json, '${json['id']}'),
      'uploads': _uploadsFor([ch]),
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('player.requestSent'))));
  }

  /// Jogador: quem está na sala, com o ping.
  Future<void> _showRoster() {
    final client = widget.client!;
    final s = context.strings;
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('net.roster')),
        content: SizedBox(
          width: 380,
          child: ValueListenableBuilder<List<Map<String, dynamic>>>(
            valueListenable: client.roster,
            builder: (context, roster, _) {
              final me = roster.where((r) => r['name'] == client.name).firstOrNull;
              return RosterList(entries: [
                (name: s.t('net.dm'), ping: (me?['ping'] as num?)?.toInt(), dm: true),
                for (final r in roster)
                  (
                    name: r['name'] == client.name ? s.t('net.you', {'name': '${r['name']}'}) : '${r['name']}',
                    ping: (r['ping'] as num?)?.toInt(),
                    dm: false,
                  ),
              ]);
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
      ),
    );
  }

  /// Mestre: entrega a ficha a um jogador conectado (ou devolve ao mestre).
  Future<void> _giveSheet(Character c) async {
    final s = context.strings;
    final players = _host?.players.value ?? const <String>[];
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('sheet.giveToTitle', {'name': c.name})),
        children: [
          if (players.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(s.t('sheet.noPlayers'))),
          for (final pl in players)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, pl),
              child: ListTile(dense: true, leading: const Icon(Icons.person), title: Text(pl), selected: c.owner == pl),
            ),
          if (c.owner != 'DM')
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'DM'),
              child: ListTile(dense: true, leading: const Icon(Icons.shield_moon_outlined), title: Text(s.t('sheet.keepDm'))),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    c.owner = choice;
    _waitingPlayers.remove(choice);
    _changed();
  }

  /// Jogador: manda ao mestre as próprias fichas, tokens e rolagens.
  void _sendToHost() {
    final client = widget.client;
    if (client == null) return;
    final mine = _characters.where((c) => c.owner == widget.playerName).toList();
    final ids = mine.map((c) => c.id).toSet();
    final uploads = _uploadsFor(mine);
    final out = [for (final c in mine) _outgoing(c)];
    _rememberSheetsSoon(out);
    client.send({
      if (uploads.isNotEmpty) 'uploads': uploads,
      'characters': out,
      'tokens': [
        for (final m in _table.maps)
          for (final t in m.tokens)
            if (ids.contains(t.characterId)) {'mapId': m.id, 'id': t.id, 'x': t.x, 'y': t.y, 'elev': ?t.elev},
      ],
      'log': List.of(_pendingLog),
      if (_pendingCombat.isNotEmpty) 'combat': List.of(_pendingCombat),
      if (_table.doorRequests.isNotEmpty) 'doors': List.of(_table.doorRequests),
    });
    _table.doorRequests.clear();
    _pendingLog.clear();
    _pendingCombat.clear();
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

  /// Pergunta quais benefícios situacionais valem nesta rolagem (o VTT não
  /// sabe o terreno ou a fonte do efeito). Null = rolagem cancelada.
  Future<List<Map<String, dynamic>>?> _askSituational(String who, List<Map<String, dynamic>> options) {
    final s = context.strings;
    final chosen = <int>{};
    return showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.t('situational.title')),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(who, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(s.t('situational.ask'), style: Theme.of(ctx).textTheme.bodySmall),
              for (var i = 0; i < options.length; i++)
                CheckboxListTile(
                  value: chosen.contains(i),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (v) => setD(() => v == true ? chosen.add(i) : chosen.remove(i)),
                  title: Text('${s.pick(options[i]['name'])} · ${_situationalEffect(s, options[i])}'),
                  subtitle: options[i]['condition'] == null ? null : Text(s.pick(options[i]['condition'])),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, [for (final i in chosen) options[i]]),
              child: Text(s.t('situational.roll')),
            ),
          ],
        ),
      ),
    );
  }

  /// "vantagem", "desvantagem" ou "+bônus" de um benefício situacional.
  String _situationalEffect(AppStrings s, Map<String, dynamic> x) {
    final mode = x['mode'];
    if (mode == 'advantage' || mode == 'disadvantage') return s.t('roll.$mode');
    final b = x['bonus'];
    if (b == 'prof') return s.t('situational.prof');
    return b is num ? (b >= 0 ? '+$b' : '$b') : '';
  }

  Future<void> _rollLine(Character c, String label, StatLine line) async {
    final s = context.strings;
    final who = '${c.name} · $label';
    if (line.situational.isNotEmpty && line.autoFail == null) {
      final chosen = await _askSituational(who, line.situational);
      if (chosen == null || !mounted) return;
      if (chosen.isNotEmpty) line = line.withSituational(chosen, prof: _engine.profBonus(c));
    }
    // Benefício "até o próximo teste" usado nesta rolagem acaba aqui.
    if (line.consumes.isNotEmpty) {
      _engine.consumeRoll(c, line);
      _changed();
    }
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
    if (atk.line.consumes.isNotEmpty) {
      _engine.consumeRoll(c, atk.line);
      _changed();
    }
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

  // ---------------------------------------------------------- Ataque fora do combate

  bool _askingCombat = false;

  /// Quando o mestre tirou alguém do esconderijo: uma ficha atrasada do
  /// jogador (ainda "escondendo") não o devolve ao esconderijo.
  final Map<String, DateTime> _revealedAt = {};

  /// Uma criatura hostil fora do combate foi atingida: o mestre decide se o
  /// combate começa. Ataque de quem estava escondido = surpresa: as criaturas
  /// que entram ficam surpresas (sem ações nem movimento no 1º turno delas).
  Future<void> _notifyAttacked(MapToken target, String by, {bool surprise = false, bool missed = false, String? attackerId}) async {
    if (target.creature == null || target.attitude != 'hostile') return;
    final order = ((_combatState?['order'] as List?) ?? const []).whereType<Map>();
    final inCombat = _mode == TableMode.combat && order.any((e) => e['tokenId'] == target.id);
    if (inCombat) return;
    if (!_isDm) {
      _pendingCombat.add({
        'attacked': {'tokenId': target.id, 'by': by, 'surprise': surprise, 'missed': missed, 'byToken': ?attackerId},
      });
      return;
    }
    // Quem atacou sai do esconderijo já na ficha do mestre (a cópia que vale),
    // para entrar na ordem de iniciativa quando o combate começar.
    final attackerTok = _table.map.tokens.where((t) => t.id == attackerId).firstOrNull;
    final attacker = _characters.where((c) => c.id == attackerTok?.characterId).firstOrNull;
    if (attacker != null) {
      _revealedAt[attacker.id] = DateTime.now();
      if (attacker.tags.remove('hiding')) _changed();
    }
    if (_askingCombat || !mounted) return;
    _askingCombat = true;
    final s = context.strings;
    final start = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('surprise.attackedTitle', {'name': target.name})),
        content: Text(s.t(missed ? 'surprise.missed' : (surprise ? 'surprise.attackedSurprise' : 'surprise.attacked'),
            {'by': by, 'name': target.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('surprise.notNow'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('surprise.startCombat'))),
        ],
      ),
    );
    _askingCombat = false;
    if (start != true || !mounted) return;
    if (surprise) {
      // Surpresos: o alvo e as criaturas hostis perto dos jogadores.
      final players = _table.map.tokens.where((t) => t.isPlayer || _characters.any((c) => c.id == t.characterId && c.owner != 'DM'));
      for (final t in _table.map.tokens) {
        if (t.creature == null) continue;
        final near = players.any((p) => _table.map.distance(p.x, p.y, t.x, t.y) <= 12);
        if (t.id == target.id || (t.attitude == 'hostile' && near)) t.creature!['surprised'] = true;
      }
      // Quem surpreendeu rola a iniciativa com vantagem.
      if (attackerId != null) _campaign['initAdvantage'] = [attackerId];
      _log({'label': s.t('surprise.title'), 'expr': s.t('surprise.log'), 'total': '‼', 'detail': ''});
    }
    _table.save();
    if (_mode == TableMode.combat) {
      _campaign.remove('initAdvantage'); // a iniciativa já foi rolada
      // Já em combate: o alvo entra no fim da ordem.
      final o = ((_combatState?['order'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      if (!o.any((e) => e['tokenId'] == target.id)) {
        o.add({'tokenId': target.id, 'name': target.name, 'init': '—', 'side': 'hostile'});
        _combatState?['order'] = o;
        _table.save();
      }
    } else {
      await _setMode(TableMode.combat);
    }
  }

  // ---------------------------------------------------------- Desfazer (mestre)

  /// Estados salvos antes de cada ação (false) e de cada troca de turno (true).
  final List<(bool, String)> _undoStack = [];

  void _snapshot({bool turn = false}) {
    if (!_isDm) return;
    _sync();
    _undoStack.add((turn, jsonEncode(_campaign)));
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _table.undoAction = _undoLastAction;
    _table.undoTurn = _undoStack.any((e) => e.$1) ? _undoLastTurn : null;
  }

  void _restore(String json) {
    _table.cancelTargeting();
    final state = Map<String, dynamic>.from(jsonDecode(json) as Map);
    // Desfazer não mexe na música, nas playlists, nem no mapa-mundi.
    for (final k in const ['music', 'playlists', 'tracks', 'world']) {
      if (_campaign.containsKey(k)) {
        state[k] = _campaign[k];
      } else {
        state.remove(k);
      }
    }
    _applyRemoteState(state);
    _changed();
  }

  void _refreshUndo() {
    _table.undoAction = _undoStack.isEmpty ? null : _undoLastAction;
    _table.undoTurn = _undoStack.any((e) => e.$1) ? _undoLastTurn : null;
    if (mounted) setState(() {});
  }

  void _undoLastAction() {
    if (_undoStack.isEmpty) return;
    final last = _undoStack.removeLast();
    _restore(last.$2);
    _log({'label': context.tr('undo.action'), 'expr': '', 'total': '↶', 'detail': ''});
    _refreshUndo();
  }

  /// Volta para antes da última troca de turno (desfaz tudo desde então).
  void _undoLastTurn() {
    final i = _undoStack.lastIndexWhere((e) => e.$1);
    if (i < 0) return;
    final json = _undoStack[i].$2;
    _undoStack.removeRange(i, _undoStack.length);
    _restore(json);
    _log({'label': context.tr('undo.turn'), 'expr': '', 'total': '↶', 'detail': ''});
    _refreshUndo();
  }

  // ---------------------------------------------------------- Efeitos pedidos

  /// Decisão do mestre por efeito: true aprovado, false recusado.
  final Map<Object?, bool> _effectDecisions = {};

  void _applyEffectDecisions(Character c) {
    c.activeEffects.removeWhere((x) => _effectDecisions[x['id']] == false);
    for (final x in c.activeEffects) {
      if (_effectDecisions[x['id']] == true) x['pending'] = false;
    }
  }

  Future<void> _askEffect(String player, Character c, Map<String, dynamic> fx) async {
    _effectDecisions[fx['id']] = false; // até decidir, não vale
    final s = context.strings;
    final lines = describeEffects(Map<String, dynamic>.from((fx['effects'] as Map?) ?? const {}), pt: s.language.name == 'pt');
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('feat.askTitle', {'player': player, 'name': '${fx['name']}'})),
        content: Text('${c.name}\n${lines.map((l) => '• $l').join('\n')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('feat.deny'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('feat.approve'))),
        ],
      ),
    );
    if (!mounted) return;
    _effectDecisions[fx['id']] = ok == true;
    final ch = _characters.where((x) => x.id == c.id).firstOrNull;
    if (ch != null) _applyEffectDecisions(ch);
    _log({
      'label': '${c.name} · ${fx['name']}',
      'expr': s.t(ok == true ? 'feat.approved' : 'feat.denied'),
      'total': ok == true ? '✔' : '✖',
      'detail': lines.join(' · '),
    });
    _changed();
  }

  // ---------------------------------------------------------- Combate

  Map<String, dynamic>? get _combatState => _campaign['combat'] as Map<String, dynamic>?;


  /// Turnos/combate: equipar ou desequipar gasta uma ação (todos os sistemas).
  bool _spendEquip(Character c) => _spendAction(c, 'hands.equipCost');

  /// Arremessar um item: gasta uma ação, mira e rola o ataque. O item some
  /// ([consume]) acertando ou não; cancelar a mira devolve a ação.
  void _throwItem(Character c, Attack atk, String label, VoidCallback consume) {
    final before = Map.of(c.actionsUsed);
    if (!_spendAction(c)) return;
    _changed();
    _attackWithTarget(c, atk, label, () {
      c.actionsUsed
        ..clear()
        ..addAll(before);
      _changed();
    }, () {
      consume();
      _changed();
    });
  }

  /// Gasta uma ação em turnos/combate (fora da vez ou sem ações: false).
  bool _spendAction(Character c, [String? note]) {
    if (_mode == TableMode.exploration || _tokenOf(c) == null) return true;
    final s = context.strings;
    void say(String key) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t(key))));
    if (!_isMyTurn(c)) {
      say('turn.notYours');
      return false;
    }
    final def = ((_engine.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((d) => d['id'] == 'action' && d['perTurn'] != null)
        .firstOrNull;
    if (def == null) return true;
    final used = c.actionsUsed['action'] ?? 0;
    if (used + 1 > (def['perTurn'] as num)) {
      say('bar.noActions');
      return false;
    }
    c.actionsUsed['action'] = used + 1;
    if (note != null) say(note);
    return true;
  }

  /// Sair do voo sobre abismo ou tile de morte: ninguém pousa ali pela
  /// hotbar (o mestre empurra, se quiser a queda).
  bool _canChangeMove(MapToken? t, Character? c, String? target) {
    if (t == null || target == 'fly' || t.fly || !fliesNow(t, c)) return true;
    final m = _table.map;
    final f = t.footprint;
    var deadly = 0;
    for (var dy = 0; dy < f; dy++) {
      for (var dx = 0; dx < f; dx++) {
        if (m.inside(t.x + dx, t.y + dy) && m.deadlyAt(t.x + dx, t.y + dy)) deadly++;
      }
    }
    return deadly * 2 < f * f;
  }

  Character? _charOfTok(MapToken t) => _characters.where((c) => c.id == t.characterId).firstOrNull;

  MapToken? _tokenOf(Character c) => _table.map.tokens.where((t) => t.characterId == c.id).firstOrNull;

  // ---------------------------------------------------------------- Relevo e cobertura

  /// Corpo a corpo só no mesmo nível de relevo (quem voa alcança).
  String? _meleeBlock(MapToken a, MapToken t) {
    final m = _table.map;
    if (fliesNow(a, _charOfTok(a)) || fliesNow(t, _charOfTok(t)) || !m.hasRelief) return null;
    return m.tokenLevel(a) != m.tokenLevel(t) ? context.tr('combat.meleeLevels') : null;
  }

  /// À distância ou magia, do alto contra quem está embaixo: vantagem.
  int _heightMode(MapToken a, MapToken t, int base) {
    final m = _table.map;
    if (!m.hasRelief || m.tokenLevel(a) <= m.tokenLevel(t)) return base;
    return base < 0 ? 0 : 1;
  }

  bool _takingCover(MapToken t) {
    final ch = _characters.where((c) => c.id == t.characterId).firstOrNull;
    return ch?.tags.contains('taking_cover') ?? (t.creature?['takingCover'] == true);
  }

  /// CA a mais do alvo contra um tiro: na 5e, +2 com criatura do tamanho
  /// de quem atira no caminho; no PF2e/SF2e, só pegando cobertura (+2
  /// parcial, +4 completa).
  int _coverAc(MapToken a, MapToken t) {
    final m = _table.map;
    if (!_engine.runeModel) return creatureInTheWay(m, a, t) ? 2 : 0;
    if (!_takingCover(t)) return 0;
    return switch (coverBetween(m, a, t)) { Cover.full => 4, Cover.partial => 2, Cover.none => 0 };
  }

  String _acText(AppStrings s, Combatant cb, int cover) =>
      '${s.t('combat.ac')} ${cb.ac + cover}${cover > 0 ? ' (${s.t('cover.bonus', {'n': '$cover'})})' : ''}';

  /// Há algum atirador contra quem a cobertura valeria?
  bool _canTakeCover(Character c) {
    final me = _tokenOf(c);
    if (me == null) return true;
    final m = _table.map;
    final mine = c.owner != 'DM';
    var shooters = m.tokens.where((t) => t.id != me.id && (mine ? t.attitude == 'hostile' : _isPlayerTok(t))).toList();
    if (shooters.isEmpty) shooters = m.tokens.where((t) => t.id != me.id).toList();
    if (shooters.isEmpty) return true;
    return shooters.any((t) => coverBetween(m, t, me) != Cover.none);
  }

  bool _isPlayerTok(MapToken t) =>
      t.isPlayer || _characters.any((c) => c.id == t.characterId && c.owner != 'DM');

  Combatant? _combatantOf(MapToken t) {
    final ch = _characters.where((c) => c.id == t.characterId).firstOrNull;
    if (ch != null) return CharacterCombatant(_engine, ch);
    if (t.creature != null) return CreatureCombatant(t.id, t.creature!, paizo: _engine.runeModel);
    return null;
  }

  /// Turnos/combate: só age quem está na vez (o mestre pode sempre).
  bool _isMyTurn(Character c) {
    if (_mode == TableMode.exploration || _isDm) return true;
    final order = (_combatState?['order'] as List?) ?? const [];
    if (order.isEmpty) return true;
    final cur = (_combatState?['current'] as int?) ?? 0;
    final entry = cur < order.length ? order[cur] as Map? : null;
    final tok = _tokenOf(c);
    return tok != null && entry?['tokenId'] == tok.id;
  }

  /// A vez atual da iniciativa é do token deste personagem?
  bool _isCurrentEntry(Character c) {
    final order = ((_combatState?['order'] as List?) ?? const []).whereType<Map>().toList();
    if (order.isEmpty) return false;
    final entry = order[((_combatState?['current'] as int?) ?? 0).clamp(0, order.length - 1)];
    final tok = _tokenOf(c);
    return tok != null && entry['tokenId'] == tok.id;
  }

  void _endTurn(Character c) {
    if (_isDm) {
      _table.requestNextTurn?.call();
    } else {
      _pendingCombat.add({'endTurn': true});
      _sendToHost();
    }
  }

  /// Aplica o resultado no alvo: o mestre direto; o jogador manda ao mestre.
  /// Dano aplicado pela última chamada de [_applyToTarget].
  int _lastDealt = 0;

  void _applyToTarget(MapToken t, Combatant cb, {int damage = 0, int heal = 0}) {
    if (damage > 0) _lastDealt = damage;
    if (_isDm) {
      if (damage > 0) cb.takeDamage(damage);
      if (heal > 0) cb.heal(heal);
      _table.save();
      _changed();
    } else {
      _pendingCombat.add({'tokenId': t.id, if (damage > 0) 'damage': damage, if (heal > 0) 'heal': heal});
    }
  }

  /// Mestre soltou um valor de dado num token: dano ou cura direto, com
  /// texto flutuante e registro no histórico.
  void _applyDroppedValue(MapToken t, int damage, int heal) {
    final cb = _combatantOf(t);
    if (cb == null) return;
    _applyToTarget(t, cb, damage: damage, heal: heal);
    final s = context.strings;
    if (damage > 0) _float(t, '-$damage', HubColors.ember);
    if (heal > 0) _float(t, '+$heal', const Color(0xFF6FE38A));
    _log({
      'label': t.name,
      'expr': s.t(damage > 0 ? 'dice.damage' : 'dice.heal'),
      'total': damage > 0 ? damage : heal,
      'detail': s.t('dice.dropped'),
    });
  }

  String _degreeText(Degree d, {bool save = false}) {
    final s = context.strings;
    return switch (d) {
      Degree.criticalSuccess => s.t(save ? 'combat.saveCrit' : 'combat.crit'),
      Degree.success => s.t(save ? 'combat.saved' : 'combat.hit'),
      Degree.failure => s.t(save ? 'combat.failed' : 'combat.miss'),
      Degree.criticalFailure => s.t(save ? 'combat.failedCrit' : 'combat.missCrit'),
    };
  }

  String _damageName(String? type) {
    final s = context.strings;
    if (type == null) return '';
    final types = (_engine.system.raw['damageTypes'] as Map?) ?? const {};
    final named = types[type];
    if (named != null) return s.pick(named);
    return s.language.name == 'pt' ? (damageWords[type] ?? type) : type;
  }

  /// A magia pede visão/linha de efeito? (texto do alvo, alcance ou descrição)
  bool _spellNeedsSight(Map<String, dynamic> sp) {
    final info = SpellInfo(sp);
    if (info.isAttack) return true;
    final text = '${originalText(sp['target'])} ${originalText(sp['range'])} ${originalText(sp['description'])}'.toLowerCase();
    return RegExp(r'you can see|can see|line of sight|line of effect|visible|that you see|você possa ver|linha de visão|linha de efeito')
        .hasMatch(text);
  }

  /// Texto que flutua sobre o token (todos na mesa veem).
  void _float(MapToken t, String text, Color color, {String? crit}) {
    final f = {
      'id': '${DateTime.now().microsecondsSinceEpoch}-${t.id}',
      'tokenId': t.id,
      'text': text,
      'color': color.toARGB32(),
      'crit': ?crit,
      'at': DateTime.now().millisecondsSinceEpoch,
    };
    _pushFloat(f);
    if (!_isDm) _pendingCombat.add({'float': f});
  }

  /// Toque duplo no botão da régua: escolhe a cor do alerta deste usuário.
  Future<void> _pickPingColor() async {
    final settings = AppSettingsScope.of(context);
    var color = Color(settings.pingColor);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('side.pingColor')),
        content: SizedBox(width: 240, child: ColorWheel(color: color, size: 200, onChanged: (c) => color = c)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('common.save'))),
        ],
      ),
    );
    if (ok == true) {
      settings.pingColor = color.toARGB32();
      if (mounted) setState(() {});
    }
  }

  /// Alerta da régua: aparece aqui na hora e vai para todos.
  void _sendPing(Map<String, dynamic> p) {
    _pushPing(p);
    if (!_isDm) {
      _pendingCombat.add({'ping': p});
      _sendToHost();
    }
  }

  void _pushPing(Map<String, dynamic> p) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = ((_campaign['pings'] as List?) ?? const [])
        .whereType<Map>()
        .where((x) => now - ((x['at'] as num?) ?? 0) < 8000)
        .toList()
      ..add(p);
    _campaign['pings'] = list.length > 12 ? list.sublist(list.length - 12) : list;
    _table.floatsChanged();
    if (_isDm) _broadcastSoon();
  }

  void _pushFloat(Map<String, dynamic> f) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = ((_campaign['floats'] as List?) ?? const [])
        .whereType<Map>()
        .where((x) => now - ((x['at'] as num?) ?? 0) < 10000)
        .toList()
      ..add(f);
    _campaign['floats'] = list.length > 20 ? list.sublist(list.length - 20) : list;
    _table.floatsChanged();
    if (_isDm) _broadcastSoon();
  }

  /// Dano do acerto na cor do tipo; crítico ou erro crítico em vermelho.
  void _floatAttack(MapToken t, Degree d, int damage, String? type) {
    final s = context.strings;
    final crit = switch (d) {
      Degree.criticalSuccess => s.t('combat.critFloat'),
      Degree.criticalFailure => s.t('combat.fumbleFloat'),
      _ => null,
    };
    final hit = d.index >= Degree.success.index;
    if (!hit && crit == null) return;
    _float(t, hit ? '-$damage' : '', damageColor(type ?? ''), crit: crit);
  }

  /// Criatura do mestre pode agir agora?
  bool _creatureActive(MapToken t) {
    if (_mode == TableMode.exploration) return true;
    final order = ((_combatState?['order'] as List?) ?? const []).whereType<Map>().toList();
    if (order.isEmpty) return true;
    final entry = order[((_combatState?['current'] as int?) ?? 0).clamp(0, order.length - 1)];
    if (_mode == TableMode.turns) return true; // modo turnos: criaturas livres
    if (!order.any((e) => e['tokenId'] == t.id)) return true; // fora do combate: livre
    return entry['tokenId'] == t.id;
  }

  int _creatureSpeed(MapToken t) {
    final ft = t.creature?['speedFt'];
    final feet = ft is num ? ft.toInt() : int.tryParse(RegExp(r'\d+').firstMatch('${ft ?? t.creature?['speed'] ?? ''}')?[0] ?? '');
    return (feet ?? 30) ~/ 5;
  }

  // ---------------------------------------------------------------- Passivas

  /// Começo do combate: as habilidades passivas que disparam aí (auras,
  /// "ao rolar iniciativa") aparecem num pop-up rápido sobre o token, no
  /// registro e, para o mestre, num cartão que some sozinho.
  void _passivesOnCombatStart(List<MapToken> fighters) {
    final s = context.strings;
    final pt = s.language == AppLanguage.pt;
    final lines = <String>[];
    for (final t in fighters) {
      final c = _charOfTok(t);
      if (c == null) continue;
      final feats = [
        for (final entry in _engine.classEntries(c)) ..._engine.featuresFor(c, entry),
        ...c.feats,
      ];
      for (final f in feats) {
        final name = s.pick(f['name']);
        final ab = Ability.fromFeature(f, name, '${originalText(f['name'])}. ${originalText(f['description'])}',
            paizo: _engine.runeModel);
        if (ab.kind != AbilityKind.passive || ab.trigger != AbilityTrigger.combatStart) continue;
        final fx = ab.effects == null ? const <String>[] : describeEffects(ab.effects!, pt: pt);
        final what = fx.isNotEmpty ? fx.join(', ') : _firstSentence(s.pick(f['description']));
        _float(t, name, HubColors.gold);
        _log({'label': '${c.name} · $name', 'expr': s.t('ability.passive'), 'total': '✦', 'detail': what});
        lines.add('${c.name} · $name: $what');
      }
    }
    if (lines.isNotEmpty && _isDm) _passivePopup(lines);
  }

  String _firstSentence(String text) {
    final m = RegExp(r'^.+?[.!?](\s|$)').firstMatch(text.trim());
    final out = (m?[0] ?? text).trim();
    return out.length > 140 ? '${out.substring(0, 137)}…' : out;
  }

  /// Cartão temporário no topo da tela com as passivas que ativaram.
  void _passivePopup(List<String> lines) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        top: 70,
        left: 0,
        right: 0,
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: GestureDetector(
              onTap: () => entry.remove(),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 460),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: HubColors.panel.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: HubColors.gold.withValues(alpha: 0.7)),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(context.strings.t('ability.activated'),
                      style: const TextStyle(fontWeight: FontWeight.w800, color: HubColors.gold)),
                  for (final l in lines) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: const TextStyle(fontSize: 12))),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    Future.delayed(const Duration(seconds: 6), () {
      if (entry.mounted) entry.remove();
    });
  }

  // ---------------------------------------------------------------- Reações

  /// Pedidos de reação já mostrados neste aparelho.
  final Set<String> _seenReactions = {};

  /// PF2e/SF2e: só reage quem tem Golpe Reativo / Ataque de Oportunidade.
  static final _reactiveWords =
      RegExp(r'reactive strike|attack of opportunity|golpe reativo|ataque de oportunidade', caseSensitive: false);

  int get _reactionsPerTurn {
    final def = ((_engine.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((d) => d['id'] == 'reaction')
        .firstOrNull;
    return ((def?['perTurn'] as num?) ?? 1).toInt();
  }

  Map? _meleeStrikeOf(MapToken t) =>
      ((t.creature?['strikes'] as List?) ?? const []).whereType<Map>().where((st) => st['kind'] != 'ranged').firstOrNull;

  /// [r] pode fazer um ataque de oportunidade agora (tem a reação do turno
  /// e, no PF2e/SF2e, a habilidade que permite).
  bool _canReact(MapToken r) {
    final c = _charOfTok(r);
    if (c != null) {
      if ((c.actionsUsed['reaction'] ?? 0) >= _reactionsPerTurn) return false;
      if (!_engine.runeModel) return true;
      final text = StringBuffer();
      for (final f in c.feats) {
        text.write('${f['name']} ');
      }
      for (final entry in _engine.classEntries(c)) {
        for (final f in _engine.featuresFor(c, entry)) {
          text.write('${f['name']} ');
        }
      }
      return _reactiveWords.hasMatch(text.toString());
    }
    final cr = r.creature;
    if (cr == null || _meleeStrikeOf(r) == null) return false;
    if ((((cr['actionsUsed'] as Map?)?['reaction'] as num?) ?? 0) >= _reactionsPerTurn) return false;
    return !_engine.runeModel || _reactiveWords.hasMatch('${cr['abilities'] ?? ''}');
  }

  /// [mover] saiu do alcance de [reactors] sem se desengajar: quem pode
  /// reagir escolhe entre o ataque de oportunidade e deixar passar.
  void _onLeaveReach(MapToken mover, List<MapToken> reactors) {
    var send = false;
    for (final r in reactors.where(_canReact)) {
      final c = _charOfTok(r);
      if (c == null) {
        if (_isDm) {
          unawaited(_askCreatureReaction(r, mover));
        } else {
          _pendingCombat.add({'provoke': {'mover': mover.id, 'reactor': r.id}});
          send = true;
        }
      } else if (c.owner == widget.playerName || (_isDm && !(_host?.players.value.contains(c.owner) ?? false))) {
        unawaited(_askPlayerReaction(c, r, mover));
      } else if (_isDm) {
        // Jogador em outro aparelho: o pedido vai no estado da campanha.
        final now = DateTime.now().millisecondsSinceEpoch;
        final list = ((_campaign['reactions'] as List?) ?? const [])
            .whereType<Map>()
            .where((x) => now - ((x['at'] as num?) ?? 0) < 15000)
            .toList()
          ..add({'id': TableMap.newId(), 'owner': c.owner, 'reactor': r.id, 'mover': mover.id, 'at': now});
        _campaign['reactions'] = list;
        _broadcastSoon();
      }
    }
    if (send) Future.microtask(_sendToHost);
  }

  /// Jogador: pedidos de reação do mestre para as fichas deste aparelho.
  void _checkReactionPrompts() {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final x in ((_campaign['reactions'] as List?) ?? const []).whereType<Map>()) {
      final id = '${x['id']}';
      if (x['owner'] != widget.playerName || _seenReactions.contains(id)) continue;
      _seenReactions.add(id);
      if (now - ((x['at'] as num?) ?? 0) > 15000) continue;
      final r = _table.map.tokens.where((t) => t.id == x['reactor']).firstOrNull;
      final mover = _table.map.tokens.where((t) => t.id == x['mover']).firstOrNull;
      final c = r == null ? null : _charOfTok(r);
      if (r != null && mover != null && c != null && _canReact(r)) unawaited(_askPlayerReaction(c, r, mover));
    }
  }

  Future<bool> _askReaction(String reactor, String mover) async {
    final s = context.strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const TurnResourceIcon(kind: 'reaction', available: true, size: 36),
        title: Text(s.t('react.title')),
        content: Text(s.t('react.leaves', {'name': mover, 'me': reactor})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('react.letPass'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('react.attack'))),
        ],
      ),
    );
    return ok == true && mounted;
  }

  /// Ataque de oportunidade de um personagem: arma da mão principal (ou
  /// desarmado) contra quem saiu do alcance; gasta a reação.
  Future<void> _askPlayerReaction(Character c, MapToken r, MapToken mover) async {
    if (!await _askReaction(c.name, mover.name) || !mounted || !_canReact(r)) return;
    final s = context.strings;
    var w = c.item(c.equipped['mainHand']);
    if (w == null || w['kind'] != 'weapon' || _engine.weaponBase(w['baseId']) == null) {
      final unarmed = _engine.weaponBases.where((b) => b['category'] == 'unarmed').firstOrNull;
      if (unarmed == null) return;
      w = {'kind': 'weapon', 'baseId': unarmed['id'], 'name': s.pick(unarmed['name'])};
    }
    c.actionsUsed['reaction'] = (c.actionsUsed['reaction'] ?? 0) + 1;
    _resolveAttack(c, r, _engine.attack(c, w), '${s.t('react.opportunity')} · ${w['name']}', mover);
    _changed();
  }

  /// Mestre: a criatura [r] pode atacar [mover] que saiu do alcance dela.
  Future<void> _askCreatureReaction(MapToken r, MapToken mover) async {
    if (!await _askReaction(r.name, mover.name) || !mounted) return;
    final st = _meleeStrikeOf(r);
    if (st == null || !_canReact(r)) return;
    final used = (r.creature!['actionsUsed'] as Map?) ?? (r.creature!['actionsUsed'] = <String, dynamic>{});
    used['reaction'] = ((used['reaction'] as num?) ?? 0).toInt() + 1;
    _resolveCreatureStrike(r, st, ((st['bonus'] as num?) ?? 0).toInt(), '${r.name} · ${context.strings.t('react.opportunity')}', mover);
  }

  /// Golpe de criatura com alvo: corpo a corpo alcança as casas em volta
  /// (criaturas grandes alcançam mais); à distância, 12 casas.
  void _creatureStrike(MapToken tok, Map st, int bonus, String label, [VoidCallback? refund]) {
    final s = context.strings;
    final ranged = st['kind'] == 'ranged';
    _table.startTargeting(TargetRequest(
      actorTokenId: tok.id,
      label: label,
      rangeSquares: ranged ? 12 : tok.footprint,
      rollModeFor: ranged ? (t) => _heightMode(tok, t, 0) : null,
      blockReason: ranged ? null : (t) => _meleeBlock(tok, t),
      chance: (t) {
        final cb = _combatantOf(t);
        return cb == null
            ? null
            : withRollMode(attackChance(bonus, cb.ac + (ranged ? _coverAc(tok, t) : 0)), ranged ? _heightMode(tok, t, 0) : 0);
      },
      chanceLabel: s.t('target.hit'),
      needsSight: true,
      onCancel: refund,
      onConfirm: (targets) {
        if (targets.isEmpty || !mounted) return;
        _resolveCreatureStrike(tok, st, bonus, label, targets.first);
      },
    ));
  }

  /// Rola o golpe da criatura [tok] contra [t] e aplica (alvo já escolhido).
  void _resolveCreatureStrike(MapToken tok, Map st, int bonus, String label, MapToken t) {
        final s = context.strings;
        final raw = '${st['damage'] ?? ''}';
        final m = RegExp(r'(\d+(?:d\d+)?(?:\s*[+-]\s*\d+)?)\s*([a-zA-Z]+)?').firstMatch(raw);
        final dice = (m?[1] ?? '0').replaceAll(' ', '');
        final type = m?[2]?.toLowerCase();
        final ranged = st['kind'] == 'ranged';
        final cb = _combatantOf(t);
        if (cb == null) return;
        final cover = ranged ? _coverAc(tok, t) : 0;
        final res = CombatResolver(paizo: _engine.runeModel, roller: _roller).attack(cb,
            bonus: bonus,
            damage: dice,
            damageType: type,
            apply: false,
            rollMode: ranged ? _heightMode(tok, t, 0) : 0,
            acBonus: cover);
        tok.creature?.remove('takingCover');
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage);
        _floatAttack(t, res.degree, res.damage, type);
        final nat = res.roll.groups.isNotEmpty && res.roll.groups.first.kept.isNotEmpty ? res.roll.groups.first.kept.first : 0;
        _log({
          'label': '$label → ${cb.name}',
          'expr': '1d20${bonus >= 0 ? '+$bonus' : '$bonus'} vs ${_acText(s, cb, cover)} · ${_degreeText(res.degree)}',
          'total': res.total,
          'detail': res.roll.breakdown,
          'crit': nat == 20 ? 'nat20' : (nat == 1 ? 'nat1' : null),
          if (res.hit) 'damage': res.damage,
          if (res.hit && res.damageRoll != null)
            'damageDetail': '$dice = ${res.damageRoll!.breakdown}${res.critical ? ' ×2' : ''} ${_damageName(type)}',
        });
        _show3d(label, res.roll, extra: res.hit ? '  ·  ${s.t('atk.damage')} ${res.damage}' : '  ·  ${_degreeText(res.degree)}');
        _table.save();
  }

  /// Ataque com arma: alcance em volta do token, 1º clique mostra a chance,
  /// 2º rola contra a CA e tira os PV do alvo. Sem token, rola como antes.
  void _attackWithTarget(Character c, Attack atk, String label, [VoidCallback? refund, VoidCallback? then]) {
    final s = context.strings;
    final tok = _tokenOf(c);
    if (tok == null) {
      _rollAttack(c, atk, label);
      then?.call();
      return;
    }
    final base = atk.base;
    final ranged = base['ranged'] == true;
    final traits = [...atk.traits, ...((base['traits'] as List?) ?? const []).map((e) => '$e')].map((e) => e.toLowerCase());
    final grid = (_engine.system.mapOf('movement')['gridSquare'] as num?)?.toDouble() ?? 1.5;
    final range = ranged
        ? (((base['range'] as num?)?.toDouble() ?? 24) / grid).round()
        : (traits.contains('reach') ? 2 : 1);
    final bonus = atk.line.total;
    var mode = switch (atk.line.mode) { RollMode.advantage => 1, RollMode.disadvantage => -1, RollMode.normal => 0 };
    // Escondido: vantagem contra quem está no combate.
    if (c.tags.contains('hiding')) mode = mode < 0 ? 0 : 1;
    _table.startTargeting(TargetRequest(
      actorTokenId: tok.id,
      label: '${c.name} · $label',
      rangeSquares: range,
      rollMode: mode,
      rollModeFor: ranged ? (t) => _heightMode(tok, t, mode) : null,
      blockReason: ranged ? null : (t) => _meleeBlock(tok, t),
      chance: (t) {
        final cb = _combatantOf(t);
        return cb == null
            ? null
            : withRollMode(attackChance(bonus, cb.ac + (ranged ? _coverAc(tok, t) : 0)), ranged ? _heightMode(tok, t, mode) : mode);
      },
      chanceLabel: s.t('target.hit'),
      needsSight: true,
      onCancel: refund,
      onConfirm: (targets) {
        if (targets.isEmpty || !mounted) return;
        _resolveAttack(c, tok, atk, label, targets.first);
        // O próximo ataque (mão secundária) começa depois que esta mira fecha.
        if (then != null) Future.delayed(const Duration(milliseconds: 60), then);
      },
    ));
  }

  /// Rola o ataque de [c] contra [t] e aplica (alvo já escolhido).
  void _resolveAttack(Character c, MapToken tok, Attack atk, String label, MapToken t) {
        final s = context.strings;
        final ranged = atk.base['ranged'] == true;
        final bonus = atk.line.total;
        var mode = switch (atk.line.mode) { RollMode.advantage => 1, RollMode.disadvantage => -1, RollMode.normal => 0 };
        if (c.tags.contains('hiding')) mode = mode < 0 ? 0 : 1;
        final cb = _combatantOf(t);
        if (cb == null) return;
        if (atk.line.consumes.isNotEmpty) _engine.consumeRoll(c, atk.line);
        final cover = ranged ? _coverAc(tok, t) : 0;
        final res = CombatResolver(paizo: _engine.runeModel, roller: _roller).attack(cb,
            bonus: bonus,
            damage: atk.damage,
            damageType: atk.damageType,
            apply: false,
            rollMode: ranged ? _heightMode(tok, t, mode) : mode,
            acBonus: cover);
        c.tags.remove('taking_cover');
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage);
        _floatAttack(t, res.degree, res.damage, atk.damageType);
        // Atacar revela quem estava escondido (entra no fim da iniciativa).
        final wasHiding = c.tags.remove('hiding');
        if (wasHiding) _changed();
        if (res.hit) {
          _notifyAttacked(t, c.name, surprise: wasHiding, attackerId: tok.id);
        } else if (wasHiding) {
          // Errou o ataque surpresa: o mestre decide, mas sem surpresa.
          _notifyAttacked(t, c.name, missed: true, attackerId: tok.id);
        }
        final nat = res.roll.groups.isNotEmpty && res.roll.groups.first.kept.isNotEmpty ? res.roll.groups.first.kept.first : 0;
        _log({
          'label': '${c.name} · $label → ${cb.name}',
          'expr': '${atk.line.rollExpression(_engine.checkDice)} vs ${_acText(s, cb, cover)} · ${_degreeText(res.degree)}',
          'total': res.total,
          'detail': res.roll.breakdown,
          'crit': nat == 20 ? 'nat20' : (nat == 1 ? 'nat1' : null),
          if (res.hit) 'damage': res.damage,
          if (res.hit && res.damageRoll != null)
            'damageDetail': '${atk.damage} = ${res.damageRoll!.breakdown}${res.critical ? ' ×2' : ''} ${_damageName(atk.damageType)}',
          if (res.hit && atk.onHit.isNotEmpty) 'onHit': atk.onHit,
        });
        _show3d('${c.name} · $label', res.roll,
            extra: res.hit ? '  ·  ${s.t('atk.damage')} ${res.damage}' : '  ·  ${_degreeText(res.degree)}');
        if (!_isDm) _sendToHost();
  }

  /// Magia com alvo/área (dados de combate em SpellInfo). Devolve false
  /// quando a magia não tem alvo, e a hotbar só registra o lançamento.
  bool _castSpell(Character c, Map<String, dynamic> sp, int? slotLevel, [VoidCallback? refund]) {
    final s = context.strings;
    final info = SpellInfo(sp);
    final heals = info.healDice != null;
    final tok = _tokenOf(c);
    if (tok == null || (!info.needsTarget && !heals)) return false;
    final name = s.pick(sp['name']);
    final dc = _engine.spellDc(c) ?? 10;
    final atkBonus = _engine.spellAttack(c) ?? 0;
    final resolver = CombatResolver(paizo: _engine.runeModel, roller: _roller);
    final squares = (info.rangeFeet / 5).floor();
    final area = info.areaSquares;
    // Magia de toque (alcance de 1 casa) segue as regras do corpo a corpo.
    final touch = squares <= 1 && !info.hasArea;

    void resolveOne(MapToken t, List<String> lines) {
      final cb = _combatantOf(t);
      if (cb == null) return;
      _lastDealt = 0;
      if (info.isAttack) {
        final cover = touch ? 0 : _coverAc(tok, t);
        final res = resolver.attack(cb,
            bonus: atkBonus,
            damage: info.damageDice ?? '0',
            damageType: info.damageType,
            apply: false,
            rollMode: touch ? 0 : _heightMode(tok, t, 0),
            acBonus: cover);
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage);
        _floatAttack(t, res.degree, res.damage, info.damageType);
        lines.add('${cb.name}: ${res.total} vs ${_acText(s, cb, cover)} · ${_degreeText(res.degree)}'
            '${res.hit ? ' · ${res.damage} ${_damageName(info.damageType)}' : ''}');
      } else if (info.saveId != null) {
        final res = resolver.save(cb,
            saveId: info.saveId!, dc: dc, damage: info.damageDice, damageType: info.damageType, halfOnSave: info.halfOnSave, apply: false);
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage);
        if (res.damage > 0) _float(t, '-${res.damage}', damageColor(info.damageType ?? ''));
        lines.add('${cb.name}: ${res.total} vs ${s.t('combat.dc')} $dc · ${_degreeText(res.degree, save: true)}'
            '${info.damageDice != null ? ' · ${res.damage} ${_damageName(info.damageType)}' : ''}');
      } else if (info.damageDice != null) {
        final dmg = cb.adjustDamage(_roller.roll(info.damageDice!).total, info.damageType);
        _applyToTarget(t, cb, damage: dmg);
        if (dmg > 0) _float(t, '-$dmg', damageColor(info.damageType ?? ''));
        lines.add('${cb.name}: $dmg ${_damageName(info.damageType)}');
      }
      if (_lastDealt > 0) {
        _notifyAttacked(t, c.name, surprise: c.tags.contains('hiding'), attackerId: tok.id);
      } else if (c.tags.contains('hiding') && info.needsTarget) {
        _notifyAttacked(t, c.name, missed: true, attackerId: tok.id);
      }
      if (heals) {
        final h = _roller.roll(info.healDice!).total;
        _applyToTarget(t, cb, heal: h);
        _float(t, '+$h', const Color(0xFF6FE38A));
        lines.add('${cb.name}: +$h ${s.t('combat.hp')}');
      }
    }

    double? chance(MapToken t) {
      final cb = _combatantOf(t);
      if (cb == null) return null;
      if (info.isAttack) {
        return withRollMode(attackChance(atkBonus, cb.ac + (touch ? 0 : _coverAc(tok, t))), touch ? 0 : _heightMode(tok, t, 0));
      }
      if (info.saveId != null) return saveFailChance(cb.saveBonus(info.saveId!), dc);
      return null;
    }

    _table.startTargeting(TargetRequest(
      actorTokenId: tok.id,
      label: '${c.name} · $name',
      rangeSquares: squares,
      areaRadius: area,
      areaFromSelf: info.areaFromSelf,
      areaShape: info.areaShape,
      needsSight: _spellNeedsSight(sp),
      onCancel: refund,
      rollModeFor: info.isAttack && !touch ? (t) => _heightMode(tok, t, 0) : null,
      blockReason: info.isAttack && touch ? (t) => _meleeBlock(tok, t) : null,
      chance: chance,
      chanceLabel: s.t(info.isAttack ? 'target.hit' : 'target.fail'),
      onConfirm: (targets) {
        if (!mounted) return;
        final lines = <String>[];
        for (final t in targets) {
          resolveOne(t, lines);
        }
        if (info.isAttack) c.tags.remove('taking_cover');
        _log({
          'label': '${c.name} · $name',
          'expr': slotLevel == null || slotLevel == 0
              ? (info.isAttack ? s.t('spell.d.attackRoll') : (info.saveId != null ? '${s.t('combat.dc')} $dc' : s.t('spell.cantrips')))
              : s.t(_engine.spellCfg['model'] == 'ranks' ? 'spell.castRank' : 'spell.castLevel', {'n': '$slotLevel'}),
          'total': '✦',
          'detail': lines.isEmpty ? s.t('combat.noTargets') : lines.join('\n'),
        });
        if (!_isDm) _sendToHost();
      },
    ));
    return true;
  }

  /// Ação de habilidade com resistência (ex.: sopro de dragão). Mira em
  /// cone, linha ou raio saindo do token; o custo já foi gasto e [refund]
  /// devolve se a mira for cancelada. Ao confirmar: dano rolado uma vez para
  /// a área, resistência de cada alvo em separado e dano conforme o
  /// resultado dele. Sem rolagem de ataque. Devolve false se a ação não tem
  /// os dados de que a mira precisa.
  bool _abilityArea(MapToken tok, String actor, GrantedAction ga, int dc, VoidCallback refund,
      {Map<String, dynamic>? creature}) {
    final s = context.strings;
    final tpl = ga.template;
    final saveId = tpl.saveAttribute;
    if (tpl.check != ActionCheck.save || saveId == null) return false;
    final name = s.pick(ga.name);
    final label = '$actor · $name';
    final shape = switch (tpl.shape) {
      ActionShape.cone => 'cone',
      ActionShape.line => 'line',
      ActionShape.cube => 'square',
      _ => 'burst',
    };
    final fromSelf = tpl.shape == ActionShape.self || tpl.shape == ActionShape.aura;
    final area = tpl.shape == ActionShape.single ? 0 : tpl.size.clamp(1, 60);
    final resolver = CombatResolver(paizo: _engine.runeModel, roller: _roller);
    final saveDef = [..._engine.saves, ..._engine.otherChecks].where((d) => d['id'] == saveId).firstOrNull;
    final saveName = saveDef == null ? saveId.toUpperCase() : s.pick(saveDef['abbr'] ?? saveDef['name']);
    final onFail = [for (final x in ((ga.action['onFail'] as List?) ?? const []).whereType<Map>()) '${x['condition']}'];

    _table.startTargeting(TargetRequest(
      actorTokenId: tok.id,
      label: label,
      rangeSquares: tpl.range,
      areaRadius: area,
      areaFromSelf: fromSelf,
      areaShape: shape,
      needsSight: false,
      onCancel: refund,
      chance: (t) {
        final cb = _combatantOf(t);
        return cb == null ? null : saveFailChance(cb.saveBonus(saveId), dc);
      },
      chanceLabel: s.t('target.fail'),
      onConfirm: (targets) {
        if (!mounted) return;
        // Dano da área: cada parcela rolada uma vez, igual para todos.
        final rolls = [for (final p in tpl.damage) (p, _roller.roll(p.dice))];
        final lines = <String>[
          if (rolls.isNotEmpty)
            '${s.t('atk.damage')}: ${[for (final (p, r) in rolls) '${p.dice} = ${r.breakdown} ${_damageName(p.type)}'].join(' + ')}',
        ];
        for (final t in targets) {
          final cb = _combatantOf(t);
          if (cb == null) continue;
          final res = resolver.save(cb, saveId: saveId, dc: dc, apply: false);
          var dmg = 0;
          for (final (p, r) in rolls) {
            dmg += cb.adjustDamage(saveDamage(r.total, res.degree, paizo: _engine.runeModel, halfOnSave: tpl.halfOnSave), p.type);
          }
          _lastDealt = 0;
          if (dmg > 0) {
            _applyToTarget(t, cb, damage: dmg);
            _float(t, '-$dmg', damageColor(rolls.first.$1.type));
          }
          final failed = res.degree == Degree.failure || res.degree == Degree.criticalFailure;
          final conds = <String>[];
          if (failed) {
            for (final id in onFail) {
              final def = _engine.conditionDef(id);
              if (def == null) continue;
              conds.add(s.pick(def['name']));
              if (_isDm) {
                cb.addCondition(id);
              } else {
                _pendingCombat.add({'tokenId': t.id, 'condition': id});
              }
            }
          }
          if (_lastDealt > 0) _notifyAttacked(t, actor, attackerId: tok.id);
          lines.add('${cb.name}: ${res.total} vs ${s.t('combat.dc')} $dc · ${_degreeText(res.degree, save: true)}'
              '${rolls.isEmpty ? '' : ' · $dmg ${s.t('combat.damageShort')}'}'
              '${conds.isEmpty ? '' : ' · ${conds.join(', ')}'}');
        }
        if (creature != null) markSpent(creature, ga);
        if (_isDm) {
          _table.save();
          _changed();
        }
        _log({
          'label': label,
          'expr': '$saveName · ${s.t('combat.dc')} $dc',
          'total': '✦',
          'detail': targets.isEmpty ? s.t('combat.noTargets') : lines.join('\n'),
        });
        if (!_isDm) _sendToHost();
      },
    ));
    return true;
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
      builder: (_) => NewCharacterDialog(engine: _engine, owner: _isDm ? 'DM' : widget.playerName),
    );
    if (created == null) return;
    if (!_isDm) {
      // Ficha feita pelo jogador já é dele.
      created.owner = widget.playerName;
      setState(() {
        _characters.add(created);
        _selectedId = created.id;
        _sync();
      });
      widget.client?.send({'uploads': _uploadsFor([created]), 'newCharacter': _outgoing(created)});
      _sendToHost();
      return;
    }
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
        'map' => Icons.palette_outlined,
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
        isDm: _isDm,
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
        onApplyValue: _applyDroppedValue,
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
    InventoryGrid.spendEquip = _spendEquip;
    InventoryGrid.throwItem = _throwItem;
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
            myTurn: _creatureActive(dmToken),
            onEndTurn: _mode == TableMode.exploration ? null : () => _table.requestNextTurn?.call(),
            onStrike: (st, bonus, label, refund) => _creatureStrike(dmToken, st, bonus, label, refund),
            speedSquares: _creatureSpeed(dmToken),
            onBeforeAction: _snapshot,
            canChangeMove: (mode) => _canChangeMove(dmToken, null, mode),
            onAbility: (ga, refund) => _abilityArea(dmToken, dmToken.name, ga,
                ((ga.action['dc'] as num?) ?? 10).toInt(), refund, creature: dmToken.creature),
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
            onAttack: (atk, label, refund, [then]) => _attackWithTarget(barChar, atk, label, refund, then),
            onOpenSheet: () => _openSheet(barChar),
            onLog: _log,
            combat: _campaign['combat'] as Map<String, dynamic>?,
            myTurn: _isMyTurn(barChar),
            onEndTurn: () => _endTurn(barChar),
            onCastSpell: (sp, lvl, refund) => _castSpell(barChar, sp, lvl, refund),
            isDm: _isDm,
            onBeforeAction: _isDm ? _snapshot : null,
            currentEntry: _isCurrentEntry(barChar),
            canTakeCover: () => _canTakeCover(barChar),
            canChangeMove: (mode) => _canChangeMove(_tokenOf(barChar), barChar, mode),
            onAbilityAction: (ga, refund) {
              final tok = _tokenOf(barChar);
              return tok != null && _abilityArea(tok, barChar.name, ga, _engine.actionDc(barChar, ga.action), refund);
            },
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

    // Modo de edição: editor de mapas aberto. Tokens não respondem ao mestre
    // e o tempo da mesa para (para todos).
    final editMode = _isDm && (desktop ? _openWindows.contains('map') : _mobilePanel == 'map');
    if (_table.editMode != editMode) {
      _table.editMode = editMode;
      _campaign['paused'] = editMode;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _broadcastSoon();
      });
    }
    TurnClock.paused = _campaign['paused'] == true;

    final sidebar = Container(
      width: 60,
      margin: const EdgeInsets.only(right: 8),
      padding: EdgeInsets.only(top: editMode ? 36 : 8, bottom: 8),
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
            // Régua junto dos ícones de todos (logo depois das configurações).
            if (id == 'settings') ...[
            // Régua e alerta (todos). Toque duplo escolhe a cor do alerta.
            Tooltip(
              message: s.t('side.ruler'),
              child: GestureDetector(
                key: const ValueKey('side-ruler'),
                onTap: () => setState(() => _table.ruler = !_table.ruler),
                onDoubleTap: _pickPingColor,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _table.ruler ? HubColors.gold.withValues(alpha: 0.22) : null,
                  ),
                  child: Stack(alignment: Alignment.center, children: [
                    const Icon(Icons.straighten, color: HubColors.gold),
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: Color(AppSettingsScope.of(context).pingColor),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black, width: 1),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
              const SizedBox(height: 4),
            ],
          ],
          if (_isDm) ...[
            const Divider(indent: 12, endIndent: 12),
            const SizedBox(height: 4),
            Tooltip(
              message: s.t('side.cheats'),
              child: IconButton(
                key: const ValueKey('side-cheats'),
                isSelected: _table.cheats,
                style: IconButton.styleFrom(
                  backgroundColor: _table.cheats ? HubColors.ember.withValues(alpha: 0.3) : null,
                ),
                icon: Icon(Icons.auto_fix_high, color: _table.cheats ? HubColors.ember : const Color(0xFFE8A0FF)),
                onPressed: () {
                  setState(() => _table.cheats = !_table.cheats);
                  _table.touch();
                  if (_table.cheats) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.t('side.cheatsOn')), duration: const Duration(seconds: 2)));
                  }
                },
              ),
            ),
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
      child: Stack(children: [
        Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          sidebar,
          Expanded(
            child: Column(children: [
              if (_isDm)
                _ModeBar(mode: _mode, onChanged: _setMode)
              else
                Row(children: [
                  Chip(label: Text('${s.t('mode.title')}: ${s.t('mode.${_mode.name}')}')),
                  if (widget.client != null)
                    IconButton(
                      tooltip: s.t('net.roster'),
                      icon: const Icon(Icons.groups_outlined),
                      onPressed: _showRoster,
                    ),
                ]),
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
                    TextButton(onPressed: _requestPreviousSheet, child: Text(s.t('player.previous'))),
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
        if (editMode) const Positioned.fill(child: RgbBorder(dividers: [72])),
        if (editMode)
          Positioned(
            left: 18,
            top: 4,
            child: Tooltip(
              message: s.t('editor.exitEdit'),
              child: Material(
                color: HubColors.ember,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() {
                    _openWindows.remove('map');
                    if (_mobilePanel == 'map') _mobilePanel = null;
                    _table.setTool(TableTool.move);
                  }),
                  child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.close, size: 20, color: Colors.white)),
                ),
              ),
            ),
          ),
      ]),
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
              onGive: _isDm && _host != null ? () => _giveSheet(ch) : null,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text(s.t(_isDm ? 'sheet.listHintDm' : 'sheet.listHint'),
              style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ),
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
        widget.client?.send({'uploads': _uploadsFor([ch]), 'newCharacter': _outgoing(ch)});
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
    this.onGive,
  });

  final Character character;
  final bool selected;
  final bool levelUp;
  final VoidCallback onTap;
  final VoidCallback onOpen;
  final VoidCallback onExport;

  /// Só o mestre apaga fichas.
  final VoidCallback? onDelete;

  /// Mestre com sala aberta: entrega a ficha a um jogador.
  final VoidCallback? onGive;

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
              onSelected: (v) => switch (v) {
                'export' => onExport(),
                'give' => onGive?.call(),
                _ => onDelete?.call(),
              },
              itemBuilder: (ctx) => [
                if (onGive != null)
                  PopupMenuItem(
                    value: 'give',
                    child: ListTile(dense: true, leading: const Icon(Icons.person_pin), title: Text(ctx.tr('sheet.giveTo'))),
                  ),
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
    this.isDm = false,
  });

  final GameSystem system;
  final TextEditingController controller;
  final List<dynamic> log;
  final ValueChanged<String> onRoll;
  final RulesEngine engine;
  final ValueChanged<Map> onApplyEffect;

  /// O mestre pode arrastar os valores rolados para os tokens (dano/cura).
  final bool isDm;

  Widget _dragValue(Object? raw, Widget child) {
    final v = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (!isDm || v == null || v <= 0) return child;
    return Draggable<DiceValueDrag>(
      data: DiceValueDrag(v),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Transform.translate(
          offset: const Offset(-22, -22),
          child: CircleAvatar(
            radius: 22,
            backgroundColor: HubColors.gold,
            child: Text('$v', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
          ),
        ),
      ),
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: child),
    );
  }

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
                      leading: _dragValue(
                        e['total'],
                        SizedBox(
                          width: 44,
                          child: Text('${e['total']}',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
                        ),
                      ),
                      title: Text(e['label'] as String? ?? '${e['expr']}'),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text([
                          if (e['label'] != null) '${e['expr']}',
                          if ('${e['detail']}'.isNotEmpty) '${e['detail']}',
                        ].join('  ')),
                        if (e['damage'] != null)
                          _dragValue(
                            e['damage'],
                            Text(
                              '${s.t('atk.damage')}: ${e['damage']}${crit == 'nat20' ? ' (${s.t('atk.crit')})' : ''}  ·  ${e['damageDetail']}',
                              style: const TextStyle(color: HubColors.ember, fontWeight: FontWeight.w600),
                            ),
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
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _password.text = widget.session?.password ?? '';
    HostSession.localAddresses().then((v) {
      if (mounted) setState(() => _ips = v);
    });
    HostSession.globalIPv6().then((v) {
      if (mounted) setState(() => _ipv6 = v);
    });
  }

  Widget _internet(AppStrings s) => ValueListenableBuilder<String>(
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
      );

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final running = _session?.running ?? false;
    return AlertDialog(
      title: Text(s.t('host.title')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            // ---------- Quem está na sala: o mestre primeiro, depois os jogadores
            if (running) ...[
              Text(s.t('net.roster'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
              const SizedBox(height: 4),
              ValueListenableBuilder<List<String>>(
                valueListenable: _session!.players,
                builder: (context, players, _) => ValueListenableBuilder<Map<String, int>>(
                  valueListenable: _session!.pings,
                  builder: (context, pings, _) => RosterList(
                    entries: [
                      (name: s.t('net.dmYou'), ping: null, dm: true),
                      for (final pl in players) (name: pl, ping: pings[pl], dm: false),
                    ],
                    onKick: (name) => _session!.kick(name),
                  ),
                ),
              ),
              const Divider(height: 24),
            ],
            // ---------- Configurações da sala
            Text(s.t('net.settings'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
            const SizedBox(height: 6),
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
            TextField(
              controller: _password,
              obscureText: !_showPassword,
              readOnly: running,
              decoration: InputDecoration(
                labelText: s.t('host.password'),
                suffixIcon: IconButton(
                  icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (running) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: !_session!.locked,
                title: Text(s.t(_session!.locked ? 'net.roomClosed' : 'net.roomOpen')),
                subtitle: Text(s.t('net.roomHint'), style: const TextStyle(fontSize: 11)),
                onChanged: (v) => setState(() => _session!.locked = !v),
              ),
              Text(s.t('net.addresses'), style: const TextStyle(color: HubColors.textMuted)),
              SelectableText(
                [for (final ip in _ips) '$ip:${_session!.port}', '127.0.0.1:${_session!.port}'].join('\n'),
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 8),
              Text(s.t('net.internet'), style: const TextStyle(color: HubColors.textMuted)),
              _internet(s),
            ],
            const SizedBox(height: 12),
            Text(s.t('net.hostNote'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ]),
        ),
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

/// Lista da sala: mestre primeiro, jogadores abaixo, com o ping de cada um.
class RosterList extends StatelessWidget {
  const RosterList({super.key, required this.entries, this.onKick});
  final List<({String name, int? ping, bool dm})> entries;
  final void Function(String name)? onKick;

  static Color pingColor(int? ms) => ms == null
      ? HubColors.textMuted
      : ms < 80
          ? const Color(0xFF4CAF50)
          : ms < 200
              ? const Color(0xFFFFC107)
              : HubColors.ember;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Column(children: [
      for (final e in entries)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(e.dm ? Icons.shield_moon : Icons.person, color: e.dm ? HubColors.gold : HubColors.text),
          title: Text(e.name, style: TextStyle(fontWeight: e.dm ? FontWeight.w700 : FontWeight.w500)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.network_cell, size: 16, color: pingColor(e.ping)),
            const SizedBox(width: 4),
            Text(e.ping == null ? (e.dm ? s.t('net.host') : '…') : s.t('net.ping', {'n': '${e.ping}'}),
                style: TextStyle(fontSize: 12, color: pingColor(e.ping))),
            if (!e.dm && onKick != null)
              IconButton(
                tooltip: s.t('net.kick'),
                icon: const Icon(Icons.person_remove, size: 18),
                onPressed: () => onKick!(e.name),
              ),
          ]),
        ),
      if (entries.length == 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(s.t('net.noPlayers'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        ),
    ]);
  }
}
