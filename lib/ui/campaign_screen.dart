import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../rules/house_rules.dart';
import '../audio/sfx.dart';
import '../combat/feature_effects.dart';
import '../combat/ability_actions.dart';
import '../combat/ability_logic.dart';
import '../combat/npc_spells.dart' show npcSlotsLeft;
import '../combat/capability.dart' show reactionMode, opportunityKey;
import '../combat/reaction_triggers.dart';
import '../combat/action_template.dart' show ActionCheck, ActionShape;
import '../combat/movement_modes.dart';
import '../combat/combat.dart';
import '../combat/spell_info.dart';
import '../combat/targeting.dart';
import '../games/translations.dart' show originalText;
import '../core/app_version.dart';
import '../core/dice.dart';
import '../core/session_log.dart';
import '../audio/music_engine.dart';
import '../core/image_store.dart';
import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import '../games/bestiary.dart';
import '../games/feat_refresh.dart';
import '../games/game_system.dart';
import '../net/net_session.dart';
import '../rules/ancestry_rules.dart';
import '../rules/catalog_build.dart';
import '../rules/character.dart';
import '../rules/rules_engine.dart';
import '../saves/save_repository.dart';
import '../table/jump.dart' show fallDamage, fallDamageLevels;
import '../rules/ammo.dart';
import '../table/table_map.dart';
import 'items/item_editor.dart';
import 'join_game_screen.dart' show ConnectionErrorScreen;
import 'sheet/character_sheet.dart';
import 'sheet/inventory_grid.dart';
import 'sheet/level_up_dialog.dart';
import 'sheet/new_character_dialog.dart';
import 'dice/dice3d.dart';
import 'bestiary_panel.dart';
import 'documents_panel.dart';
import 'notes_quests.dart';
import 'rest_ui.dart';
import '../rules/rest_rules.dart';
import '../rules/spell_multi_targets.dart';
import '../rules/spell_targets.dart';
import 'spell_compendium.dart';
import '../rules/level_history.dart';
import '../core/campaign_view.dart';
import 'help_panel.dart';
import 'house_rules_ui.dart';
import 'items/item_compendium.dart';
import 'sheet/sheet_pdf.dart';
import 'sheet/sheet_transfer.dart';
import '../rules/companions.dart' show liveCompanion;
import 'items/chest_ui.dart';
import 'items/stash_ui.dart';
import 'items/item_aura.dart' show ItemView, itemIconWidget;
import 'sidebar/system_sidebar.dart';
import 'hotbar/game_hotbar.dart';
import '../rules/shared_stash.dart';
import 'music_panel.dart';
import 'table/maps_list_panel.dart';
import 'world/star_extras.dart' show ShapeSet, addSectorPoint, bakeSectorCuts, resolveSectorOverlap, resolveShapeOverlap, sectorAnchor, sectorArmed;
import 'world/zones.dart' show currentZoneSpace, nodeAt, nodeList, validPath;
import 'world/world_map.dart';
import 'world/world_panel.dart';
import 'game_settings_panel.dart';
import 'rules_panel.dart';
import 'table/map_editor_panel.dart';
import 'table/table_view.dart';
import 'widgets/action_icon.dart' show TurnResourceIcon;
import '../combat/abilities.dart';
import '../combat/feature_effects.dart' show describeEffects;
import 'widgets/damage_icons.dart' show DamageText, damageLabel;
import 'widgets/blink.dart';
import 'widgets/mini_chat.dart';
import 'widgets/color_wheel.dart';
import 'widgets/floating_window.dart';

import 'widgets/rgb_border.dart';
import 'widgets/turn_clock.dart' show TurnClock;
import 'theme.dart';
import 'widgets/hub_widgets.dart';
import 'widgets/confirm.dart';
import 'widgets/pawn_drag.dart';
import 'widgets/radial_picker.dart';
import 'sheet/ancestry_images.dart';
import '../rules/forms_summons.dart';
import '../rules/vitality_network.dart';
import '../rules/creature_art.dart' show creatureArtFor;
import 'widgets/player_name.dart';
import '../core/identity.dart';
import '../core/image_resize.dart';
import '../net/client_cache.dart';
import '../table/stealth.dart' show StealthConfig;

part 'campaign_abilities.dart';
part 'campaign_reactions.dart';
part 'campaign_panels.dart';
part 'campaign_ammo.dart';
part 'campaign_forms.dart';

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
  FeatTextRefresh? _featText;

  /// Ficha lida da campanha ou da rede, com os talentos do catálogo no
  /// idioma atual (a cópia salva guarda o idioma da escolha).
  Character _readCharacter(Map<String, dynamic> json) {
    final character = Character.fromJson(json);
    _featText?.refresh(character.feats);
    return character;
  }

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
    ..onFall = ((t, n) => unawaited(_onCheatFall(t, n)))
    ..onTurnStart = ((t) {
      _summonsTurnStart(t);
      _logicTurnStart(t);
      _reactionEvents({'turnStart'}, t, only: [t]);
    })
    ..onTurnEnd = ((t) {
      _formsTurnEnd(t);
      _logicTurnStart(t, end: true);
      _lingeringTurnEnd(t);
      _reactionEvents({'turnEnd'}, t, only: [t]);
    })
    ..onStep = _logicStepped
    ..onClockTick = (() => _formsClockTick())
    ..onCombatStart = ((fighters) {
      _passivesOnCombatStart(fighters);
      for (final f in fighters) {
        _reactionEvents({'initiative'}, f, only: [f]);
      }
    });

  Map<String, dynamic> get _campaign => widget.save.campaign;

  List<dynamic> get _rollLog =>
      (_campaign['rollLog'] as List?) ?? (_campaign['rollLog'] = <dynamic>[]);

  /// Mini chat (José, 31/12): mensagens digitadas e tudo do histórico que
  /// não é rolagem de dados (ações, magias, avisos).
  List<dynamic> get _chatLog => (_campaign['chat'] as List?) ?? (_campaign['chat'] = <dynamic>[]);

  late final SessionLog _sessionLog = SessionLog(widget.save.id);

  /// Põe a entrada no histórico de rolagens ou no chat.
  void _addLogEntry(Map<String, dynamic> e) {
    final list = isDiceEntry(e) ? _rollLog : _chatLog;
    list.insert(0, e);
    if (list.length > sessionLogMax) list.removeRange(sessionLogMax, list.length);
    _sessionLog.save(_rollLog, _chatLog);
  }

  /// Mensagem digitada no mini chat (vai para todos, mesmo com rolagens ocultas).
  void _sendChat(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    _log({'text': t.length > 500 ? t.substring(0, 500) : t, 'public': true});
  }

  /// Personagem selecionado (jogadores só selecionam as próprias fichas).
  Character? get _selected {
    final pool = _visibleCharacters;
    return pool.where((c) => c.id == _selectedId).firstOrNull ?? pool.firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    _engine.houseOf = () => HouseRules.of(_campaign);
    // Chat e rolagens recomeçam a cada abertura (arquivo temporário, nunca no save).
    if (widget.isDm) {
      _rollLog.clear();
      _chatLog.clear();
    }
    unawaited(_sessionLog.reset());
    // Fechar o app com a mesa aberta: o texto da confirmação muda e o mestre salva.
    AppExitGuard.context = widget.isDm ? 'dm' : 'player';
    if (widget.isDm) unawaited(_loadThumb());
    _publishOnline();
    AppExitGuard.beforeExit = () async {
      if (!mounted || !widget.isDm) return;
      _sync();
      await widget.saves.save(widget.save);
    };
    creatureGlossary = widget.system.mapOf('creatureAbilityGlossary');
    // Compêndio de criaturas em memória: tokens antigos pegam dele as ações
    // das habilidades (ex.: sopro) que ainda não tinham.
    unawaited(Bestiary.load(widget.system.id).then((_) {
      if (mounted) setState(() {});
    }).catchError((Object _) {}));
    // Mestre: armas antigas das fichas viram ataques (nunca consumíveis).
    if (widget.isDm) {
      unawaited(ItemCatalog.load(widget.system.id).then((cat) {
        if (mounted && repairWeaponItems(_engine, cat, _characters)) _changed();
      }).catchError((Object _) {}));
    }
    _characters = ((_campaign['characters'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => _readCharacter(Map<String, dynamic>.from(m)))
        .toList();
    // IDs antigos de ancestralidade/herança/talento (ex.: 'dwarf') → atuais.
    // SF2e com catálogos: valores antigos ambíguos ficam guardados para revisão.
    for (final c in _characters) {
      if (!_engine.migrateLegacyCatalogSheet(c)) _engine.migrateAncestryIds(c);
    }
    // Saves antigos: baú comunitário começa vazio.
    if (widget.isDm) stashOf(_campaign);
    if (widget.system.id == 'pf2e' || widget.system.id == 'sf2e') {
      unawaited(FeatCatalog.load(widget.system.id).then((feats) {
        final index = FeatTextRefresh(feats);
        if (!mounted || index.isEmpty) return;
        setState(() {
          _featText = index;
          for (final c in _characters) {
            index.refresh(c.feats);
          }
        });
      }));
    }
    _mode = TableMode.values.firstWhere(
      (m) => m.name == _campaign['tableMode'],
      orElse: () => TableMode.exploration,
    );
    _lastSaved = widget.save.updatedAt;
    // A música do Hub fica só no Hub (mestre e jogadores).
    MenuMusic.instance?.suspend();
    // Itens: o mestre vê tudo; o jogador vê os não identificados escondidos.
    ItemView.isDm = widget.isDm;
    ItemView.system = widget.system.id;
    if (widget.isDm) _autosave.start();
    final client = _client;
    if (client != null) {
      _watchClient(client);
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkPlayerSheet());
      _directTimer = Timer.periodic(const Duration(seconds: 90), (_) => _tryDirect());
      if (client.route == 'relay') Timer(const Duration(seconds: 20), _tryDirect);
    }
  }

  // ---------------------------------------------------------------- Conexão do jogador

  /// Jogador: a conexão com o mestre (troca ao reconectar ou ao passar do
  /// servidor reserva para a conexão direta).
  late ClientSession? _client = widget.client;
  Timer? _directTimer;
  bool _upgrading = false;

  /// Reconectando sem sair da mesa: tentativa atual (0 = conectado).
  int _reconnectTry = 0;
  static const _reconnectWaits = [2, 3, 5, 8, 12, 15];

  void _watchClient(ClientSession client) {
    _clientSub?.cancel();
    _clientSub = client.states.listen(_applyRemoteState);
    client.roster.addListener(_publishOnline);
    client.closed.then((_) {
      // Conexão antiga trocada por outra: não é queda.
      if (!mounted || client.closedByUser || !identical(client, _client)) return;
      if (client.endReason == 'lost') {
        unawaited(_reconnectInPlace(client));
        return;
      }
      _leaveWithError(client, client.endReason);
    });
  }

  /// Expulsão, mestre encerrou ou não deu para voltar: tela intermediária.
  void _leaveWithError(ClientSession client, String reason, {String? detail}) {
    Navigator.of(context).pushReplacement(fadeRoute(ConnectionErrorScreen(
      reason: reason,
      detail: detail,
      name: client.name,
      code: client.code,
      password: client.password,
      address: client.joinAddress ?? '',
    )));
  }

  /// Queda (José, 23/12): a mesa fica aberta, com um aviso, e o app tenta
  /// voltar sozinho por ~45 s antes de desistir. O cache evita baixar tudo.
  Future<void> _reconnectInPlace(ClientSession old) async {
    String? last;
    for (var i = 0; i < _reconnectWaits.length; i++) {
      if (!mounted) return;
      setState(() => _reconnectTry = i + 1);
      await Future<void>.delayed(Duration(seconds: _reconnectWaits[i]));
      if (!mounted || !identical(old, _client)) return;
      try {
        final s = await ClientSession.rejoin(old);
        if (!mounted) {
          unawaited(s.close());
          return;
        }
        _swapClient(old, s);
        return;
      } on JoinRejected catch (e) {
        if (!mounted) return;
        // Recusa de verdade (senha, versão, sala trancada): não insiste.
        if (e.reason != 'nameTaken') {
          _leaveWithError(old, 'reconnectFailed', detail: context.strings.t('net.reject.${e.reason}', {'host': e.hostVersion ?? '?', 'mine': appVersion}));
          return;
        }
      } catch (e) {
        last = e is ConnectFailed ? context.strings.t('net.fail.${e.kind}', {'address': e.address}) : '$e';
      }
    }
    if (mounted && identical(old, _client)) _leaveWithError(old, 'reconnectFailed', detail: last);
  }

  /// Troca a conexão sem sair da mesa: a nova manda a mesa de novo.
  void _swapClient(ClientSession old, ClientSession s) {
    old.roster.removeListener(_publishOnline);
    _client = s;
    _watchClient(s);
    if (!old.closedByUser) unawaited(old.close());
    _applyRemoteState(Map<String, dynamic>.from((s.welcome['campaign'] as Map?) ?? const {}));
    setState(() => _reconnectTry = 0);
    _publishOnline();
  }

  /// Entrou pelo servidor reserva: de tempos em tempos tenta a conexão
  /// direta (melhor ping, sem depender dos servidores públicos) e passa
  /// para ela sem sair da mesa.
  Future<void> _tryDirect() async {
    final old = _client;
    if (old == null || old.route != 'relay' || _upgrading || _reconnectTry > 0) return;
    _upgrading = true;
    try {
      final s = await ClientSession.tryDirect(old);
      if (s == null) return;
      if (!mounted || !identical(old, _client) || _reconnectTry > 0) {
        unawaited(s.close());
        return;
      }
      _swapClient(old, s);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t('net.upgraded'))));
    } finally {
      _upgrading = false;
    }
  }

  /// Aviso de reconexão por cima da mesa.
  Widget? _reconnectBanner() {
    if (_reconnectTry == 0) return null;
    final s = context.strings;
    return Material(
      key: const Key('reconnect-banner'),
      color: Colors.black.withValues(alpha: 0.75),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Text(s.t('net.reconnectingInPlace', {'n': '$_reconnectTry', 'max': '${_reconnectWaits.length}'}),
              style: const TextStyle(color: HubColors.gold)),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- Mapa-mundi e músicas

  // Setores recortados antes da 1.11.1.0: os cantos passam a seguir a borda.
  late final WorldState _world = WorldState(_campaign)..sectors.forEach(bakeSectorCuts);
  bool get _starMap => widget.system.raw['worldMap'] == 'stars' || widget.system.id == 'sf2e';
  bool _dmWorldView = false;
  String? _worldSelected;
  String? _drawingRegion;

  /// Mapa-mundi: zonas com mapa abertas, do mundo para dentro.
  List<String> _worldPath = const [];

  /// Onde o mestre está (`world.dmPath`, vai a todos). Jogadores vão junto
  /// quando ele muda, podem descer mais, mas nunca subir acima dele.
  List<String> get _dmWorldPath =>
      validPath(_world.data, [for (final x in (_world.data['dmPath'] as List?) ?? const []) '$x']);
  String? _dmPathSeen;

  /// Caminho mostrado: o do mestre é o dele; o do jogador segue o mestre.
  List<String> get _viewPath {
    if (_isDm) return validPath(_world.data, _worldPath);
    final dm = _dmWorldPath;
    final key = dm.join('/');
    if (key != _dmPathSeen) {
      _dmPathSeen = key;
      _worldPath = dm; // o mestre abriu outro mapa: todos vão para ele
    }
    final mine = validPath(_world.data, _worldPath);
    return _startsWith(mine, dm) ? mine : dm;
  }

  static bool _startsWith(List<String> p, List<String> prefix) =>
      p.length >= prefix.length && p.take(prefix.length).join('/') == prefix.join('/');

  /// Mapa aberto agora no mapa-mundi (o mundo ou o de uma zona).
  Map<String, dynamic> get _worldNode => nodeAt(_world.data, _viewPath);

  /// Liga/desliga o desenho de um contorno. Ao terminar um setor, confere se
  /// ele invadiu outro (o mestre escolhe quem corta quem).
  Future<void> _setDrawingRegion(String? id) async {
    final prev = _drawingRegion;
    sectorAnchor.value = null;
    sectorArmed.value = null;
    setState(() => _drawingRegion = id);
    if (prev == null || prev == id) return;
    // Zona do mapa-mundi: mesma escolha de quem corta quem.
    final zones = nodeList(_worldNode, 'regions');
    final zone = _starMap ? null : zones.where((x) => x['id'] == prev).firstOrNull;
    if (zone != null) {
      if (await resolveShapeOverlap(context, ShapeSet(zones, currentZoneSpace), zone)) {
        if (!zones.contains(zone) && _worldSelected == prev) _worldSelected = null;
        setState(() {});
      }
      _changed();
      return;
    }
    final sec = _world.sectors.where((x) => x['id'] == prev).firstOrNull;
    if (sec == null) return;
    if (await resolveSectorOverlap(context, _world, sec)) {
      if (!_world.sectors.contains(sec) && _worldSelected == prev) _worldSelected = null;
      setState(() {});
    }
    _changed();
  }

  /// Entra/sai dos mapas das zonas (termina o desenho em andamento).
  void _openWorldPath(List<String> p) {
    if (_drawingRegion != null) _setDrawingRegion(null);
    // Jogador: nunca acima de onde o mestre está.
    if (!_isDm && !_startsWith(p, _dmWorldPath)) p = _dmWorldPath;
    setState(() {
      _worldPath = List.unmodifiable(p);
      _worldSelected = null;
    });
    // Mestre: o mapa que ele abre é aberto para todos.
    if (_isDm) {
      _world.data['dmPath'] = List<String>.of(p);
      _changed();
    }
  }

  late final MusicEngine _engine3 = MusicEngine(onComplete: _onTrackComplete, onNearEnd: _onTrackNearEnd)..init();
  bool? _musicConsent; // jogador: null = ainda não perguntado
  String? _waitUntilChange;
  Set<String> _downedPlayers = {};
  Set<String> _downedFoes = {};
  final _rnd = Random();

  /// PDFs da campanha (livros, handouts): `[{id, title, path}]`.
  List<Map<String, dynamic>> get _documents {
    final raw = _campaign['documents'];
    if (raw is List<Map<String, dynamic>>) return raw;
    final list = [for (final d in (raw as List?) ?? const []) if (d is Map) Map<String, dynamic>.from(d)];
    _campaign['documents'] = list;
    return list;
  }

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
    if (isFile && _client != null) {
      final local = _client!.localAsset(source);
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

  /// Jogador: anotações editadas aqui que o mestre ainda não devolveu (um
  /// estado do mestre que chegue antes não as apaga da tela).
  List<Map<String, dynamic>>? _myNotesPending;
  bool _myNotesDirty = false;

  /// Mestre: rolagens ocultas (só ele vê no histórico).
  bool _hiddenRolls = false;

  /// Objetivo atual fechado nesta tela (`id|shownAt`).
  String? _dismissedQuest;

  /// Anotações: `{general: [...], players: {nome: [...]}}` (todos recebem
  /// as gerais e só as próprias) e `dmNotebook` (só o mestre).
  Map<String, dynamic> get _notebook => NotebookPanel.mapIn(_campaign, 'notebook');

  List<Map<String, dynamic>> get _dmNotebook => NotebookPanel.notesIn(_campaign, 'dmNotebook');

  /// Objetivos: `{items: [...], shown, shownAt}`.
  Map<String, dynamic> get _quests => NotebookPanel.mapIn(_campaign, 'quests');

  /// Jogador: as próprias anotações.
  List<Map<String, dynamic>> get _myNotes => NotebookPanel.notesIn(NotebookPanel.mapIn(_notebook, 'players'), widget.playerName);

  // ---------------------------------------------------------------- Descanso

  /// Jogador: pedido/desistência de descanso que ainda vai ao mestre.
  bool? _pendingRest;

  /// Mestre: quando cada ficha descansou (a cópia antiga do jogador que
  /// chegar logo depois não desfaz espaços de magia e suprimentos).
  final Map<String, DateTime> _restedAt = {};

  /// Pedido de descanso: `{requests: [jogadores], present: [jogadores na mesa]}`.
  Map<String, dynamic>? get _rest => _campaign['rest'] is Map ? NotebookPanel.mapIn(_campaign, 'rest') : null;
  List<String> get _restRequests => [for (final p in (_rest?['requests'] as List?) ?? const []) '$p'];

  /// Mestre: personagens que descansariam agora (de jogadores conectados).
  List<Character> get _restPeople => restParticipants(_characters, {...?_host?.players.value});

  /// Mestre: atualiza o pedido (quem pediu continua só se estiver no jogo).
  void _updateRest({String? player, bool? on}) {
    final online = {...?_host?.players.value};
    final req = [for (final p in _restRequests) if (online.contains(p)) p];
    if (player != null) {
      req.remove(player);
      if (on == true && _mode == TableMode.exploration && online.contains(player)) req.add(player);
    }
    if (req.isEmpty) {
      _campaign.remove('rest');
    } else {
      _campaign['rest'] = {
        'requests': req,
        'present': {for (final c in _restPeople) c.owner}.toList(),
      };
    }
  }

  /// Jogador: pede (ou desiste do) descanso.
  void _requestRest(bool on) {
    final req = _restRequests..remove(widget.playerName);
    if (on) req.add(widget.playerName);
    _campaign['rest'] = {...?_rest, 'requests': req};
    _pendingRest = on;
    _changed();
  }

  /// Mestre: faz o descanso dos personagens presentes.
  void _doRest(RestKind kind) {
    final s = context.strings;
    if (kind != RestKind.supreme && _mode != TableMode.exploration) return;
    // Supremo (total e gratuito): todos os personagens, com ou sem jogador.
    final people = kind == RestKind.supreme ? List.of(_characters) : _restPeople;
    if (people.isEmpty) return;
    if (kind == RestKind.supplies && !anyoneHasSupplies(people)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('rest.nobodyHasSupplies'))));
      return;
    }
    final out = performRest(_engine, people, kind);
    for (final c in people) {
      _table.touchByDm(c.id);
      _restedAt[c.id] = DateTime.now();
    }
    _campaign.remove('rest');
    _log({
      'label': s.t('rest.log.${kind.name}'),
      'expr': [
        for (final (c, hp, spent) in out.rested)
          [s.t('rest.logHp', {'name': c.name, 'hp': '$hp'}), if (spent) s.t('rest.logSpent')].join(', '),
      ].join(' · '),
      'total': '💤',
      'detail': out.noSupplies.isEmpty ? '' : s.t('rest.logMissing', {'names': out.noSupplies.map((c) => c.name).join(', ')}),
      'public': true,
    });
    _changed();
  }

  /// Nível médio das fichas dos jogadores (criação rápida de NPC).
  int get _partyLevel {
    final pcs = _characters.where((c) => c.owner != 'DM').toList();
    if (pcs.isEmpty) return 1;
    return (pcs.fold<int>(0, (a, c) => a + c.level) / pcs.length).round();
  }

  /// Mestre: mostra a imagem por extenso do NPC na tela dos jogadores.
  void _showAppearance(Map<String, dynamic> creature) {
    final img = creature['portrait'];
    if (img is! String || img.isEmpty) return;
    _campaign['appearance'] = {
      'id': Character.newId(),
      'name': Bestiary.nameOf(creature),
      'image': img,
    };
    _changed();
  }

  /// Jogador: imagem nova do mestre → pop-up "Aparência de X". Só abre
  /// quando o arquivo já chegou (senão tenta de novo na próxima atualização).
  String? _seenAppearance;
  bool _appearanceArmed = false;
  void _checkAppearance() {
    final a = _campaign['appearance'];
    // A imagem que já estava mostrada quando o jogador entrou não reabre.
    if (!_appearanceArmed) {
      _appearanceArmed = true;
      if (a is Map) _seenAppearance = '${a['id']}';
      return;
    }
    if (_isDm || a is! Map || a['id'] == null || a['id'] == _seenAppearance) return;
    final remote = '${a['image'] ?? ''}';
    final local = _client?.localAsset(remote) ?? (File(remote).existsSync() ? remote : null);
    if (local == null || !File(local).existsSync()) return;
    _seenAppearance = '${a['id']}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showAppearanceDialog(context, '${a['name'] ?? ''}', local);
    });
  }

  /// Descanso individual (regra de casa): o jogador gasta o próprio
  /// suprimento na exploração, sem esperar o mestre. Quem decide é o mestre
  /// (o pedido do jogador chega aqui).
  void _soloRest(Character c) {
    if (!_house.soloRest || _mode != TableMode.exploration) return;
    if (!_isDm) {
      _pendingCombat.add({'soloRest': c.id});
      _sendToHost();
      return;
    }
    final s = context.strings;
    final out = performRest(_engine, [c], RestKind.supplies);
    if (out.rested.isEmpty) return;
    _table.touchByDm(c.id);
    _restedAt[c.id] = DateTime.now();
    _log({
      'label': s.t('rest.log.solo'),
      'expr': s.t('rest.logHp', {'name': c.name, 'hp': '${out.rested.first.$2}'}),
      'total': '💤',
      'detail': s.t('rest.logSpent'),
      'public': true,
    });
    _changed();
  }

  /// Descanso curto individual (10 minutos): qualquer personagem, na
  /// exploração, sem o mestre aprovar e sem suprimento. Jogador pede ao
  /// mestre, que aplica (só nos personagens dele).
  void _shortRest(Character c) {
    if (_mode != TableMode.exploration) return;
    if (!_isDm) {
      _pendingCombat.add({'shortRest': c.id});
      _sendToHost();
      return;
    }
    final s = context.strings;
    final out = performShortRest(_engine, c);
    _table.touchByDm(c.id);
    _log({
      'label': s.t('rest.log.short'),
      'expr': [
        c.name,
        if (out.focus > 0) s.t('rest.shortFocus'),
        if (out.uses > 0) s.t('rest.shortUses', {'n': '${out.uses}'}),
        for (final id in out.cleared) s.t('rest.shortCleared', {'cond': s.pick(_engine.conditionDef(id)?['name'] ?? id)}),
        if (!out.anything) s.t('rest.shortNothing'),
      ].join(' · '),
      'total': '☕',
      'detail': '',
      'public': true,
    });
    _changed();
  }

  void _rejectRest() {
    _campaign.remove('rest');
    _log({'label': context.strings.t('side.rest'), 'expr': context.strings.t('rest.rejected'), 'total': '💤', 'detail': '', 'public': true});
    _changed();
  }

  void _openRest() => showRestDialog(
        context,
        isDm: _isDm,
        exploration: _mode == TableMode.exploration,
        me: widget.playerName,
        requests: _restRequests,
        participants: _isDm ? _restPeople : const [],
        mine: _characters.where((c) => c.owner == widget.playerName).toList(),
        onRequest: _requestRest,
        onRest: _doRest,
        onSolo: _house.soloRest ? _soloRest : null,
        shortRestFor: _isDm ? List.of(_characters) : _characters.where((c) => c.owner == widget.playerName).toList(),
        onShortRest: _shortRest,
      );

  Widget? _restBanner() {
    final req = _restRequests;
    if (req.isEmpty || _mode != TableMode.exploration) return null;
    return RestBanner(
      key: const ValueKey('rest-banner'),
      requests: req,
      present: [for (final p in (_rest?['present'] as List?) ?? const []) '$p'],
      isDm: _isDm,
      me: widget.playerName,
      onJoin: _requestRest,
      onAccept: () => _doRest(RestKind.supplies),
      onReject: _rejectRest,
    );
  }

  void _notesChanged() {
    if (!_isDm) {
      _myNotesPending = [for (final n in _myNotes) Map<String, dynamic>.from(n)];
      _myNotesDirty = true;
    }
    _changed();
  }

  /// Objetivo na tela de todos (null = nenhum, ou fechado nesta tela).
  Map<String, dynamic>? get _shownQuest {
    final id = _quests['shown'];
    if (id == null || '$id|${_quests['shownAt']}' == _dismissedQuest) return null;
    return QuestsPanel.itemsOf(_quests).where((q) => q['id'] == id && (_isDm || q['secret'] != true)).firstOrNull;
  }

  Widget _withQuestBanner(Widget table) {
    final q = _shownQuest;
    final rest = _restBanner();
    final net = _reconnectBanner();
    if (q == null && rest == null && net == null) return table;
    return Stack(children: [
      Positioned.fill(child: table),
      Positioned(
        top: 8,
        left: 0,
        right: 0,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (q != null)
            QuestBanner(
              key: ValueKey('quest-banner-${q['id']}'),
              quest: q,
              onClose: () => setState(() => _dismissedQuest = '${_quests['shown']}|${_quests['shownAt']}'),
            ),
          if (q != null && rest != null) const SizedBox(height: 8),
          ?rest,
          if (net != null) ...[const SizedBox(height: 8), net],
        ]),
      ),
    ]);
  }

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
      // Imagem pequena para a lista de campanhas visitadas do jogador.
      'thumb': ?_thumbSmall,
    };
  }

  /// Mestre: jogadores que já entraram, com a opção de apagar os dados deles.
  Widget _knownPlayers() {
    final s = context.strings;
    final players = PlayerDirectory.of(_campaign);
    if (players.isEmpty) {
      return Text(s.t('gs.playersNone'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted));
    }
    String seen(Object? iso) {
      final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
      if (d == null) return '';
      String two(int v) => v.toString().padLeft(2, '0');
      return '${two(d.day)}/${two(d.month)}/${d.year}';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('gs.playersHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      for (final id in players.keys.toList())
        ListTile(
          key: ValueKey('known-$id'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: PlayerAvatar(avatar: PlayerDirectory.avatarOf(_campaign, id), name: _nameOf(id), color: PlayerDirectory.colorOf(_campaign, id)),
          title: PlayerNameText(id, style: const TextStyle(fontSize: 14)),
          subtitle: Text(s.t('gs.playerInfo', {
            'n': '${_characters.where((c) => c.owner == id).length}',
            'date': seen((players[id] as Map?)?['lastSeen']),
          })),
          trailing: IconButton(
            key: ValueKey('forget-$id'),
            tooltip: s.t('gs.playerForget'),
            icon: const Icon(Icons.person_remove_outlined),
            onPressed: () => _forgetPlayers([id]),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('forget-all'),
          onPressed: () => _forgetPlayers(players.keys.toList()),
          icon: const Icon(Icons.delete_sweep_outlined),
          label: Text(s.t('gs.playersForgetAll')),
        ),
      ),
    ]);
  }

  /// Apaga os dados dos jogadores: fichas voltam ao mestre, anotações saem.
  /// Quem está conectado continua na sala e é registrado de novo.
  Future<void> _forgetPlayers(List<String> ids) async {
    final s = context.strings;
    final ok = await confirmDialog(
      context,
      title: s.t('gs.playerForget'),
      message: s.t('gs.playerForgetText', {'names': ids.map(_nameOf).join(', ')}),
      confirm: s.t('gs.playerForgetOk'),
      danger: true,
      confirmKey: const ValueKey('forget-ok'),
    );
    if (!ok || !mounted) return;
    final players = PlayerDirectory.of(_campaign);
    final notes = NotebookPanel.mapIn(_notebook, 'players');
    final online = _host?.players.value ?? const <String>[];
    for (final id in ids) {
      if (!online.contains(id)) players.remove(id);
      notes.remove(id);
      for (final c in _characters.where((c) => c.owner == id)) {
        c.owner = 'DM';
      }
    }
    _changed();
  }

  /// Mestre: registra quem entrou (ID público) na campanha. Saves de antes
  /// do ID: as fichas e anotações do nome dele passam para o ID.
  void _registerPlayer(String id, Map<String, dynamic> profile) {
    _sync();
    final migrated = PlayerDirectory.register(
      _campaign,
      id,
      profile,
      ownsLegacy: (name) => !PlayerDirectory.isId(name) && _legacyOwned(name),
      migrate: (name) => _migrateOwner(name, id),
    );
    if (migrated != null) _sync();
    // As boas-vindas já levam isto; os outros recebem no próximo envio.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _changed();
    });
  }

  bool _legacyOwned(String name) {
    final n = name.trim().toLowerCase();
    return _characters.any((c) => c.owner.trim().toLowerCase() == n) ||
        NotebookPanel.mapIn(_notebook, 'players').keys.any((k) => k.trim().toLowerCase() == n);
  }

  /// Passa o que era do nome [from] para o ID [to].
  void _migrateOwner(String from, String to) {
    final n = from.trim().toLowerCase();
    for (final c in _characters) {
      if (c.owner.trim().toLowerCase() == n) c.owner = to;
    }
    final notes = NotebookPanel.mapIn(_notebook, 'players');
    for (final k in notes.keys.where((k) => k.trim().toLowerCase() == n).toList()) {
      final moved = notes.remove(k);
      final cur = notes[to];
      notes[to] = [...(cur is List ? cur : const []), ...(moved is List ? moved : const [])];
    }
  }

  /// Quem está conectado, para os nomes em cinza (offline).
  void _publishOnline() {
    PlayerNames.source = () => _campaign;
    PlayerNames.multiplayer = _host != null || _client != null;
    final ids = _host != null
        ? {..._host!.players.value}
        : {for (final r in _client?.roster.value ?? const <Map<String, dynamic>>[]) '${r['id'] ?? r['name']}'};
    if (_client != null) ids.add(widget.playerName);
    if (!(ids.length == PlayerNames.online.value.length && ids.containsAll(PlayerNames.online.value))) PlayerNames.online.value = ids;
  }

  /// Mestre: marca a última vez que cada conectado foi visto.
  void _touchLastSeen() {
    final players = PlayerDirectory.of(_campaign);
    final now = DateTime.now().toIso8601String();
    for (final id in _host?.players.value ?? const <String>[]) {
      final e = players[id];
      if (e is Map) e['lastSeen'] = now;
    }
  }

  /// Imagem da campanha reduzida (base64) para as boas-vindas.
  String? _thumbSmall;

  Future<void> _loadThumb() async {
    try {
      final f = await widget.saves.thumbFile(widget.save);
      if (f == null || !await f.exists()) return;
      final png = await resizeToPng(await f.readAsBytes(), max: 96);
      if (png != null) _thumbSmall = base64Encode(png);
    } catch (_) {}
  }

  /// Mestre: jogadores que pediram para esperar uma ficha.
  final Set<String> _waitingPlayers = {};
  bool _askedSheet = false;
  bool _waitingForSheet = false;

  /// Nome para mostrar de um jogador (ID público) ou dono antigo (nome).
  String _nameOf(String id) {
    if (_client != null && id == widget.playerName) return _client!.name;
    return _host?.nameOf(id) ?? PlayerDirectory.nameOf(_campaign, id);
  }

  bool _sameName(Character c, String player) => c.name.trim().toLowerCase() == _nameOf(player).trim().toLowerCase();

  bool _hasOwnSheet(String player) => _characters.any((c) => c.owner == player || _sameName(c, player));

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
        builder: (_) => NewCharacterDialog(engine: _engine, owner: widget.playerName, lockOwner: true, allowRestricted: false),
      );
      if (created != null) {
        created.owner = widget.playerName;
        setState(() {
          _characters.add(created);
          _selectedId = created.id;
          _sync();
        });
        _client?.send({'uploads': _uploadsFor([created]), 'newCharacter': _outgoing(created)});
        _sendToHost();
        return;
      }
    }
    setState(() => _waitingForSheet = true);
    _client?.send({'waiting': true});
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
              title: Text(s.t('player.giveTitle', {'name': _nameOf(player)})),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, '__new'),
                  child: Text(s.t('player.createFor', {'name': _nameOf(player)}), style: const TextStyle(color: HubColors.gold)),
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
      final match = _characters.where((c) => c.owner == 'DM' && _sameName(c, player)).firstOrNull;
      if (match != null) {
        match.owner = player;
        changed = true;
      }
    }
    _waitingPlayers.retainWhere((p) => _host?.players.value.contains(p) ?? false);
    _publishOnline();
    _touchLastSeen();
    if (_rest != null) {
      _updateRest(); // quem saiu do jogo sai do pedido
      changed = true;
    }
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
    for (final c in _characters) {
      if (c.owner != widget.playerName && !_sameName(c, widget.playerName)) continue;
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
                    leading: itemIconWidget(it),
                    title: Text('${(it['giftQty'] ?? it['qty'] ?? 1) as num > 1 ? '${it['giftQty'] ?? it['qty']}× ' : ''}${it['name']}'),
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

  // ------------------------------------------------- Inventário compartilhado

  late final SharedInventory _shared = SharedInventory(
    actor: widget.isDm ? 'DM' : widget.playerName,
    isDm: widget.isDm,
    mode: () => _mode,
    characters: () => _characters,
    campaign: () => _campaign,
    submit: _submitStashOp,
    engine: _engine,
    chest: _chestById,
    reach: _reachesChest,
  );

  /// Baú do mapa pelo id (null = foi apagado).
  ChestObj? _chestById(String mapId, String chestId) =>
      _table.maps.where((m) => m.id == mapId).firstOrNull?.chests.where((c) => c.id == chestId).firstOrNull;

  /// Algum token de ficha de [by] está corpo a corpo com o baú?
  bool _reachesChest(String by, String mapId, String chestId) {
    final map = _table.maps.where((m) => m.id == mapId).firstOrNull;
    final chest = map?.chests.where((c) => c.id == chestId).firstOrNull;
    if (map == null || chest == null) return false;
    return map.tokens.any((t) {
      final c = _characters.where((c) => c.id == t.characterId).firstOrNull;
      return c != null && c.owner == by && map.nearChest(chest, t);
    });
  }

  /// Jogador: operações enviadas esperando a confirmação do mestre.
  final Map<String, Completer<String?>> _stashWaits = {};

  /// Mestre: aplica uma operação (dele ou de um jogador) de uma vez.
  /// Recusa fica em `stash.results` para o jogador ver o motivo.
  String? _applyStashOp(Map<String, dynamic> op, {bool broadcast = true}) {
    final r = applyStashOp(
      StashContext(
        characters: _characters,
        campaign: _campaign,
        mode: _mode.name,
        isEquippable: _engine.isEquippable,
        unequip: (c, id) {
          for (final slot in [...c.equipped.keys]) {
            if (c.equipped[slot] == id) _engine.equip(c, slot, null);
          }
        },
        moneyTotal: _engine.moneyTotal,
        setMoneyTotal: _engine.setMoneyTotal,
        chest: _chestById,
        reach: _reachesChest,
      ),
      op,
    );
    // Baús vivem nos mapas: grava o mapa (e já retransmite).
    if (r.ok && !r.duplicate && r.touched.contains('chest')) {
      _table.save(); // tira do mapa a pilha no chão que ficou vazia
      broadcast = false;
    }
    final stash = stashOf(_campaign);
    if (!r.ok) {
      final res = Map<String, dynamic>.from((stash['results'] as Map?) ?? const {});
      res['${op['opId']}'] = r.error;
      while (res.length > 50) {
        res.remove(res.keys.first);
      }
      stash['results'] = res;
    }
    if (broadcast && (r.ok && !r.duplicate || !r.ok)) _changed();
    return r.ok ? null : r.error;
  }

  Future<String?> _submitStashOp(Map<String, dynamic> op) async {
    if (widget.isDm) return _applyStashOp(op);
    final client = _client;
    if (client == null) return 'stash.err.offline';
    final id = '${op['opId']}';
    final wait = _stashWaits[id] = Completer<String?>();
    client.send({'stashOps': [op]});
    try {
      return await wait.future.timeout(const Duration(seconds: 10), onTimeout: () => 'stash.err.timeout');
    } finally {
      _stashWaits.remove(id);
    }
  }

  /// Jogador: o estado novo do mestre diz se a operação entrou ou não.
  void _resolveStashWaits() {
    if (_stashWaits.isEmpty) return;
    final stash = (_campaign['stash'] as Map?) ?? const {};
    final ops = (stash['ops'] as Map?) ?? const {};
    final results = (stash['results'] as Map?) ?? const {};
    for (final e in _stashWaits.entries.toList()) {
      if (e.value.isCompleted) continue;
      if (ops.containsKey(e.key)) {
        e.value.complete(null);
      } else if (results.containsKey(e.key)) {
        e.value.complete('${results[e.key]}');
      }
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
            .map((m) => _readCharacter(Map<String, dynamic>.from(m))));
      _mode = TableMode.values.firstWhere((m) => m.name == _campaign['tableMode'], orElse: () => TableMode.exploration);
    });
    // Anotações do jogador que ainda não voltaram do mestre ficam na tela.
    final pending = _myNotesPending;
    if (pending != null) {
      if (jsonEncode(_myNotes) == jsonEncode(pending)) {
        _myNotesPending = null;
      } else {
        _myNotes
          ..clear()
          ..addAll(pending);
      }
    }
    _table.reload(_campaign);
    _checkGifts();
    _checkAppearance();
    _resolveStashWaits();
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

    // Imagens das formas alternativas, como as do token.
    void mapFormImages(Character c, Character? old) {
      for (final k in c.formImages.keys.toList()) {
        final v = mapImage(c.formImages[k], old?.formImages[k]);
        if (v == null) {
          c.formImages.remove(k);
        } else {
          c.formImages[k] = v;
        }
      }
    }
    final req = msg['requestSheet'];
    if (req is Map) unawaited(_askSheetRequest(player, Map<String, dynamic>.from(req), mapImage));
    if (msg['waiting'] == true && !_characters.any((c) => c.owner == player)) {
      setState(() => _waitingPlayers.add(player));
    }
    // Anotações do jogador: só as dele.
    final notes = msg['notebook'];
    if (notes is List) {
      NotebookPanel.mapIn(_notebook, 'players')[player] = [for (final n in notes) if (n is Map) Map<String, dynamic>.from(n)];
      touched = true;
    }
    final restReq = msg['restRequest'];
    if (restReq is bool) {
      _updateRest(player: player, on: restReq);
      touched = true;
    }
    final newChar = msg['newCharacter'];
    if (newChar is Map) {
      final c = _readCharacter(Map<String, dynamic>.from(newChar));
      if (!_characters.any((x) => x.id == c.id) && !_characters.any((x) => x.owner == player)) {
        c.owner = player;
        c.tokenImage = mapImage(c.tokenImage);
        c.portraitImage = mapImage(c.portraitImage);
        mapFormImages(c, null);
        _characters.add(c);
        _waitingPlayers.remove(player);
        touched = true;
      }
    }
    for (final raw in ((msg['characters'] as List?) ?? const []).whereType<Map>()) {
      final incoming = _readCharacter(Map<String, dynamic>.from(raw));
      final i = _characters.indexWhere((c) => c.id == incoming.id);
      if (i < 0 || _characters[i].owner != player) continue;
      incoming.owner = player; // o jogador não pode passar a ficha para outro
      // Cópia antiga do cliente não desfaz transferência confirmada.
      mergeIncomingInventory(_characters[i], incoming);
      incoming.tokenImage = mapImage(incoming.tokenImage, _characters[i].tokenImage);
      incoming.portraitImage = mapImage(incoming.portraitImage, _characters[i].portraitImage);
      mapFormImages(incoming, _characters[i]);
      _applyEffectDecisions(incoming);
      // Mestre voltou o nível: a cópia antiga do jogador não desfaz.
      if (resetCount(incoming) < resetCount(_characters[i])) copyBuild(_characters[i], incoming);
      final rested = _restedAt[incoming.id];
      if (rested != null && DateTime.now().difference(rested).inSeconds < 6) {
        final cur = _characters[i];
        incoming.slotsUsed
          ..clear()
          ..addAll(cur.slotsUsed);
        incoming.inventory
          ..removeWhere(isSupplies)
          ..addAll(cur.inventory.where(isSupplies));
      }
      // Mudança recente do mestre pelo anel ainda não chegou ao jogador:
      // a cópia dele não desfaz PV, condições, bônus do mestre e movimento.
      if (_table.dmOwns(incoming.id)) {
        final cur = _characters[i];
        incoming.hp = cur.hp;
        incoming.conditions
          ..clear()
          ..addAll(cur.conditions);
        incoming.activeEffects
          ..removeWhere((x) => x['gm'] == true)
          ..addAll(cur.activeEffects.where((x) => x['gm'] == true));
        final move = cur.actionsUsed['moveLeft'];
        if (move != null) incoming.actionsUsed['moveLeft'] = move;
      }
      // Regras de casa: membros, PV da armadura e cicatrizes são do mestre.
      // Cura feita pelo jogador (poção, magia) cura membros e cicatrizes.
      {
        final cur = _characters[i];
        final healed = incoming.hp - cur.hp;
        incoming.house
          ..clear()
          ..addAll(cur.house);
        if (healed > 0 && (_house.limbs || _house.scars)) _houseLog(incoming, houseHeal(_engine, incoming, healed, alreadyHealed: true));
      }
      final rev = _revealedAt[incoming.id];
      if (rev != null && DateTime.now().difference(rev).inSeconds < 10) incoming.tags.remove('hiding');
      _characters[i] = incoming;
      _syncFormToken(incoming);
      touched = true;
      for (final fx in incoming.activeEffects.where((x) => x['pending'] == true && !_effectDecisions.containsKey(x['id']))) {
        _askEffect(player, incoming, fx);
      }
    }
    for (final raw in ((msg['stashOps'] as List?) ?? const []).whereType<Map>()) {
      // O jogador só fala por si mesmo.
      _applyStashOp({...Map<String, dynamic>.from(raw), 'by': player}, broadcast: false);
      touched = true;
    }
    for (final raw in ((msg['tokens'] as List?) ?? const []).whereType<Map>()) {
      final map = _table.maps.where((m) => m.id == raw['mapId']).firstOrNull;
      final token = map?.tokens.where((t) => t.id == raw['id']).firstOrNull;
      // Invocação: quem move é o dono de quem invocou.
      final owner = _characters.where((c) => c.id == (token?.characterId ?? token?.creature?['summoner'])).firstOrNull?.owner;
      if (map == null || token == null || owner != player) continue;
      final x = (raw['x'] as num).toInt(), y = (raw['y'] as num).toInt();
      final ghost = token.translucent || _characters.any((c) => c.id == token.characterId && c.tags.contains('translucent'));
      // Mapa sem grid: posição livre dentro da casa (no máximo meia casa).
      const half = TableMap.cell / 2;
      final ox = map.gridless ? ((raw['ox'] as num?)?.toDouble() ?? 0).clamp(-half, half) : 0.0;
      final oy = map.gridless ? ((raw['oy'] as num?)?.toDouble() ?? 0).clamp(-half, half) : 0.0;
      if (token.x == x && token.y == y) {
        if (token.ox != ox || token.oy != oy) {
          token
            ..ox = ox
            ..oy = oy;
          touched = true;
        }
        continue;
      }
      if (map.canEnter(x, y, translucent: ghost, size: token.sizeCategory, fly: fliesNow(token, _characters.where((c) => c.id == token.characterId).firstOrNull))) {
        final e = (raw['elev'] as num?)?.toInt();
        token
          ..x = x
          ..y = y
          ..ox = ox
          ..oy = oy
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
      if (a['soloRest'] is String) {
        final c = _characters.where((x) => x.id == a['soloRest'] && x.owner == player).firstOrNull;
        if (c != null) _soloRest(c);
      }
      if (a['shortRest'] is String) {
        final c = _characters.where((x) => x.id == a['shortRest'] && x.owner == player).firstOrNull;
        if (c != null) _shortRest(c);
        continue;
      }
      if (a['drop'] is Map) {
        _placeDrop(Map<String, dynamic>.from(a['drop'] as Map), by: player);
        continue;
      }
      if (a['summon'] is Map) {
        _placeSummon(a['summon'] as Map, by: player);
        continue;
      }
      if (a['dismissSummon'] is String) {
        _dismissSummon(a['dismissSummon'] as String, by: player);
        continue;
      }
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
      if (a['ammoFx'] is Map) {
        _ammoFx(a['ammoFx'] as Map);
        continue;
      }
      if (a['bookAmmo'] is Map) {
        _bookAmmoFx(a['bookAmmo'] as Map);
        continue;
      }
      if (a['provoke'] is Map) {
        final pv = a['provoke'] as Map;
        final mover = _table.map.tokens.where((t) => t.id == pv['mover']).firstOrNull;
        final reactor = _table.map.tokens.where((t) => t.id == pv['reactor']).firstOrNull;
        if (mover != null && reactor != null && _canReact(reactor)) unawaited(_askCreatureReaction(reactor, mover));
        continue;
      }
      if (a['reactEvent'] is Map) {
        _reactionEventReceived(a['reactEvent'] as Map, player);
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
      if (dmg > 0) _hurt(cb, dmg, by: a['by'] as String?, source: a['source'] as String?, crit: a['crit'] == true);
      if (heal > 0) _mend(cb, heal);
      if (a['condition'] is String) cb.addCondition(a['condition'] as String, ((a['value'] as num?) ?? 1).toInt());
      touched = true;
    }
    final log = ((msg['log'] as List?) ?? const []).whereType<Map>().toList();
    for (final e in log.reversed) {
      _addLogEntry({...Map<String, dynamic>.from(e), 'player': player});
    }
    if (touched || log.isNotEmpty) _table.save(); // grava e retransmite
  }

  void _broadcastSoon() {
    final host = _host;
    if (host == null || !host.running) return;
    // Envio primário (José, 30/12): sai na hora; só junta o que acontece no
    // mesmo instante. A verificação de 1 s fica no HostSession.
    if (_broadcastTimer?.isActive ?? false) return;
    _broadcastTimer = Timer(netSendDelay, () {
      if (mounted && host.running) host.broadcastState(_campaign);
    });
  }

  /// Jogador: imagens novas das fichas (escolhidas neste computador) vão
  /// junto, uma vez; as que vieram do mestre não voltam.
  Map<String, String> _uploadsFor(Iterable<Character> chars) {
    final client = _client;
    final uploads = <String, String>{};
    for (final c in chars) {
      for (final path in [c.tokenImage, c.portraitImage, ...c.formImages.values]) {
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
    final client = _client;
    if (client == null) return j;
    for (final k in const ['tokenImage', 'portraitImage']) {
      final v = j[k];
      if (v is String) {
        j[k] = client.remoteOf(v) ?? v;
      } else if (v == null) {
        j[k] = client.remoteImage(id, k);
      }
    }
    if (j['formImages'] case final Map forms) {
      j['formImages'] = {for (final e in forms.entries) e.key: client.remoteOf('${e.value}') ?? e.value};
    }
    return j;
  }

  Timer? _sheetsTimer;

  /// Guarda as fichas do jogador no cache (para pedir de novo depois).
  void _rememberSheetsSoon(List<Map<String, dynamic>> sheets) {
    final client = _client;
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
        content: Text(s.t('player.requestText', {'player': _nameOf(player), 'name': name})),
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
      final c = _readCharacter(json)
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
    final list = [...await ClientCache.sheets()]; // cópia: a do cache não aceita ordenar
    if (!mounted) return;
    final current = _client?.cacheKey;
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
    _client?.send({
      'requestSheet': _withRemoteImages(json, '${json['id']}'),
      'uploads': _uploadsFor([ch]),
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('player.requestSent'))));
  }

  /// Jogador: quem está na sala, com o ping.
  Future<void> _showRoster() {
    final client = _client!;
    final s = context.strings;
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true,
        title: Text(s.t('net.roster')),
        content: SizedBox(
          width: 380,
          child: ValueListenableBuilder<List<Map<String, dynamic>>>(
            valueListenable: client.roster,
            builder: (context, roster, _) {
              bool isMe(Map r) => (r['id'] ?? r['name']) == (r['id'] == null ? client.name : client.id);
              final me = roster.where(isMe).firstOrNull;
              return RosterList(entries: [
                (id: 'DM', name: s.t('net.dm'), ping: (me?['ping'] as num?)?.toInt(), dm: true),
                for (final r in roster)
                  (
                    id: '${r['id'] ?? r['name']}',
                    name: isMe(r) ? s.t('net.you', {'name': '${r['name']}'}) : '${r['name']}',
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
    // Conectados primeiro; depois quem já entrou e está offline.
    final online = _host?.players.value ?? const <String>[];
    final players = [
      ...online,
      for (final id in PlayerDirectory.of(_campaign).keys) if (!online.contains(id)) id,
    ];
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('sheet.giveToTitle', {'name': c.name})),
        children: [
          if (players.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(s.t('sheet.noPlayers'))),
          for (final pl in players)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, pl),
              child: ListTile(
                dense: true,
                leading: PlayerAvatar(avatar: PlayerDirectory.avatarOf(_campaign, pl), name: _nameOf(pl), color: PlayerDirectory.colorOf(_campaign, pl)),
                title: PlayerNameText(pl, style: const TextStyle(fontSize: 14)),
                selected: c.owner == pl,
              ),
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
    final client = _client;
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
            if (ids.contains(t.characterId) || ids.contains(t.creature?['summoner']))
              {'mapId': m.id, 'id': t.id, 'x': t.x, 'y': t.y, 'elev': ?t.elev, if (t.ox != 0) 'ox': t.ox, if (t.oy != 0) 'oy': t.oy},
      ],
      'log': List.of(_pendingLog),
      if (_myNotesDirty) 'notebook': _myNotes,
      if (_pendingRest != null) 'restRequest': _pendingRest,
      if (_pendingCombat.isNotEmpty) 'combat': List.of(_pendingCombat),
      if (_table.doorRequests.isNotEmpty) 'doors': List.of(_table.doorRequests),
    });
    _table.doorRequests.clear();
    _pendingLog.clear();
    _pendingCombat.clear();
    _myNotesDirty = false;
    _pendingRest = null;
  }

  @override
  void deactivate() {
    // Saindo do VTT: a música da mesa para na hora.
    _engine3.stop();
    super.deactivate();
  }

  @override
  void dispose() {
    _sessionLog.dispose();
    AppExitGuard.context = null;
    AppExitGuard.beforeExit = null;
    PlayerNames.clear();
    _client?.roster.removeListener(_publishOnline);
    if (identical(SharedInventory.current, _shared)) SharedInventory.current = null;
    if (_portraitPanel) _settingsRef?.applyRotation();
    _autosave.stop();
    _broadcastTimer?.cancel();
    // Antes ficava em _broadcastSoon: a cada envio do mestre com a sala
    // aberta o motor era descartado e só o mestre ficava sem música.
    _engine3.dispose();
    _clientSub?.cancel();
    _directTimer?.cancel();
    _client?.close();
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
      // Forma de batalha mudou pela ficha: o token acompanha o tamanho.
      for (final c in _characters) {
        _syncFormToken(c);
      }
      _campaign['assetPaths'] = [
        ..._world.assetPaths,
        // Imagem de NPC mostrada aos jogadores ("Aparência de X").
        if ((_campaign['appearance'] as Map?)?['image'] case final String img) img,
        for (final t in _tracks) if (t['kind'] == 'file') '${t['source']}',
        for (final d in _documents) if (d['path'] != null) '${d['path']}',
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
    final e = {
      ...entry,
      'at': DateTime.now().toIso8601String(),
      'player': _isDm ? 'DM' : widget.playerName,
      if (_isDm && _hiddenRolls && entry['public'] != true) 'hidden': true,
    }..remove('public');
    setState(() => _addLogEntry(e));
    if (widget.isDm) {
      _broadcastSoon();
    } else if (_client != null) {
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
        builder: (ctx, setD) => AlertDialog(scrollable: true,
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
      if (chosen.isNotEmpty) line = line.withSituational(chosen);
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
      style: DiceStyle.of(st),
      critical: natural == 20,
      fumble: natural == 1,
    );
  }

  /// Ataque com arma: rola acerto e dano juntos e registra os efeitos ao acertar para o mestre aplicar no alvo.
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
    final dmgExpr = atk.damage;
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
    // Desfazer não devolve itens transferidos nem mexe no baú.
    _sync();
    protectTransfersOnRestore(state, _campaign);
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
        title: Text(s.t('feat.askTitle', {'player': _nameOf(player), 'name': '${fx['name']}'})),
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
    _lastAttackTarget = null;
    _attackWithTarget(c, atk, label, () {
      c.actionsUsed
        ..clear()
        ..addAll(before);
      _changed();
    }, () {
      consume();
      // O item cai numa casa perto do alvo (de preferência livre); arma que
      // volta ao inventário não cai.
      final t = _lastAttackTarget;
      if (t != null && (atk.item['custom'] as Map?)?['returning'] != true) {
        _dropOnMap(c, _groundCopy(atk.item, 1), x: t.x, y: t.y, preferFree: true);
      }
      _changed();
    });
  }

  /// Último alvo escolhido na mira (para onde cai o item arremessado).
  MapToken? _lastAttackTarget;

  /// Cópia de uma unidade (ou [qty]) do item para largar no chão.
  Map<String, dynamic> _groundCopy(Map<String, dynamic> item, int qty) {
    final copy = jsonDecode(jsonEncode(item)) as Map<String, dynamic>;
    copy
      ..['id'] = Character.newId()
      ..['qty'] = qty
      ..remove('containerId')
      ..remove('gift')
      ..remove('cell');
    return copy;
  }

  /// Descartar da ficha: com o token no mapa, o item cai na casa dele.
  /// False = sem token (o item só some, como antes).
  bool _dropFromSheet(Character c, Map<String, dynamic> item) {
    final tok = _tokenOf(c);
    if (tok == null || item['key'] == true) return false;
    _dropOnMap(c, _groundCopy(item, (item['qty'] as num?)?.toInt() ?? 1), x: tok.x, y: tok.y);
    return true;
  }

  /// Larga [item] no mapa ativo: o mestre põe direto; o jogador pede ao
  /// mestre (a ficha dele já perdeu o item e vai junto na mesma mensagem).
  void _dropOnMap(Character c, Map<String, dynamic> item, {required int x, required int y, bool preferFree = false}) {
    final op = {'map': _table.map.id, 'x': x, 'y': y, 'item': item, 'free': preferFree, 'char': c.id};
    if (_isDm) {
      _placeDrop(op, by: 'DM');
    } else {
      _pendingCombat.add({'drop': op});
      _sendToHost();
    }
  }

  /// Mestre: aplica um item largado (dele ou de um jogador). Falha segura:
  /// mapa sumido, casa fora do mapa ou item malformado = nada acontece.
  void _placeDrop(Map<String, dynamic> op, {required String by}) {
    final map = _table.maps.where((m) => m.id == op['map']).firstOrNull;
    final item = op['item'];
    if (map == null || item is! Map || '${item['name'] ?? ''}'.isEmpty) return;
    if (by != 'DM' && !_characters.any((c) => c.id == op['char'] && c.owner == by)) return;
    final clean = Map<String, dynamic>.from(item);
    clean['qty'] = ((clean['qty'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final x = (op['x'] as num?)?.toInt() ?? -1, y = (op['y'] as num?)?.toInt() ?? -1;
    if (map.dropItem(x, y, clean, preferFree: op['free'] == true) == null) return;
    _table.save();
    _changed();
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

  // ---------------------------------------------------------------- Salto e queda

  static String _lv(int v) => v > 0 ? '+$v' : '$v';

  /// Saltar pela hotbar: a mesa acende onde o token pode cair e o arco.
  /// False sem token no mapa ativo (aí vale o deslocamento do Saltar).
  bool _startJump(MapToken? tok, String label, int reach, int height, VoidCallback refund) {
    if (tok == null || !_table.map.tokens.contains(tok)) return false;
    _table.startTargeting(TargetRequest(
      actorTokenId: tok.id,
      label: label,
      rangeSquares: reach,
      onConfirm: (_) {},
      onCancel: refund,
      jump: JumpSpec(
        reach: reach,
        height: height,
        onLand: (l) {
          _log({'label': tok.name, 'expr': context.tr('jump.landed', {'from': _lv(l.from), 'to': _lv(l.level)}), 'total': '↷', 'detail': ''});
          if (l.damage > 0) _applyFall(tok, l.fall);
          _table.save();
          _changed();
        },
      ),
    ));
    return true;
  }

  /// Dano de queda (metade da queda em pés) e Caído, com texto e registro.
  void _applyFall(MapToken t, int levels) {
    final cb = _combatantOf(t);
    final full = fallDamage(levels);
    if (cb == null || full <= 0) return;
    // Asas (sem dano) e Cair de Pé (metade, sem ficar Caído).
    final ch = _charOfTok(t);
    final factor = ch == null ? 1.0 : _engine.fallDamageFactor(ch);
    final dmg = (full * factor).floor();
    if (dmg > 0) _applyToTarget(t, cb, damage: dmg, condition: factor < 1 ? null : 'prone');
    _log({
      'label': t.name,
      'expr': context.tr('jump.fall', {'n': '$levels'}),
      'total': '$dmg',
      'detail': context.tr(factor == 0 ? 'jump.fallNone' : factor < 1 ? 'jump.fallHalf' : 'jump.fallDetail'),
    });
  }

  /// Trapaça do mestre derrubou um token 4+ níveis: pergunta (ou não, se
  /// desligado nas configurações; aí o dano fica manual).
  Future<void> _onCheatFall(MapToken t, int levels) async {
    final st = AppSettingsScope.of(context);
    if (!st.askFall || fallDamage(levels) <= 0) return;
    final s = context.strings;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('fall.askTitle')),
        content: Text(s.t('fall.askBody', {'name': t.name, 'n': '$levels', 'd': '${fallDamage(levels)}'})),
        actions: [
          TextButton(key: const ValueKey('fall-never'), onPressed: () => Navigator.pop(ctx, 'never'), child: Text(s.t('fall.never'))),
          TextButton(key: const ValueKey('fall-skip'), onPressed: () => Navigator.pop(ctx, 'skip'), child: Text(s.t('fall.skip'))),
          FilledButton(key: const ValueKey('fall-apply'), onPressed: () => Navigator.pop(ctx, 'apply'), child: Text(s.t('fall.apply'))),
        ],
      ),
    );
    if (!mounted) return;
    if (r == 'never') st.askFall = false;
    if (r == 'apply') {
      _applyFall(t, levels);
      _table.save();
      _changed();
    }
  }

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

  /// CA a mais do alvo contra um tiro: só pegando cobertura (+2 parcial,
  /// +4 completa).
  int _coverAc(MapToken a, MapToken t) {
    final m = _table.map;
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
    if (t.creature != null) return CreatureCombatant(t.id, t.creature!);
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

  void _applyToTarget(MapToken t, Combatant cb,
      {int damage = 0, int heal = 0, String? condition, String? by, String? source, bool crit = false}) {
    if (damage > 0) _lastDealt = damage;
    if (_isDm) {
      if (damage > 0) _hurt(cb, damage, by: by, source: source, crit: crit);
      if (heal > 0) _mend(cb, heal);
      if (condition != null) cb.addCondition(condition);
      _table.save();
      _changed();
    } else {
      _pendingCombat.add({
        'tokenId': t.id,
        if (damage > 0) 'damage': damage,
        if (heal > 0) 'heal': heal,
        'condition': ?condition,
        'by': ?by,
        'source': ?source,
        if (crit) 'crit': true,
      });
    }
  }

  // ------------------------------------------------------- Regras de casa

  HouseRules get _house => HouseRules.of(_campaign);

  /// Trapaças: lado do ataque (personagem jogável contra criatura e vice-versa).
  CheatSide _cheatVs(bool attackerIsPc, Combatant target) {
    if (!_house.cheats) return CheatSide.none;
    final pcT = target is CharacterCombatant;
    if (attackerIsPc && !pcT) return CheatSide.pcAttacks;
    if (!attackerIsPc && pcT) return CheatSide.pcDefends;
    return CheatSide.none;
  }

  /// Mestre: dano com as regras de casa (armadura, membros, cicatrizes).
  void _hurt(Combatant cb, int damage, {String? by, String? source, bool crit = false}) {
    final h = _house;
    final hpBefore = cb.hp;
    if (cb is CharacterCombatant && (h.limbs || h.armorHp || h.scars)) {
      _houseLog(cb.character, houseDamage(_engine, cb.character, damage, by: by, source: source, critical: crit));
      _table.touchByDm(cb.character.id);
    } else {
      cb.takeDamage(damage);
    }
    // Habilidades da criatura que reagem ao dano (reação, cargas, 0 PV).
    if (cb is CreatureCombatant) _logicDamaged(cb, damage, by);
    // Forma de batalha acaba ao cair a 0 PV.
    if (cb is CharacterCombatant && cb.hp <= 0 && cb.character.form?['kind'] == 'transform') {
      endForm(cb.character);
      _syncFormToken(cb.character);
      _log({'label': cb.name, 'expr': context.tr('form.ended'), 'total': '🐾', 'detail': ''});
    }
    // Reações "você cairia a 0 PV".
    if (hpBefore > 0 && cb.hp <= 0) {
      final tok = cb is CreatureCombatant
          ? _table.map.tokens.where((t) => t.id == cb.tokenId).firstOrNull
          : (cb is CharacterCombatant ? _tokenOf(cb.character) : null);
      if (tok != null) _reactionEvents({'zeroHp'}, tok, only: [tok]);
    }
  }

  void _mend(Combatant cb, int heal) {
    final h = _house;
    if (cb is CharacterCombatant && (h.limbs || h.scars)) {
      _houseLog(cb.character, houseHeal(_engine, cb.character, heal));
      _table.touchByDm(cb.character.id);
    } else {
      cb.heal(heal);
    }
  }

  /// O que as regras de casa fizeram vira uma linha no histórico.
  void _houseLog(Character c, List<HouseEvent> events) {
    final shown = events.where((e) => e.key != 'house.ev.limbHit' || _house.limbs).toList();
    if (shown.isEmpty || !mounted) return;
    final s = context.strings;
    String arg(String k, String v) => switch (k) {
          'limb' => s.t('house.limb.$v'),
          'style' => s.t('house.scar.$v'),
          _ => v,
        };
    _log({
      'label': c.name,
      'expr': s.t('side.house'),
      'total': '🏠',
      'detail': [for (final e in shown) s.t(e.key, {for (final a in e.args.entries) a.key: arg(a.key, a.value)})].join(' · '),
      'public': true,
    });
  }

  /// Mestre soltou um valor de dado num token: dano ou cura direto, com
  /// texto flutuante e registro no histórico.
  void _applyDroppedValue(MapToken t, int damage, int heal, {String? type}) {
    final cb = _combatantOf(t);
    if (cb == null) return;
    final rolled = damage;
    // Tipo escolhido: fraqueza, resistência e imunidade do alvo contam.
    if (damage > 0 && type != null) damage = cb.adjustDamage(damage, type);
    _applyToTarget(t, cb, damage: damage, heal: heal);
    final s = context.strings;
    if (rolled > 0 && damage == 0) _float(t, s.t('dmgw.immune'), HubColors.gold);
    if (damage > 0) _float(t, '-$damage', HubColors.ember);
    if (heal > 0) _float(t, '+$heal', const Color(0xFF6FE38A));
    _log({
      'label': t.name,
      'expr': rolled > 0 ? '${s.t('dice.damage')} · ${type == null ? s.t('dmgw.generic') : _damageName(type)}' : s.t('dice.heal'),
      'total': rolled > 0 ? damage : heal,
      'detail': rolled != damage ? '${s.t('dice.dropped')} ($rolled → $damage)' : s.t('dice.dropped'),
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

  String _damageName(String? type) => damageLabel(context.strings, _engine.system.raw['damageTypes'] as Map?, type);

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
      builder: (ctx) => AlertDialog(scrollable: true,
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
      // A cor do alerta é a cor favorita do perfil (régua e nome nas rolagens).
      unawaited(UserProfile.instance.update(color: settings.pingColor));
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
    // Bônus de deslocamento das habilidades (em casas, até expirar).
    return (feet ?? 30) ~/ 5 + creatureGmBonus(t.creature ?? const {}, 'speed');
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
        final ab = Ability.fromFeature(f, name, '${originalText(f['name'])}. ${originalText(f['description'])}');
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

  Map? _meleeStrikeOf(MapToken t) => creatureStrikes(t.creature ?? const {}, unarmedName: context.strings.t('bar.unarmed'))
      .where((st) => st['kind'] != 'ranged')
      .firstOrNull;

  /// [r] pode fazer um ataque de oportunidade agora (tem a reação do turno
  /// e, no PF2e/SF2e, a habilidade que permite).
  bool _canReact(MapToken r) {
    final c = _charOfTok(r);
    if (c != null) {
      if ((c.actionsUsed['reaction'] ?? 0) >= _reactionsPerTurn) return false;
      // Reação configurada na hotbar como "nunca usar".
      if (reactionMode(c.hotbarState, opportunityKey) == 'off') return false;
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
    if (reactionMode(cr['hotbarState'] as Map?, opportunityKey) == 'off') return false;
    if ((((cr['actionsUsed'] as Map?)?['reaction'] as num?) ?? 0) >= _reactionsPerTurn) return false;
    return _reactiveWords.hasMatch('${cr['abilities'] ?? ''}');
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
    // Outras reações com gatilho "sai do seu alcance" (não o golpe).
    _reactionEvents({'leaveReach'}, mover, only: reactors);
  }

  /// Jogador: pedidos de reação do mestre para as fichas deste aparelho.
  void _checkReactionPrompts() {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final x in ((_campaign['reactions'] as List?) ?? const []).whereType<Map>()) {
      final id = '${x['id']}';
      if (x['owner'] != widget.playerName || _seenReactions.contains(id)) continue;
      _seenReactions.add(id);
      if (now - ((x['at'] as num?) ?? 0) > 15000) continue;
      if (x['event'] != null) {
        _reactionOfferReceived(x);
        continue;
      }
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
    // "Sempre usar" na hotbar: ataca sem perguntar.
    final auto = reactionMode(c.hotbarState, opportunityKey) == 'auto';
    if (!auto && !await _askReaction(c.name, mover.name) || !mounted || !_canReact(r)) return;
    final s = context.strings;
    var w = c.item(c.equipped['mainHand']);
    if (w == null || w['kind'] != 'weapon' || _engine.weaponBase(w['baseId']) == null) {
      final unarmed = _engine.fistBase;
      w = {'kind': 'weapon', 'baseId': unarmed['id'], 'name': s.pick(unarmed['name'])};
    }
    c.actionsUsed['reaction'] = (c.actionsUsed['reaction'] ?? 0) + 1;
    _resolveAttack(c, r, _engine.attack(c, w), '${s.t('react.opportunity')} · ${w['name']}', mover);
    _changed();
  }

  /// Mestre: a criatura [r] pode atacar [mover] que saiu do alcance dela.
  Future<void> _askCreatureReaction(MapToken r, MapToken mover) async {
    final auto = reactionMode(r.creature?['hotbarState'] as Map?, opportunityKey) == 'auto';
    if (!auto && !await _askReaction(r.name, mover.name) || !mounted) return;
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
      // Ação criada pelo mestre traz o alcance em metros.
      rangeSquares: ranged ? (st['range'] is num ? max(1, ((st['range'] as num) / 1.5).round()) : 12) : creatureMeleeReach(tok, st),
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
        _stealthActed(tok);
        _resolveCreatureStrike(tok, st, bonus, label, targets.first);
      },
    ));
  }

  /// Rola o golpe da criatura [tok] contra [t] e aplica (alvo já escolhido).
  void _resolveCreatureStrike(MapToken tok, Map st, int bonus, String label, MapToken t) {
        final s = context.strings;
        // Bônus do mestre para o próximo teste (anel do token).
        if (tok.creature != null) bonus += creatureGmBonus(tok.creature!, 'roll', consume: true);
        // Habilidades passivas (matilha, sempre ativa, cargas completas).
        final ranged = st['kind'] == 'ranged';
        final (logicAtk, logicExtra, logicNames) = _logicStrikeBonus(tok, t, melee: !ranged);
        bonus += logicAtk;
        final raw = '${st['damage'] ?? ''}';
        final m = RegExp(r'(\d+(?:d\d+)?(?:\s*[+-]\s*\d+)?)\s*([a-zA-Z]+)?').firstMatch(raw);
        final dice = (m?[1] ?? '0').replaceAll(' ', '');
        final type = m?[2]?.toLowerCase();
        final cb = _combatantOf(t);
        if (cb == null) return;
        final cover = ranged ? _coverAc(tok, t) : 0;
        final res = CombatResolver(roller: _roller).attack(cb,
            bonus: bonus,
            damage: dice,
            damageType: type,
            apply: false,
            rollMode: ranged ? _heightMode(tok, t, 0) : 0,
            acBonus: cover,
            cheat: _cheatVs(false, cb),
            mask: _house.flag('cheats', 'mask'));
        tok.creature?.remove('takingCover');
        // Dano extra das passivas: (normal) × 2 no crítico + partes só de
        // crítico; precisão some contra quem é imune; limite por turno gasto.
        var extra = 0;
        if (res.hit) {
          final immune = _immunitiesOf(cb);
          for (final e in logicExtra) {
            if (!damagePartApplies(e, crit: res.critical, immunities: immune)) continue;
            final et = '${e['type'] ?? ''}';
            final double2 = res.critical && e['critical'] != 'only' && e['critical'] != 'none';
            final v = _roller.roll('${e['dice'] ?? '0'}').total * (double2 ? 2 : 1);
            extra += cb.adjustDamage(v, et.isEmpty ? type : et);
            final lk = e['_limit'];
            if (lk is String && tok.creature != null) {
              final src = Bestiary.abilitiesWithActions(widget.system.id, tok.creature!).where((a) => abilityId(a) == lk).firstOrNull;
              if (src?['logic'] is Map) recordLimitUse(tok.creature!, lk, src!['logic'] as Map, turnKey: _turnKey, targetId: t.id);
            }
          }
        }
        final total = res.damage + extra;
        if (total > 0) _applyToTarget(t, cb, damage: total, by: tok.name, source: '${st['name'] ?? ''}', crit: res.critical);
        _floatAttack(t, res.degree, total, type);
        _reactAfterHit(tok, t, attack: res.degree, damage: total);
        final after = _logicAfterStrike(tok, t, cb, hit: res.hit, crit: res.critical, source: '${st['name'] ?? ''}', melee: !ranged);
        final nat = res.roll.groups.isNotEmpty && res.roll.groups.first.kept.isNotEmpty ? res.roll.groups.first.kept.first : 0;
        _log({
          'label': '$label → ${cb.name}',
          'expr': '1d20${bonus >= 0 ? '+$bonus' : '$bonus'} vs ${_acText(s, cb, cover)} · ${_degreeText(res.degree)}',
          'total': res.total,
          'detail': [
            res.roll.breakdown,
            if (logicNames.isNotEmpty) '${s.t('logic.passives')}: ${logicNames.join(', ')}',
            ...after,
          ].join('\n'),
          'crit': nat == 20 ? 'nat20' : (nat == 1 ? 'nat1' : null),
          if (res.hit) 'damage': total,
          if (res.hit && res.damageRoll != null)
            'damageDetail': '$dice = ${res.damageRoll!.breakdown}${res.critical ? ' ×2' : ''} ${_damageName(type)}${extra > 0 ? ' + $extra' : ''}',
          if (res.hit && st['onHit'] is List && (st['onHit'] as List).isNotEmpty) 'onHit': st['onHit'],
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
        _lastAttackTarget = targets.first;
        _stealthActed(tok);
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
        final res = CombatResolver(roller: _roller).attack(cb,
            bonus: bonus,
            damage: atk.damage,
            damageType: atk.damageType,
            apply: false,
            rollMode: ranged ? _heightMode(tok, t, mode) : mode,
            acBonus: cover,
            cheat: _cheatVs(true, cb),
            critNat: _house.n('cheats', 'critNat').toInt());
        c.tags.remove('taking_cover');
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage, by: c.name, source: label, crit: res.critical);
        _floatAttack(t, res.degree, res.damage, atk.damageType);
        // Munição elemental: efeito em volta do alvo (o mestre aplica).
        if (res.hit && atk.item['ammoFx'] is String) _requestAmmoFx(atk.item['ammoFx'] as String, tok, t, c.name);
        if (res.hit && atk.item['ammoBook'] is String) _requestBookAmmo(atk, tok, t, c.name, crit: res.critical);
        _reactAfterHit(tok, t, attack: res.degree, damage: res.damage);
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

  /// Atacar ou conjurar com ocultação frágil encerra a fonte. Ficha: pedido
  /// com id para a mesa do mestre (vale uma vez, mesmo se reenviado);
  /// criatura (mestre): encerra na hora.
  void _stealthActed(MapToken tok) {
    if (tok.stealth == null || !StealthConfig.fromJson(tok.stealth).breakOnAttack) return;
    final ch = _characters.where((c) => c.id == tok.characterId).firstOrNull;
    if (ch != null) {
      if (!ch.tags.any((x) => x.startsWith('stealthBreak:'))) {
        ch.tags.add('stealthBreak:${DateTime.now().microsecondsSinceEpoch}');
        _changed();
      }
      return;
    }
    if (!_isDm) return;
    tok.stealth = null;
    final conds = tok.creature?['conditions'];
    if (conds is Map && conds.containsKey('invisible')) tok.creature!['conditions'] = Map<String, dynamic>.from(conds)..remove('invisible');
    _log({'label': tok.name, 'expr': context.tr('stealth.broken'), 'total': '✨', 'detail': ''});
    _table.save();
  }

  /// Traços conhecidos do token para os alvos das magias (fichas de
  /// jogador contam como humanoides vivos).
  Set<String> _targetTraitsOf(MapToken t) => targetTraits(t.creature, isCharacter: t.characterId != null);

  /// Magia com alvo/área (dados de combate em SpellInfo). Devolve false
  /// quando a magia não tem alvo, e a hotbar só registra o lançamento.
  bool _castSpell(Character c, Map<String, dynamic> sp, int? slotLevel, [VoidCallback? refund]) {
    final s = context.strings;
    final info = SpellInfo(sp);
    final heals = info.healDice != null;
    final tok = _tokenOf(c);
    final sid = '${sp['id'] ?? ''}';
    // Disfarce, transformação e invocação: seletor no centro (José, 30/12).
    if (_formSpell(c, sp, slotLevel, refund)) return true;
    if (tok == null || (!info.needsTarget && !heals)) return false;
    final name = s.pick(sp['name']);
    // Escuridão mágica / névoa: a área fica no mapa pelos turnos da magia.
    final fx = areaFxSpells[sid];
    final fxRounds = spellRounds(sp['duration']);
    // Magia inata (ancestralidade/talento): Carisma, no mínimo treinado.
    final innate = sp['innate'] == true;
    final dc = innate ? _engine.innateSpellDc(c) : (_engine.spellDc(c) ?? 10);
    final atkBonus = innate ? _engine.innateSpellAttack(c) : (_engine.spellAttack(c) ?? 0);
    final resolver = CombatResolver(roller: _roller);
    final squares = (info.rangeFeet / 5).floor();
    final area = info.areaSquares;
    // Magia de toque (alcance de 1 casa) segue as regras do corpo a corpo.
    final touch = squares <= 1 && !info.hasArea;
    // Bônus de dano de talentos (ex.: Queime! em magias de fogo). Truque:
    // grau = metade do nível, arredondado para cima.
    final rank = (slotLevel == null || slotLevel == 0) ? (c.level + 1) ~/ 2 : slotLevel;
    final dmgBonus = info.damageDice == null ? 0 : _engine.damageModifier(c, on: 'spell', damageType: info.damageType, rank: rank);
    final damageDice = info.damageDice == null || dmgBonus == 0 ? info.damageDice : '${info.damageDice}+$dmgBonus';
    // Vários alvos (José, 31/12): quantos a magia aceita no grau lançado e
    // se o mesmo alvo pode ser escolhido de novo (fragmentos).
    final sys = _engine.system.id;
    final maxTargets = info.hasArea ? 1 : spellTargetCount(sys, sid, rank, actions: (sp['castActions'] as num?)?.toInt() ?? 1);
    final repeats = maxTargets > 1 && spellRepeatsTarget(sys, sid);

    /// Fragmentos no mesmo alvo: o dano de cada um é somado antes de
    /// resistências e fraquezas (e os bônus entram uma vez só).
    void resolveShards(MapToken t, int shards, List<String> lines) {
      final cb = _combatantOf(t);
      final dice = info.damageDice;
      if (cb == null || dice == null) return;
      _stealthActed(tok);
      _lastDealt = 0;
      final rolled = [for (var i = 0; i < shards; i++) _roller.roll(dice).total];
      final dmg = cb.adjustDamage((rolled.fold<int>(0, (a, b) => a + b) + dmgBonus).round(), info.damageType);
      _applyToTarget(t, cb, damage: dmg, by: c.name, source: name);
      _logicSoon(t, 'spellHit', tok);
      _reactAfterHit(tok, t, damage: dmg);
      if (dmg > 0) _float(t, '-$dmg', damageColor(info.damageType ?? ''));
      if (_lastDealt > 0) _notifyAttacked(t, c.name, surprise: c.tags.contains('hiding'), attackerId: tok.id);
      lines.add('${cb.name}: ${shards > 1 ? '${rolled.join(' + ')}${dmgBonus == 0 ? '' : ' + $dmgBonus'} = ' : ''}$dmg ${_damageName(info.damageType)}');
    }

    void resolveOne(MapToken t, List<String> lines) {
      final cb = _combatantOf(t);
      if (cb == null) return;
      _stealthActed(tok);
      _lastDealt = 0;
      if (info.isAttack) {
        final cover = touch ? 0 : _coverAc(tok, t);
        final res = resolver.attack(cb,
            bonus: atkBonus,
            damage: damageDice ?? '0',
            damageType: info.damageType,
            apply: false,
            rollMode: touch ? 0 : _heightMode(tok, t, 0),
            acBonus: cover,
            cheat: _cheatVs(true, cb),
            critNat: _house.n('cheats', 'critNat').toInt());
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage, by: c.name, source: name, crit: res.critical);
        _floatAttack(t, res.degree, res.damage, info.damageType);
        if (res.hit) _logicSoon(t, 'spellHit', tok);
        _reactAfterHit(tok, t, attack: res.degree, damage: res.damage);
        lines.add('${cb.name}: ${res.total} vs ${_acText(s, cb, cover)} · ${_degreeText(res.degree)}'
            '${res.hit ? ' · ${res.damage} ${_damageName(info.damageType)}' : ''}');
      } else if (info.saveId != null) {
        final res = resolver.save(cb,
            saveId: info.saveId!, dc: dc, damage: damageDice, damageType: info.damageType, halfOnSave: info.halfOnSave, apply: false,
            cheat: _cheatVs(true, cb));
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage, by: c.name, source: name);
        if (res.damage > 0) _float(t, '-${res.damage}', damageColor(info.damageType ?? ''));
        // Passou: "ao passar numa salvaguarda"; falhou: foi atingido pela magia.
        _logicSoon(t, res.degree.index >= Degree.success.index ? 'saveSuccess' : 'spellHit', tok);
        _reactAfterHit(tok, t, save: res.degree, damage: res.damage);
        lines.add('${cb.name}: ${res.total} vs ${s.t('combat.dc')} $dc · ${_degreeText(res.degree, save: true)}'
            '${info.damageDice != null ? ' · ${res.damage} ${_damageName(info.damageType)}' : ''}');
      } else if (info.damageDice != null) {
        final dmg = cb.adjustDamage(_roller.roll(damageDice!).total, info.damageType);
        _applyToTarget(t, cb, damage: dmg, by: c.name, source: name);
        _logicSoon(t, 'spellHit', tok);
        _reactAfterHit(tok, t, damage: dmg);
        if (dmg > 0) _float(t, '-$dmg', damageColor(info.damageType ?? ''));
        lines.add('${cb.name}: $dmg ${_damageName(info.damageType)}');
      }
      if (_lastDealt > 0) {
        _notifyAttacked(t, c.name, surprise: c.tags.contains('hiding'), attackerId: tok.id);
      } else if (c.tags.contains('hiding') && info.needsTarget) {
        _notifyAttacked(t, c.name, missed: true, attackerId: tok.id);
      }
      // Cura com energia (Cura, Dano): fere quem a energia machuca
      // (vitalidade fere mortos-vivos, vazio fere vivos), salvaguarda
      // básica de Fortitude.
      final harms = info.healHarms;
      if (heals && harms != null && isUndeadTraits(_targetTraitsOf(t)) == (harms == 'vitality')) {
        final res = resolver.save(cb,
            saveId: 'fortitude', dc: dc, damage: info.healDice, damageType: harms, halfOnSave: true, apply: false, cheat: _cheatVs(true, cb));
        if (res.damage > 0) _applyToTarget(t, cb, damage: res.damage, by: c.name, source: name);
        if (res.damage > 0) _float(t, '-${res.damage}', damageColor(harms));
        _logicSoon(t, res.degree.index >= Degree.success.index ? 'saveSuccess' : 'spellHit', tok);
        _reactAfterHit(tok, t, save: res.degree, damage: res.damage);
        lines.add('${cb.name}: ${res.total} vs ${s.t('combat.dc')} $dc · ${_degreeText(res.degree, save: true)} · ${res.damage} ${_damageName(harms)}');
      } else if (heals) {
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
      onAreaCells: fx == null
          ? null
          : (cells) {
              _table.map.addFx(fx, cells, rounds: fxRounds);
              _table.save();
            },
      rollModeFor: info.isAttack && !touch ? (t) => _heightMode(tok, t, 0) : null,
      blockReason: info.isAttack && touch ? (t) => _meleeBlock(tok, t) : null,
      // Alvos de um tipo só (ex.: Curar Animal): X nos que não servem.
      invalidReason: spellTargetKinds.containsKey(sid) ? (t) => spellTargetAllowed(sid, _targetTraitsOf(t)) ? null : s.t('target.invalid') : null,
      // Magias de cura: quem conjura pode curar a si mesmo.
      allowSelf: heals && !info.hasArea && spellTargetAllowed(sid, _targetTraitsOf(tok)),
      chance: chance,
      chanceLabel: s.t(info.isAttack ? 'target.hit' : 'target.fail'),
      maxTargets: maxTargets,
      repeatTargets: repeats,
      onConfirm: (targets) {
        if (!mounted) return;
        // Quem está perto e reage a "conjura uma magia".
        _reactionEvents({'spellCast'}, tok, source: tok);
        final lines = <String>[];
        if (repeats) {
          // Um alvo por vez, com quantos fragmentos recebeu.
          final shards = <MapToken, int>{};
          for (final t in targets) {
            shards[t] = (shards[t] ?? 0) + 1;
          }
          targets = [];
          for (final MapEntry(key: t, value: n) in shards.entries) {
            if (spellTargetAllowed(sid, _targetTraitsOf(t))) resolveShards(t, n, lines);
          }
        }
        for (final t in targets) {
          // Na área, quem não serve para a magia fica de fora.
          if (spellTargetAllowed(sid, _targetTraitsOf(t))) resolveOne(t, lines);
        }
        if (info.isAttack) c.tags.remove('taking_cover');
        _log({
          'label': '${c.name} · $name',
          'expr': slotLevel == null || slotLevel == 0
              ? (info.isAttack ? s.t('spell.d.attackRoll') : (info.saveId != null ? '${s.t('combat.dc')} $dc' : s.t('spell.cantrips')))
              : s.t('spell.castRank', {'n': '$slotLevel'}),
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
    final resolver = CombatResolver(roller: _roller);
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
          final res = resolver.save(cb, saveId: saveId, dc: dc, apply: false, cheat: _cheatVs(creature == null, cb), mask: _house.flag('cheats', 'mask'));
          if (res.degree.index >= Degree.success.index) _logicSoon(t, 'saveSuccess', tok);
          var dmg = 0;
          for (final (p, r) in rolls) {
            final rolled = res.minimum ? _roller.roll(minDice(p.dice)).total : r.total;
            dmg += cb.adjustDamage(saveDamage(rolled, res.degree, halfOnSave: tpl.halfOnSave), p.type);
          }
          _lastDealt = 0;
          if (dmg > 0) {
            _applyToTarget(t, cb, damage: dmg, by: actor, source: name);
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
    final value = (effect['value'] as num?)?.toInt() ?? 1;
    if (effect['remove'] == true) {
      // Efeito da arma que tira a condição (de quem acertou ou do alvo).
      final id = cond['id'] as String;
      _engine.setConditionValue(target, id, _engine.isValued(cond) ? _engine.conditionValue(target, id) - value : 0);
    } else {
      _engine.addCondition(target, cond['id'] as String, value: value);
    }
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
      _client?.send({'uploads': _uploadsFor([created]), 'newCharacter': _outgoing(created)});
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
    final choices = await showLevelUpDialog(context, engine: _engine, character: c, allowRestricted: _isDm);
    if (choices == null || !mounted) return;
    // Guarda as escolhas deste nível (o mestre pode voltar com "Resetar Nível").
    recordLevelSnapshot(c);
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
    // Pedido de descanso só vale na exploração.
    if (mode != TableMode.exploration) _campaign.remove('rest');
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
            )
              ..viewFor = playerCampaignView
              ..onJoin = _registerPlayer;
            await h.start();
            h.players.addListener(_onPlayersChanged);
            setState(() => _host = h);
            _publishOnline();
            return h;
          },
          onStop: () async {
            await _host?.stop();
            setState(() => _host = null);
            _publishOnline();
          },
        ),
      );

  // ---------------------------------------------------------------- Layout

  /// Painéis da barra lateral. No desktop abrem como janelas flutuantes
  /// sobre a mesa; no celular, como painel ao lado da mesa (sem nova página).
  // Itens customizados ficam no compêndio de itens (José, 24/12).
  // A lista, os ícones e os tamanhos ficam no arquivo de cada sistema
  // (lib/ui/sidebar/).
  late final SystemSidebar _side = sidebarFor(widget.system.id);
  List<String> get _panels => _side.panels;
  Set<String> get _dmPanels => _side.dmPanels;
  final List<String> _openWindows = [];
  final Map<String, Rect> _windowRects = {};
  // Janelas reduzidas (semiabertas) e as que podem ser reduzidas.
  final Set<String> _minWindows = {};
  Set<String> get _compactable => _side.compactable;
  String? _mobilePanel;

  /// Celular: barra lateral aberta pela engrenagem (fechada = mesa inteira).
  bool _sideOpen = false;

  /// Configurações (para voltar o giro ao sair da mesa, já sem contexto).
  AppSettings? _settingsRef;
  bool _diceDocked = true;

  bool get _isDm => widget.isDm;

  IconData _panelIcon(String id) => id == 'world' ? (_starMap ? Icons.public : _side.worldIcon) : _side.icon(id);

  /// Filtro de visão do mestre (só na tela dele): ver dentro das copas das
  /// árvores e de que altitude olhar (manual, solo, mais alto, jogadores);
  /// em turnos/combate, a altitude pode acompanhar o jogador da vez.
  Future<void> _viewFilterDialog() async {
    final s = context.strings;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void set(VoidCallback f) {
            f();
            _table.touch();
            setLocal(() {});
            setState(() {});
          }

          return AlertDialog(scrollable: true,
            title: Text(s.t('vf.title')),
            content: SizedBox(
              width: 360,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwitchListTile(
                  key: const ValueKey('vf-canopies'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('vf.canopies')),
                  subtitle: Text(s.t('vf.canopiesHint'), style: const TextStyle(fontSize: 11)),
                  value: _table.seeCanopies,
                  onChanged: (v) => set(() => _table.seeCanopies = v),
                ),
                const Divider(),
                Text(s.t('vf.altitude'), style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final m in const ['manual', 'ground', 'top', 'players'])
                  ListTile(
                    key: ValueKey('vf-$m'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(_table.viewMode == m ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: HubColors.gold),
                    title: Text(s.t('vf.mode.$m')),
                    onTap: () => set(() => _table.viewMode = m),
                  ),
                SwitchListTile(
                  key: const ValueKey('vf-follow'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('vf.follow')),
                  subtitle: Text(s.t('vf.followHint'), style: const TextStyle(fontSize: 11)),
                  value: _table.followTurn,
                  onChanged: (v) => set(() => _table.followTurn = v),
                ),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
          );
        },
      ),
    );
  }

  bool _panelAllowed(String id) =>
      (!_dmPanels.contains(id) || _isDm) && (id != 'house' || HouseRules.supports(widget.system.id));

  /// No celular, fichas e listas abrem em tela cheia. O giro segue a opção
  /// das Configurações (José, 30/12): deitado, automático (esses painéis em
  /// pé, a mesa deitada) ou manual (acompanha o celular).
  bool get _portraitPanel => phoneLayout && _mobilePanel != null && _side.portraitPanels.contains(_mobilePanel);

  void _setMobilePanel(String? id) {
    setState(() => _mobilePanel = id);
    AppSettingsScope.maybeOf(context)?.applyRotation(portrait: _portraitPanel);
  }

  /// Celular: token escolhido (peão); a barra e o painel fecham para o
  /// próximo toque cair no mapa.
  void _pickToPlace(Object data) {
    setState(() => _sideOpen = false);
    _setMobilePanel(null);
    _table.setPlacing(data);
  }

  void _togglePanel(String id, {required bool desktop}) {
    if (id == 'rest') {
      _openRest(); // descanso abre uma janela, não um painel
      return;
    }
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
      // Entrar no desenho fecha as outras janelas da barra lateral.
      if (id == 'map') {
        _openWindows.clear();
        _diceDocked = false;
      }
      _openWindows.add(id);
    });
  }

  Rect _defaultRect(String id, Size area) {
    final (sw, sh) = _side.sizes[id] ?? (null, null);
    final w = sw ?? 380.0;
    final h = id == 'map' ? area.height - 24 : sh ?? 620.0;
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
      case 'house':
        return HouseRulesPanel(campaign: _campaign, isDm: _isDm, onChanged: _changed, ancestries: _engine.ancestries);
      case 'docs':
        return DocumentsPanel(
          docs: _documents,
          isDm: _isDm,
          onChanged: _changed,
          resolve: _client?.localAsset,
        );
      case 'notes':
        return NotebookPanel(
          notebook: _notebook,
          hidden: _isDm ? _dmNotebook : const [],
          isDm: _isDm,
          player: widget.playerName,
          onChanged: _notesChanged,
        );
      case 'quests':
        return QuestsPanel(
          quests: _quests,
          isDm: _isDm,
          onChanged: _changed,
          dismissed: _quests['shown'] != null && _shownQuest == null,
          onReopen: () => setState(() => _dismissedQuest = null),
        );
      case 'dice':
        return _dicePanel();

      case 'settings':
        return GameSettingsPanel(isDm: _isDm, systemId: widget.system.id, players: _isDm ? _knownPlayers() : null);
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
          onDraw: _setDrawingRegion,
          onChanged: _changed,
          path: _worldPath,
          onPath: _openWorldPath,
        );
      case 'music':
        return MusicPanel(music: _music, onPlay: _playTrack, onStop: _stopMusic, onChanged: _changed);
      case 'map':
        return MapEditorPanel(controller: _table);
      case 'help':
        return HelpPanel(isDm: _isDm);
      case 'itemc':
        return ItemCompendiumPanel(
          engine: _engine,
          isDm: _isDm,
          characters: _characters,
          onChanged: _changed,
          library: _isDm ? _itemLibrary : null,
          onLog: (line) => _log({'label': line, 'expr': '', 'total': '⚒', 'detail': ''}),
        );
      case 'spellc':
        return SpellCompendiumPanel(engine: _engine);
      case 'stash':
        return StashPanel(shared: _shared, onChanged: _changed);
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
            engine: _engine,
            partyLevel: _partyLevel,
            onShowAppearance: _isDm ? _showAppearance : null,
          ),
        );
    }
    return const SizedBox.shrink();
  }

  Widget _miniChat({double width = 320, double height = 260, bool fixed = false}) => MiniChat(
        key: const ValueKey('mini-chat-box'),
        entries: _chatLog,
        onSend: _sendChat,
        width: width,
        height: height,
        fixed: fixed,
      );

  Widget _dicePanel() => _DicePanel(
        system: widget.system,
        controller: _diceController,
        log: _rollLog,
        onRoll: (e) => _roll(e),
        engine: _engine,
        onApplyEffect: _applyEffect,
        isDm: _isDm,
        hiddenRolls: _hiddenRolls,
        onHiddenRolls: (v) => setState(() => _hiddenRolls = v),
      );

  /// Mestre: a ficha pode ser arrastada para o mapa e vira o token do personagem.
  Widget _sheetFeedback(Character ch) => Material(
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

  Widget _draggableSheet(Character ch, Widget child) {
    if (!_isDm) return child;
    final feedback = _sheetFeedback(ch);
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

  bool get _phoneDrag => phoneLayout;


  /// Jogadores só veem/editam as próprias fichas; o mestre vê todas.
  List<Character> get _visibleCharacters =>
      _isDm ? _characters : _characters.where((c) => c.owner == widget.playerName).toList();

  // A mesa é a parte mais pesada da tela. A tela da campanha se reconstrói
  // por muitos motivos que não mudam a mesa (painéis, log, magias da ficha,
  // música); reaproveitando o mesmo widget, o Flutter pula a mesa inteira.
  // Ela se atualiza sozinha pelo controlador (tokens, mapa, alvos) e aqui
  // quando muda algo das fichas que aparece nela.
  Widget? _tableCache;
  String? _tableSig;
  static const _tableIrrelevant = {'spells', 'slotsUsed', 'hotbar', 'hotbarState', 'notes', 'roleplay', 'portraitImage', 'money', 'xp', 'pendingMilestones'};

  String _tableSignature(Character? c) {
    final b = StringBuffer()
      ..write('${_mode.name}|${c?.id}|$_isDm|${widget.playerName}|${widget.save.id}|${_table.editMode}|${_campaign['paused']}|')
      ..write('${identityHashCode(_characters)}|${identityHashCode(_engine)}|${identityHashCode(_campaign)}|')
      ..write(jsonEncode(_campaign['combat']));
    for (final ch in _characters) {
      final j = ch.toJson()..removeWhere((k, _) => _tableIrrelevant.contains(k));
      b
        ..write('|')
        ..write(jsonEncode(j));
    }
    return b.toString();
  }

  Widget _tableViewCached(Character? c) {
    final sig = _tableSignature(c);
    if (_tableCache == null || sig != _tableSig) {
      _tableSig = sig;
      _tableCache = _tableView(c);
    }
    return _tableCache!;
  }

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
        onOpenSheet: _openSheet,
        onRollLine: _rollLine,
        isDm: _isDm,
        playerName: widget.playerName,
        onOpenChest: (c) => showChestDialog(context, shared: _shared, table: _table, mapId: _table.activeId, chestId: c.id),
      );

  /// Hotbar cobrindo a tela (celular).
  bool _hotbarFull = false;
  void _setHotbarFull(bool v) {
    if (_hotbarFull == v) return;
    // Pode vir do dispose da barra (durante a construção): no próximo quadro.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _hotbarFull != v) setState(() => _hotbarFull = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final sys = widget.system;
    final size = MediaQuery.sizeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _engine3.volume = _musicVolume;
    });
    final desktop = !phoneLayout && size.width > 1000;
    CampaignItems.library = _itemLibrary;
    CampaignItems.onChanged = _changed;
    InventoryGrid.spendEquip = _spendEquip;
    InventoryGrid.throwItem = _throwItem;
    InventoryGrid.dropItem = _dropFromSheet;
    SharedInventory.current = _shared;
    PawnDragHandle.pick = _pickToPlace;
    _settingsRef = AppSettingsScope.maybeOf(context);
    final t = _lastSaved;
    final savedLabel = t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final c = _selected;

    // Hotbar do jogo: a do token selecionado (personagem ou criatura). Mestre
    // sem token selecionado: sem hotbar. Jogadores: o próprio personagem.
    final dmToken = _isDm ? _table.map.tokens.where((t) => t.id == _dmTokenId).firstOrNull : null;
    // Jogador com a própria invocação selecionada: a hotbar é a dela.
    final picked = _isDm ? null : _table.map.tokens.where((t) => t.id == _dmTokenId).firstOrNull;
    final mySummon = picked != null && _summonerOf(picked)?.owner == widget.playerName ? picked : null;
    final barChar = _isDm ? _characters.where((x) => x.id == dmToken?.characterId).firstOrNull : (mySummon == null ? c : null);
    final Widget bar;
    if ((_isDm && dmToken?.creature != null && barChar == null) || mySummon != null) {
      final tok = mySummon ?? dmToken!;
      final master = _summonerOf(tok);
      bar = GameHotbar(
        key: ValueKey('hb-${tok.id}'),
        engine: _engine,
        token: tok,
        mode: _mode,
        isDm: _isDm,
        master: master,
        onEndForm: master == null ? null : () => _requestDismiss(tok),
        combat: _combatState,
        collapsible: !desktop,
        onFullScreen: _setHotbarFull,
        // Invocação age no turno de quem invocou.
        myTurn: master != null ? _isMyTurn(master) || (_isDm && _creatureActive(tok)) : _creatureActive(tok),
        speedSquares: _creatureSpeed(tok),
        onChanged: () => _table.save(),
        onLog: _log,
        onRollExpr: (label, expr) => _roll(expr, label: label),
        onStrike: (st, bonus, label, refund) => _creatureStrike(tok, st, bonus, label, refund),
        onAbilityArea: (ga, refund) => ga.action['logic'] == true
            ? _logicAbility(tok, ga, refund)
            : _abilityArea(tok, tok.name, ga, ((ga.action['dc'] as num?) ?? 10).toInt(), refund, creature: tok.creature),
        onEndTurn: _mode == TableMode.exploration ? null : () => _table.requestNextTurn?.call(),
        onBeforeAction: _snapshot,
        canChangeMove: (mode) => _canChangeMove(tok, null, mode),
        onJump: (label, reach, height, refund) => _startJump(tok, label, reach, height, refund),
        onCancelSelection: () {
          if (_table.targeting == null) return false;
          _table.cancelTargeting();
          return true;
        },
      );
    } else if (barChar != null) {
      final ch = barChar;
      bar = GameHotbar(
        key: ValueKey('hb-${ch.id}'),
        engine: _engine,
        character: ch,
        mode: _mode,
        isDm: _isDm,
        combat: _combatState,
        collapsible: !desktop,
        onFullScreen: _setHotbarFull,
        onRest: _openRest,
        myTurn: _isMyTurn(ch),
        currentEntry: _isCurrentEntry(ch),
        onChanged: _changed,
        onLog: _log,
        onRoll: (label, line) => _rollLine(ch, label, line),
        onAttack: (atk, label, refund, [then]) => _attackWithTarget(ch, atk, label, refund, then),
        onCastSpell: (sp, lvl, refund) => _castSpell(ch, sp, lvl, refund),
        // Forma de batalha: os golpes da criatura (José, 30/12).
        onStrike: (st, bonus, label, refund) {
          final tok = _tokenOf(ch);
          if (tok != null) _creatureStrike(tok, st, bonus, label, refund);
        },
        onEndForm: () => _endFormOf(ch),
        onCompanion: (comp) => _summonCompanion(ch, comp),
        onChangeShape: (refund) => unawaited(_pickShape(ch, refund)),
        onVitality: (refund) => unawaited(_transferVitality(ch, refund)),
        onAbilityArea: (ga, refund) {
          final tok = _tokenOf(ch);
          if (tok == null) return false;
          // Ações com regras (itens customizados): mesma resolução das criaturas.
          return ga.action['logic'] == true ? _logicAbility(tok, ga, refund) : _abilityArea(tok, ch.name, ga, _engine.actionDc(ch, ga.action), refund);
        },
        onThrow: (atk, label, consume) => _throwItem(ch, atk, label, consume),
        onFloat: (text) {
          final tok = _tokenOf(ch);
          if (tok == null) return;
          _float(tok, text, HubColors.gold);
          if (!_isDm) _sendToHost();
        },
        onEndTurn: () => _endTurn(ch),
        onOpenSheet: () => _openSheet(ch),
        onBeforeAction: _isDm ? _snapshot : null,
        canTakeCover: () => _canTakeCover(ch),
        canChangeMove: (mode) => _canChangeMove(_tokenOf(ch), ch, mode),
        onJump: (label, reach, height, refund) => _startJump(_tokenOf(ch), label, reach, height, refund),
        onCancelSelection: () {
          if (_table.targeting == null) return false;
          _table.cancelTargeting();
          return true;
        },
      );
    } else {
      bar = const SizedBox.shrink();
    }
    final barFull = _hotbarFull && !desktop && bar is GameHotbar;

    final showWorld = _isDm ? _dmWorldView : _world.shown;
    final tableBase = showWorld
        ? WorldMapView(
            key: ValueKey('world-${_world.data.hashCode}'),
            world: _world,
            stars: _starMap,
            isDm: _isDm,
            onChanged: _changed,
            resolve: _client?.localAsset,
            drawingRegion: _isDm ? _drawingRegion : null,
            onRegionPoint: (pt) {
              final sec = _world.sectors.where((x) => x['id'] == _drawingRegion).firstOrNull;
              if (sec != null) {
                // Setor: formas, ímã nos vizinhos; forma de 2 cliques fecha sozinha.
                if (addSectorPoint(_world, sec, pt)) {
                  _setDrawingRegion(null);
                } else {
                  _changed();
                }
                return;
              }
              final node = _worldNode;
              // Ponto de interesse: o clique põe o ponto no lugar.
              final drawing = _drawingRegion ?? '';
              if (drawing.startsWith('poi:')) {
                final p = nodeList(node, 'pois').where((x) => x['id'] == drawing.substring(4)).firstOrNull;
                if (p != null) {
                  p['x'] = pt.dx;
                  p['y'] = pt.dy;
                }
                _setDrawingRegion(null);
                return;
              }
              final zones = nodeList(node, 'regions');
              final r = zones.where((x) => x['id'] == _drawingRegion).firstOrNull;
              if (r == null) return;
              // Zona: formas e ímã como nos setores; forma de 2 cliques fecha sozinha.
              if (ShapeSet(zones, currentZoneSpace).addPoint(r, pt)) {
                _setDrawingRegion(null);
              } else {
                _changed();
              }
            },
            selectedId: _worldSelected,
            onSelect: (id) => setState(() => _worldSelected = id),
            path: _viewPath,
            floor: _isDm ? const [] : _dmWorldPath,
            onPath: _openWorldPath,
          )
        : _tableViewCached(c);
    final table = _withQuestBanner(tableBase);

    // Modo de edição: editor de mapas aberto. Tokens não respondem ao mestre
    // e o tempo da mesa para (para todos).
    // O editor de mapas não tem mais janela: o ícone liga o modo de edição e
    // tudo fica na hotbar de desenho, embaixo da mesa.
    final editMode = _isDm && (desktop ? _openWindows.contains('map') : _mobilePanel == 'map');
    _table.onDoorAction = (t) {
      final c = _characters.where((c) => c.id == t.characterId).firstOrNull;
      return c == null || _spendAction(c, 'door.actionSpent');
    };
    _table.onExitEditor = () => setState(() {
          _openWindows.remove('map');
          if (_mobilePanel == 'map') _mobilePanel = null;
        });
    if (_table.editMode != editMode) {
      _table.editMode = editMode;
      if (editMode && _table.tool == TableTool.move) _table.tool = TableTool.draw;
      _campaign['paused'] = editMode;
      // Fechar o editor por qualquer caminho (X, barra lateral, janela) volta
      // direto à interação da mesa, sem clique extra para mover tokens.
      if (!editMode) _table.tool = TableTool.move;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _broadcastSoon();
        _table.floatsChanged(); // a mesa (reaproveitada) se redesenha no modo novo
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
            if (id == 'maps') ...[
              const Divider(indent: 12, endIndent: 12),
              // Peão: arrastar para o mapa cria um token em branco (objeto).
              Tooltip(
                message: '${s.t('blank.pawn')} · ${s.t('side.dmOnly')}',
                // Celular (José, 30/12): toque escolhe, o próximo toque no mapa põe.
                child: _phoneDrag
                    ? GestureDetector(
                        onTap: () => _pickToPlace(const BlankTokenDrag()),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _table.placing is BlankTokenDrag ? HubColors.gold.withValues(alpha: 0.22) : null,
                          ),
                          child: BlinkWhen(active: _table.placing is BlankTokenDrag, child: const _PawnButton()),
                        ),
                      )
                    : const Draggable<BlankTokenDrag>(
                        data: BlankTokenDrag(),
                        dragAnchorStrategy: pointerDragAnchorStrategy,
                        feedback: PawnIcon(size: 36, color: Color(0xFFE8A0FF)),
                        child: _PawnButton(),
                      ),
              ),
              const SizedBox(height: 4),
              // Filtro de visão do mestre: dentro das copas e altitude.
              Tooltip(
                message: '${s.t('vf.title')} · ${s.t('side.dmOnly')}',
                child: IconButton(
                  key: const ValueKey('side-viewfilter'),
                  style: IconButton.styleFrom(
                    backgroundColor: _table.seeCanopies || _table.viewMode != 'manual' ? HubColors.gold.withValues(alpha: 0.22) : null,
                  ),
                  icon: BlinkWhen(
                    active: _table.seeCanopies || _table.viewMode != 'manual',
                    child: const Icon(Icons.filter_alt_outlined, color: Color(0xFFE8A0FF)),
                  ),
                  onPressed: _viewFilterDialog,
                ),
              ),
              const SizedBox(height: 4),
            ],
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
                icon: BlinkWhen(
                  active: desktop ? (id == 'dice' ? _diceDocked : _openWindows.contains(id)) : _mobilePanel == id,
                  child: id == 'rest'
                      ? Badge(isLabelVisible: _restRequests.isNotEmpty, label: Text('${_restRequests.length}'), child: const ZzzIcon())
                      : Icon(_panelIcon(id), color: _dmPanels.contains(id) ? const Color(0xFFE8A0FF) : HubColors.gold),
                ),
                onPressed: () => _togglePanel(id, desktop: desktop),
              ),
            ),
            const SizedBox(height: 4),
            // Régua junto dos ícones de todos (logo depois das configurações).
            // No computador, só no modo "ligada" (José, 31/12); nos outros,
            // a régua é só pelo Alt (ou desligada).
            if (id == 'settings' && AppSettingsScope.of(context).rulerMode == 'on') ...[
            // Régua e alerta (todos). Clique liga/desliga na hora; clique
            // longo ou com o botão direito escolhe a cor do alerta.
            Tooltip(
              message: s.t('side.ruler'),
              child: GestureDetector(
                key: const ValueKey('side-ruler'),
                onTap: () => setState(() => _table.ruler = !_table.ruler),
                onLongPress: _pickPingColor,
                onSecondaryTap: _pickPingColor,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _table.ruler ? HubColors.gold.withValues(alpha: 0.22) : null,
                  ),
                  child: Stack(alignment: Alignment.center, children: [
                    BlinkWhen(active: _table.ruler, child: const Icon(Icons.straighten, color: HubColors.gold)),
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
                icon: BlinkWhen(
                  active: _table.cheats,
                  child: Icon(Icons.auto_fix_high, color: _table.cheats ? HubColors.ember : const Color(0xFFE8A0FF)),
                ),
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
          // Chat fixo no canto (José, 31/12); com os dados abertos, ele fica
          // embaixo do painel de dados, na mesma coluna.
          if (!editMode && !_diceDocked) Positioned(right: 8, bottom: 8, child: _miniChat(fixed: true)),
          for (final id in _openWindows)
            if (id != 'map')
            FloatingWindow(
              key: ValueKey('win-$id'),
              title: _panelTitle(s, id),
              icon: _panelIcon(id),
              rect: _windowRects[id] ?? _defaultRect(id, area),
              onMove: (r) => setState(() => _windowRects[id] = r),
              minimized: _minWindows.contains(id),
              onMinimize: _compactable.contains(id)
                  ? () => setState(() => _minWindows.contains(id) ? _minWindows.remove(id) : _minWindows.add(id))
                  : null,
              onClose: () => setState(() {
                _openWindows.remove(id);
                _minWindows.remove(id);
              }),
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
        if (_mobilePanel != null && _mobilePanel != 'map')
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

    if (phoneLayout) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_confirmLeave());
        },
        child: ListenableBuilder(
          listenable: Listenable.merge([_table, PawnDragHandle.dragging]),
          builder: (context, _) => _phoneShell(s, sidebar: sidebar, bar: bar, barFull: barFull, editMode: editMode, table: table, size: size, savedLabel: savedLabel),
        ),
      );
    }

    // Sair da mesa pede confirmação (voltar, gesto do Android, Esc).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: HubScaffold(
      inGame: true,
      title: '${widget.save.campaignName} · ${sys.shortName}${_isDm ? '' : ' · ${_nameOf(widget.playerName)}'}',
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
                  if (_client != null)
                    IconButton(
                      tooltip: s.t('net.roster'),
                      icon: const Icon(Icons.groups_outlined),
                      onPressed: _showRoster,
                    ),
                ]),
              ..._notices(s),
              if (!_isDm && _world.shown)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(s.t('world.playersHint'), style: const TextStyle(color: HubColors.textMuted, fontSize: 12)),
                ),
              const SizedBox(height: 6),
              // Hotbar em tela cheia (celular): a mesa fica guardada embaixo
              // (mesmo lugar na árvore, para não perder o estado) e a barra
              // ocupa o espaço.
              Expanded(child: Offstage(offstage: barFull, child: TickerMode(enabled: !barFull, child: main))),
              // Desenhando, só a hotbar de desenho fica ativa.
              // Sempre o mesmo Flexible (flex 0 = tamanho natural) para a barra não
              // perder o estado ao trocar.
              if (!editMode) Flexible(flex: barFull ? 1000 : 0, fit: FlexFit.tight, child: bar),
            ]),
          ),
          if (desktop && _diceDocked) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 320,
              child: editMode
                  ? _dicePanel()
                  : LayoutBuilder(
                      builder: (context, box) => Column(children: [
                        // O histórico de rolagens encolhe para o chat caber.
                        Expanded(child: _dicePanel()),
                        const SizedBox(height: 8),
                        _miniChat(width: 320, height: (box.maxHeight * 0.4).clamp(200.0, 320.0), fixed: true),
                      ]),
                    ),
            ),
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
                  }),
                  child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.close, size: 20, color: Colors.white)),
                ),
              ),
            ),
          ),
      ]),
    ));
  }

  /// Celular (José, 30/12): a mesa cobre a tela toda. A engrenagem abre a
  /// barra lateral com campanha, modo da mesa e painéis; a hotbar fica por
  /// cima, meio transparente, e some enquanto se escolhe o alvo de uma ação.
  Widget _phoneShell(AppStrings s,
      {required Widget sidebar,
      required Widget bar,
      required bool barFull,
      required bool editMode,
      required Widget table,
      required Size size,
      required String savedLabel}) {
    final aiming = _table.targeting != null;
    final panelId = _mobilePanel != null && _mobilePanel != 'map' ? _mobilePanel : null;
    final full = _portraitPanel;
    // Peão arrastado de um painel: a mesa aparece e o painel some até soltar.
    final pawnDrag = PawnDragHandle.dragging.value;
    final hideTable = ((barFull && !aiming) || full) && !pawnDrag;
    final panelWidth = (size.width * 0.55).clamp(280.0, 520.0);
    Widget? panel;
    if (panelId != null) {
      panel = Container(
        key: const ValueKey('phone-panel'),
        decoration: BoxDecoration(
          color: HubColors.panel.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: HubColors.gold.withValues(alpha: 0.35)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          Container(
            height: 32,
            color: HubColors.panelLight,
            padding: const EdgeInsets.only(left: 8),
            child: Row(children: [
              Icon(_panelIcon(panelId), size: 15, color: HubColors.gold),
              const SizedBox(width: 6),
              Expanded(child: Text(_panelTitle(s, panelId), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _setMobilePanel(null),
              ),
            ]),
          ),
          Expanded(child: _panelContent(panelId, desktop: false)),
        ]),
      );
    }
    // Campanha, modo e ações do mestre: só com a barra aberta.
    // Em pé (tela estreita): o modo da mesa desce para uma segunda linha.
    final narrow = size.width < 600;
    final modeBar = _isDm
        ? _ModeBar(mode: _mode, onChanged: _setMode)
        : Text(s.t('mode.${_mode.name}'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted));
    final info = Material(
      color: HubColors.panel.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          IconButton(
            key: const ValueKey('phone-leave'),
            visualDensity: VisualDensity.compact,
            tooltip: s.t('leave.confirm'),
            icon: const Icon(Icons.arrow_back, size: 20),
            onPressed: _confirmLeave,
          ),
          Flexible(
            child: Text(
              '${widget.save.campaignName} · ${widget.system.shortName}${_isDm ? '' : ' · ${_nameOf(widget.playerName)}'}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: headingFont, color: HubColors.gold, fontSize: 13),
            ),
          ),
          const SizedBox(width: 6),
          if (!narrow) Flexible(flex: 2, child: modeBar),
          if (_client != null)
            IconButton(visualDensity: VisualDensity.compact, tooltip: s.t('net.roster'), icon: const Icon(Icons.groups_outlined, size: 20), onPressed: _showRoster),
          if (_isDm) ...[
            Text(savedLabel, style: const TextStyle(color: HubColors.textMuted, fontSize: 11)),
            IconButton(visualDensity: VisualDensity.compact, tooltip: s.t('common.save'), onPressed: _save, icon: const Icon(Icons.save, size: 20)),
            ValueListenableBuilder<List<String>>(
              valueListenable: _host?.players ?? ValueNotifier(const []),
              builder: (context, players, _) => IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: _host == null ? s.t('campaign.host') : s.t('net.playersOnline', {'n': '${players.length}'}),
                onPressed: _openHost,
                icon: Badge(
                  isLabelVisible: _host != null,
                  label: Text('${players.length}'),
                  child: Icon(Icons.wifi_tethering, size: 20, color: _host != null ? const Color(0xFF4CD964) : null),
                ),
              ),
            ),
          ],
        ]),
        if (narrow) Padding(padding: const EdgeInsets.only(bottom: 4), child: modeBar),
        ]),
      ),
    );
    return Scaffold(
      backgroundColor: HubColors.background,
      body: SafeArea(
        child: Stack(children: [
          Positioned.fill(child: Offstage(offstage: hideTable, child: TickerMode(enabled: !hideTable, child: table))),
          // Hotbar: sempre no mesmo lugar da árvore (não perde o estado).
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            top: barFull && !aiming ? 0 : null,
            child: Offstage(
              offstage: aiming || editMode || full,
              child: Opacity(opacity: barFull ? 0.94 : 0.82, child: bar),
            ),
          ),
          if (!full)
            Positioned(
              top: 4,
              left: 52,
              right: 52,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (_sideOpen) info,
                ..._notices(s, compact: true),
              ]),
            ),
          if (!full)
            Positioned(
              left: 4,
              top: 48,
              bottom: 4,
              child: Offstage(
                offstage: pawnDrag,
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_sideOpen) sidebar,
                  if (panel != null) SizedBox(width: panelWidth, child: panel),
                ]),
              ),
            ),
          if (full && panel != null) Positioned.fill(child: Offstage(offstage: pawnDrag, child: panel)),
          // Mini chat à direita, acima da hotbar.
          if (!full && !editMode && !aiming && !barFull)
            Positioned(right: 4, bottom: size.height * 0.34, child: _miniChat(width: (size.width * 0.45).clamp(240.0, 320.0), height: 200)),
          if (!full)
            Positioned(
              left: 4,
              top: 4,
              child: Material(
                color: HubColors.panel.withValues(alpha: 0.9),
                shape: const CircleBorder(),
                child: IconButton(
                  key: const ValueKey('phone-gear'),
                  tooltip: s.t('side.toggle'),
                  icon: Icon(_sideOpen ? Icons.close : Icons.settings, color: HubColors.gold),
                  onPressed: () => setState(() => _sideOpen = !_sideOpen),
                ),
              ),
            ),
          if (editMode) const Positioned.fill(child: IgnorePointer(child: RgbBorder(dividers: [72]))),
          if (editMode)
            Positioned(
              left: 52,
              top: 6,
              child: Material(
                color: HubColors.ember,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() {
                    _openWindows.remove('map');
                    if (_mobilePanel == 'map') _mobilePanel = null;
                  }),
                  child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.close, size: 20, color: Colors.white)),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  /// Avisos acima da mesa: jogadores esperando ficha, a sua ficha, música.
  List<Widget> _notices(AppStrings s, {bool compact = false}) {
    Widget box(Widget child, {EdgeInsets pad = const EdgeInsets.all(10)}) => Container(
          margin: const EdgeInsets.only(top: 6),
          padding: compact ? const EdgeInsets.all(6) : pad,
          decoration: BoxDecoration(
            color: HubColors.arcane.withValues(alpha: compact ? 0.85 : 0.25),
            borderRadius: BorderRadius.circular(10),
          ),
          child: child,
        );
    return [
      if (_isDm)
        for (final player in _waitingPlayers)
          box(
            pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            Row(children: [
              const Icon(Icons.hourglass_top, size: 18, color: HubColors.gold),
              const SizedBox(width: 8),
              Expanded(child: Text(s.t('player.waitingDm', {'name': _nameOf(player)}))),
              FilledButton.tonal(onPressed: () => _giveSheetTo(player), child: Text(s.t('player.giveSheet'))),
            ]),
          ),
      if (!_isDm && _waitingForSheet && !_hasOwnSheet(widget.playerName))
        Builder(builder: (context) {
          final text = Row(children: [
            const Icon(Icons.hourglass_top, size: 18, color: HubColors.gold),
            const SizedBox(width: 8),
            Expanded(child: Text(s.t('player.waitingSelf'))),
          ]);
          final buttons = [
            TextButton(key: const ValueKey('player-previous'), onPressed: _requestPreviousSheet, child: Text(s.t('player.previous'))),
            TextButton(
              key: const ValueKey('player-create'),
              onPressed: () {
                _askedSheet = false;
                _checkPlayerSheet();
              },
              child: Text(s.t('player.create')),
            ),
          ];
          // Celular: texto em cima e botões embaixo (nada espreme o texto).
          return box(compact
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [text, Wrap(spacing: 4, children: buttons)])
              : Row(children: [Expanded(child: text), ...buttons]));
        }),
      if (_music['now'] is Map && !compact)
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
    ];
  }

  /// Mestre saindo da mesa ou jogador saindo da partida: confirma antes.
  Future<void> _confirmLeave() async {
    final s = context.strings;
    final hosting = _isDm && (_host?.players.value.isNotEmpty ?? false);
    final ok = await confirmDialog(
      context,
      title: s.t(_isDm ? 'leave.dmTitle' : 'leave.playerTitle'),
      message: s.t(_isDm ? (hosting ? 'leave.dmHosting' : 'leave.dm') : 'leave.player'),
      confirm: s.t('leave.confirm'),
      danger: true,
      confirmKey: const ValueKey('leave-confirm'),
    );
    if (ok && mounted) Navigator.pop(context);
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
              onExportPdf: SheetPdf.supports(widget.system.id) ? () => exportSheetPdf(context, _engine, ch) : null,
              onDelete: _isDm ? () => _deleteCharacter(ch) : null,
              onGive: _isDm && _host != null ? () => _giveSheet(ch) : null,
              pawn: _isDm && phoneLayout
                  ? PawnDragHandle<CharacterDrag>(
                      key: ValueKey('sheet-pawn-${ch.id}'),
                      data: CharacterDrag(ch.id),
                      feedback: _sheetFeedback(ch),
                      tooltip: s.t('sheet.toGrid'),
                    )
                  : null,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Text(s.t(_isDm ? 'sheet.listHintDm' : 'sheet.listHint'),
              style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ),
        if (_isDm && _characters.isNotEmpty) ...[
          FilledButton.tonalIcon(
            key: const ValueKey('reward-sheets'),
            onPressed: _rewardDialog,
            icon: const Icon(Icons.military_tech),
            label: Text(s.t('reward.button')),
          ),
          const SizedBox(height: 6),
        ],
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

  /// Mestre: XP ou marco para várias fichas de uma vez. Só as marcadas
  /// (quem está presente no jogo, escolhido pelo mestre) recebem; a seleção
  /// fica salva na campanha para a próxima sessão.
  Future<void> _rewardDialog() async {
    final s = context.strings;
    final all = [..._characters];
    final saved = ((_campaign['rewardPresent'] as List?) ?? const []).map((e) => '$e').toSet();
    final picked = saved.isEmpty ? {for (final c in all) if (c.owner != 'DM') c.id} : saved.where((id) => all.any((c) => c.id == id)).toSet();
    final online = {...?_host?.players.value};
    final milestones = _engine.progressionModes.contains('milestone');
    final xpOk = _engine.progressionModes.contains('xp');
    var kind = xpOk ? 'xp' : 'milestone';
    final amount = TextEditingController(text: '80');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s.t('reward.title')),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (xpOk && milestones)
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'xp', label: Text(s.t('reward.xp'))),
                    ButtonSegment(value: 'milestone', icon: const Icon(Icons.flag, size: 16), label: Text(s.t('sheet.milestone'))),
                  ],
                  selected: {kind},
                  onSelectionChanged: (v) => setLocal(() => kind = v.first),
                ),
              if (kind == 'xp')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                    key: const ValueKey('reward-amount'),
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: s.t('sheet.xpAmount'), isDense: true),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(s.t('sheet.milestoneHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                ),
              const SizedBox(height: 12),
              Text(s.t('reward.who'), style: const TextStyle(fontWeight: FontWeight.w600)),
              Wrap(spacing: 6, children: [
                ActionChip(label: Text(s.t('reward.all')), onPressed: () => setLocal(() => picked.addAll(all.map((c) => c.id)))),
                ActionChip(
                  label: Text(s.t('reward.players')),
                  onPressed: () => setLocal(() => picked
                    ..clear()
                    ..addAll([for (final c in all) if (c.owner != 'DM') c.id])),
                ),
                if (online.isNotEmpty)
                  ActionChip(
                    label: Text(s.t('reward.online')),
                    onPressed: () => setLocal(() => picked
                      ..clear()
                      ..addAll([for (final c in all) if (online.contains(c.owner)) c.id])),
                  ),
                ActionChip(label: Text(s.t('reward.none')), onPressed: () => setLocal(picked.clear)),
              ]),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(shrinkWrap: true, children: [
                  for (final c in all)
                    CheckboxListTile(
                      key: ValueKey('reward-${c.id}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: picked.contains(c.id),
                      title: Text(c.name),
                      subtitle: Text(
                        '${s.t('sheet.level', {'n': '${c.level}'})} · ${c.owner == 'DM' ? s.t('reward.dmSheet') : _nameOf(c.owner)}'
                        '${online.contains(c.owner) ? ' · ${s.t('reward.isOnline')}' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      onChanged: (v) => setLocal(() => v == true ? picked.add(c.id) : picked.remove(c.id)),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
            FilledButton(
              key: const ValueKey('reward-confirm'),
              onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text(s.t('reward.give', {'n': '${picked.length}'})),
            ),
          ],
        ),
      ),
    );
    final xp = int.tryParse(amount.text.trim()) ?? 0;
    amount.dispose();
    if (ok != true || !mounted) return;
    if (kind == 'xp' && xp == 0) return;
    _campaign['rewardPresent'] = picked.toList();
    final names = <String>[];
    for (final c in all.where((c) => picked.contains(c.id))) {
      if (kind == 'xp') {
        c.xp = (c.xp + xp).clamp(0, 99999999);
      } else {
        if (c.level >= _engine.maxLevel) continue;
        c.pendingMilestones++;
      }
      _table.touchByDm(c.id);
      names.add(c.name);
    }
    if (names.isEmpty) return;
    _log({
      'label': s.t('reward.title'),
      'expr': kind == 'xp' ? '+$xp XP' : s.t('sheet.milestone'),
      'total': '★',
      'detail': names.join(', '),
      'public': true,
    });
    _changed();
  }

  /// Salva a ficha num arquivo (com as imagens), para levar a outra mesa.
  Future<void> _exportCharacter(Character ch) => exportSheetFile(context, ch, widget.system.id);

  /// Abre um arquivo de ficha. O jogador importa para si; o mestre, para a mesa.
  Future<void> _importCharacter() async {
    final r = await importSheetFile(context, _engine, owner: _isDm ? 'DM' : widget.playerName);
    if (r != null && mounted) _addImported(r.character, sameSystem: r.sameSystem);
  }

  /// Ficha importada: o jogador fica com ela; o mestre põe na mesa.
  void _addImported(Character ch, {required bool sameSystem}) {
    final s = context.strings;
    if (sameSystem) _featText?.refresh(ch.feats);
    if (!_isDm) {
      ch.owner = widget.playerName;
      setState(() {
        _characters.add(ch);
        _selectedId = ch.id;
        _sync();
      });
      _client?.send({'uploads': _uploadsFor([ch]), 'newCharacter': _outgoing(ch)});
      _sendToHost();
    } else {
      setState(() {
        _characters.add(ch);
        _selectedId = ch.id;
      });
      _changed();
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('sheet.imported', {'name': ch.name}))));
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
