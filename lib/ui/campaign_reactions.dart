part of 'campaign_screen.dart';

/// Reações com gatilho na mesa (José, 27/12): quando o gatilho de uma
/// reação acontece (ataque contra você, dano, aliado atingido, magia perto,
/// começo do turno, iniciativa, 0 PV...), quem pode reagir recebe o pedido.
/// Cada reação segue a configuração da hotbar / aba Ações: perguntar,
/// sempre usar ou nunca. O dono da ficha responde no aparelho dele; as
/// criaturas, o mestre. O ataque de oportunidade continua no fluxo próprio
/// (rola o golpe).
extension _ReactionTable on _CampaignScreenState {
  /// Reações (com gatilho) de quem está no token.
  List<ReactionInfo> _reactionsOfToken(MapToken t) {
    final c = _charOfTok(t);
    if (c != null) return reactionsOf(_engine.abilitiesOf(c).map((x) => x.$1));
    final cr = t.creature;
    if (cr == null) return const [];
    return reactionsOf(Bestiary.abilitiesWithActions(widget.system.id, cr));
  }

  Map? _reactionStateOf(MapToken t) => _charOfTok(t)?.hotbarState ?? t.creature?['hotbarState'] as Map?;

  /// Ainda tem a reação desta rodada.
  bool _reactionFree(MapToken t) {
    final c = _charOfTok(t);
    if (c != null) return (c.actionsUsed['reaction'] ?? 0) < _reactionsPerTurn;
    return t.creature != null && _canReactCreature(t);
  }

  void _spendReaction(MapToken t) {
    final c = _charOfTok(t);
    if (c != null) {
      c.actionsUsed['reaction'] = (c.actionsUsed['reaction'] ?? 0) + 1;
    } else {
      _useCreatureReaction(t);
    }
  }

  /// Este aparelho responde pelas reações do token (dono da ficha; mestre
  /// pelas criaturas e pelas fichas de quem não está conectado).
  bool _reactsHere(MapToken t) {
    final c = _charOfTok(t);
    if (c == null) return _isDm;
    return c.owner == widget.playerName || (_isDm && !(_host?.players.value.contains(c.owner) ?? false));
  }

  /// Eventos [events] em [subject] (causados por [source]): oferece as
  /// reações de quem tem o gatilho. [only]: só estes reatores. No aparelho
  /// do jogador, só as fichas dele; o resto vai para o mestre, que oferece
  /// às criaturas e aos outros jogadores ([skipOwner]: quem já respondeu).
  void _reactionEvents(Set<String> events, MapToken subject, {MapToken? source, Iterable<MapToken>? only, String? skipOwner}) {
    if (!mounted || events.isEmpty) return;
    if (_mode != TableMode.combat && !events.contains('initiative')) return;
    final reactors = (only ?? _table.map.tokens).toList();
    if (!_isDm && reactors.any((r) => !_reactsHere(r))) {
      _pendingCombat.add({
        'reactEvent': {
          'events': events.toList(),
          'subject': subject.id,
          'source': ?source?.id,
          if (only != null) 'only': [for (final r in reactors) r.id],
        },
      });
      Future.microtask(_sendToHost);
    }
    for (final r in reactors) {
      if (r.hidden || r.isBlank) continue;
      if (!_isDm && !_reactsHere(r)) continue;
      if (skipOwner != null && _charOfTok(r)?.owner == skipOwner) continue;
      final cb = _combatantOf(r);
      if (cb == null || cb.hp <= 0 && !events.contains('zeroHp')) continue;
      final self = r.id == subject.id;
      final ally = !self && _friendly(r) == _friendly(subject);
      final near = self || _table.map.tokenGap(r, subject) <= reactionNearSquares;
      final state = _reactionStateOf(r);
      final list = [
        for (final x in _reactionsOfToken(r))
          if (!x.opportunity && reactionMode(state, x.key) != 'off' && events.any((ev) => x.fires(ev, self: self, ally: ally, near: near))) x,
      ];
      if (list.isEmpty || !_reactionFree(r)) continue;
      final event = events.firstWhere((ev) => list.any((x) => x.event == ev));
      _routeReaction(r, list, event, subject, source);
    }
  }

  /// Leva o pedido a quem responde pelo token [r]: pergunta aqui ou, no
  /// mestre, manda para o jogador dono da ficha pelo estado da campanha.
  void _routeReaction(MapToken r, List<ReactionInfo> list, String event, MapToken subject, MapToken? source) {
    if (_reactsHere(r)) {
      unawaited(_askTriggeredReaction(r, list, event, subject));
      return;
    }
    if (!_isDm) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final pending = ((_campaign['reactions'] as List?) ?? const [])
        .whereType<Map>()
        .where((x) => now - ((x['at'] as num?) ?? 0) < 15000)
        .toList()
      ..add({
        'id': TableMap.newId(),
        'owner': _charOfTok(r)?.owner,
        'reactor': r.id,
        'event': event,
        'abilities': [for (final x in list) x.id],
        'subject': subject.id,
        'source': ?source?.id,
        'at': now,
      });
    _campaign['reactions'] = pending;
    _broadcastSoon();
  }

  /// Evento de reação que o jogador mandou (mestre oferece aos outros).
  void _reactionEventReceived(Map ev, String player) {
    MapToken? tok(Object? id) => _table.map.tokens.where((t) => t.id == id).firstOrNull;
    final subject = tok(ev['subject']);
    if (subject == null) return;
    final only = ev['only'] is List ? [for (final id in ev['only'] as List) ?tok(id)] : null;
    _reactionEvents({for (final e in (ev['events'] as List?) ?? const []) '$e'}, subject,
        source: tok(ev['source']), only: only, skipOwner: player);
  }

  /// Jogador: pedido de reação do mestre (estado da campanha).
  void _reactionOfferReceived(Map offer) {
    final r = _table.map.tokens.where((t) => t.id == offer['reactor']).firstOrNull;
    final subject = _table.map.tokens.where((t) => t.id == offer['subject']).firstOrNull;
    if (r == null || subject == null || !_reactionFree(r)) return;
    final ids = ((offer['abilities'] as List?) ?? const []).map((e) => '$e').toSet();
    final list = [for (final x in _reactionsOfToken(r)) if (ids.contains(x.id)) x];
    if (list.isEmpty) return;
    final source = _table.map.tokens.where((t) => t.id == offer['source']).firstOrNull;
    _routeReaction(r, list, '${offer['event']}', subject, source);
  }

  /// Pergunta (ou usa direto, se "sempre usar") a reação de [r].
  Future<void> _askTriggeredReaction(MapToken r, List<ReactionInfo> list, String event, MapToken subject) async {
    final state = _reactionStateOf(r);
    final s = context.strings;
    var chosen = list.where((x) => reactionMode(state, x.key) == 'auto').firstOrNull;
    if (chosen == null) {
      if (!mounted) return;
      chosen = await showDialog<ReactionInfo>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const TurnResourceIcon(kind: 'reaction', available: true, size: 36),
          title: Text(s.t('react.triggeredTitle', {'name': r.name})),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.t('react.ev.$event', {'name': subject.name}), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                for (final x in list)
                  Card(
                    child: ListTile(
                      title: Text(s.pick(x.ability['name'])),
                      subtitle: Text(
                        s.pick(x.ability['description'] ?? x.ability['text'] ?? x.ability['summary'] ?? ''),
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: FilledButton(onPressed: () => Navigator.pop(ctx, x), child: Text(s.t('react.use'))),
                    ),
                  ),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('react.letPass')))],
        ),
      );
    }
    if (chosen == null || !mounted || !_reactionFree(r)) return;
    _spendReaction(r);
    _log({
      'label': '${r.name} · ${s.t('react.used')}: ${s.pick(chosen.ability['name'])}',
      'expr': s.t('react.ev.$event', {'name': subject.name}),
      'total': '↺',
      'detail': s.pick(chosen.ability['description'] ?? chosen.ability['text'] ?? chosen.ability['summary'] ?? ''),
    });
    _table.save();
    _changed();
  }

  /// Depois de um ataque, magia ou habilidade de [by] contra [t]: gatilhos
  /// de quem foi alvo, dos aliados perto e de quem atacou.
  void _reactAfterHit(MapToken by, MapToken t, {Degree? attack, Degree? save, int damage = 0}) {
    final cb = _combatantOf(t);
    final hit = attack != null && attack.index >= Degree.success.index;
    final hurt = damage > 0 || hit;
    _reactionEvents({
      'targeted',
      if (attack != null) hit ? 'hit' : 'strikeMissed',
      if (attack == Degree.criticalSuccess) ...['crit', 'hit'],
      if (save != null) ...['saveAttempt', save.index >= Degree.success.index ? 'saveSuccess' : 'saveFail'],
      if (damage > 0) 'damaged',
      if (hurt) 'allyHit',
    }, t, source: by);
    // Quem atacou: acertou, crítico, derrubou o inimigo.
    final downed = damage > 0 && cb != null && (cb.hp <= 0 || (!_isDm && cb.hp - damage <= 0));
    _reactionEvents({
      if (hit) 'ownHit',
      if (attack == Degree.criticalSuccess) 'ownCrit',
      if (downed && _friendly(by) != _friendly(t)) 'foeDowned',
    }, by, source: t, only: [by]);
  }
}
