part of 'campaign_screen.dart';

/// Gatilhos em andamento (um efeito que dispara outro não entra em laço).
int _logicDepth = 0;

/// Espera do gatilho "ao andar" por token (dispara quando o token para).
final _moveTimers = <String, Timer>{};

/// Habilidades com lógica na mesa (José, 24/12): ações ativas das criaturas
/// e NPCs (alvo, área, resistência, efeitos), matilha, auras no começo do
/// turno, gatilhos (acertar, crítico, sofrer dano, cair a 0 PV), cargas e
/// reações automáticas. Só o mestre resolve (as criaturas são dele).
extension _AbilityTable on _CampaignScreenState {
  /// Habilidades da criatura do token com a lógica pronta.
  List<(Map<String, dynamic>, Map<String, dynamic>)> _logicOf(MapToken t) {
    final cr = t.creature;
    if (cr == null || t.characterId != null) return const [];
    return [
      for (final a in Bestiary.abilitiesWithActions(widget.system.id, cr))
        if (a['logic'] is Map) (a, Map<String, dynamic>.from(a['logic'] as Map)),
    ];
  }

  bool _friendly(MapToken t) => t.isPlayer || t.attitude == 'friendly';

  /// Nível para os dados da lógica ({level}): da criatura ou da ficha.
  num _logicLevel(MapToken t) => (t.creature?['level'] as num?) ?? (t.characterId == null ? null : _charOfTok(t)?.level) ?? 1;

  /// Os filtros da lógica [l] deixam [t] ser afetado pela habilidade de
  /// [src]? (quem: alvo, quem usa, aliados, inimigos; tipo, grupo, nível e
  /// condições). Sem filtro: sempre.
  bool _logicAllows(MapToken src, MapToken t, Map l) {
    if (!hasLogicFilter(l)) return true;
    final cr = t.creature;
    final ch = t.characterId == null ? null : _charOfTok(t);
    return logicAffectsTarget(
      l,
      LogicTargetInfo(
        self: t.id == src.id,
        ally: _friendly(t) == _friendly(src),
        // Fichas de jogador contam como humanoides.
        type: creatureTypeOf(cr) ?? (ch != null ? 'humanoid' : null),
        group: cr?['group'] as String?,
        level: (cr?['level'] as num?) ?? ch?.level ?? 0,
        conditions: _condsOf(t),
      ),
    );
  }

  /// Turno atual ("rodada/vez") para os limites de uso.
  String get _turnKey => '${(_combatState?['round'] as num?) ?? 0}/${(_combatState?['current'] as num?) ?? 0}';

  /// Imunidades do alvo (texto), para precisão e afins.
  Set<String> _immunitiesOf(Combatant? cb) {
    if (cb is! CreatureCombatant) return const {};
    final v = cb.creature['immunities'];
    return {for (final e in (v is Map ? v.keys : (v is List ? v : const []))) '$e'.toLowerCase()};
  }

  /// Fatos do momento para os filtros da habilidade ("se...").
  Set<String> _logicFacts(MapToken src, MapToken? target, {bool? melee}) {
    final out = <String>{};
    final tcb = target == null ? null : _combatantOf(target);
    if (target != null && tcb != null) {
      final traits = {for (final t in ((target.creature?['traits'] as List?) ?? const [])) '$t'.toLowerCase()};
      if (!traits.any((t) => const {'construct', 'undead', 'constructo', 'morto-vivo'}.contains(t))) out.add('target.living');
      if (tcb.hp < tcb.maxHp) out.add('target.wounded');
      if (_condsOf(target).contains('off_guard')) out.add('target.offGuard');
      out.add(_friendly(target) != _friendly(src) ? 'target.enemy' : 'target.ally');
    }
    if (melee != null) out.add(melee ? 'strike.melee' : 'strike.ranged');
    final scb = _combatantOf(src);
    if (scb != null && scb.hp < scb.maxHp) out.add('self.wounded');
    final order = (_combatState?['order'] as List?) ?? const [];
    final cur = ((_combatState?['current'] as num?) ?? 0).toInt();
    if (cur < order.length && (order[cur] as Map)['tokenId'] == src.id) out.add('self.ownTurn');
    return out;
  }

  LogicActor _actorOf(MapToken t, MapToken self) {
    final cr = t.creature;
    final traits = (cr?['traits'] as List?) ?? const [];
    return LogicActor(
      id: t.id,
      x: t.x,
      y: t.y,
      size: t.footprint,
      type: cr == null ? 'pc' : '${cr['base'] ?? cr['id'] ?? (traits.isEmpty ? '' : traits.first)}',
      group: '${cr?['group'] ?? ''}',
      enemy: _friendly(t) != _friendly(self),
    );
  }

  Set<String> _condsOf(MapToken t) {
    final cb = _combatantOf(t);
    if (cb is CreatureCombatant) return {...((cb.creature['conditions'] as Map?) ?? const {}).keys.map((k) => '$k')};
    if (cb is CharacterCombatant) return {for (final c in cb.character.conditions) c.id};
    return const {};
  }

  /// Condição com valor (o jogador manda ao mestre).
  void _logicCondition(MapToken t, Combatant cb, String id, int value) {
    if (_engine.conditionDef(id) == null) return;
    if (_isDm) {
      final cur = cb is CreatureCombatant ? (((cb.creature['conditions'] as Map?)?[id] as num?) ?? 0).toInt() : 0;
      cb.addCondition(id, max(cur, value));
      if (cb is CharacterCombatant) _table.touchByDm(cb.character.id);
    } else {
      _pendingCombat.add({'tokenId': t.id, 'condition': id, 'value': value});
    }
  }

  /// Efeitos em [t] pelo resultado: [degree] null = automático (tudo pega);
  /// ataque acerta/crítico; resistência: dano pela regra básica, condições
  /// só na falha (falha crítica: +1). [totals] = dano já rolado por parte.
  List<String> _logicApply(MapToken src, MapToken t, Combatant cb, List<Map<String, dynamic>> effects,
      {Degree? degree, bool save = false, bool basic = true, List<int>? totals, required String source}) {
    final s = context.strings;
    final out = <String>[];
    final hit = degree == null || (save ? degree.index <= Degree.failure.index : degree.index >= Degree.success.index);
    final crit = degree != null && (save ? degree == Degree.criticalFailure : degree == Degree.criticalSuccess);
    var dmg = 0;
    var i = 0;
    String? firstType;
    final level = _logicLevel(src);
    final immune = _immunitiesOf(cb);
    for (final e in effects.where((e) => e['kind'] == 'damage')) {
      final rolled = totals != null && i < totals.length ? totals[i] : _roller.roll(resolveDice('${e['dice'] ?? '1d6'}', level)).total;
      i++;
      if (!damagePartApplies(e, crit: crit, immunities: immune)) continue;
      final type = '${e['type'] ?? ''}';
      firstType ??= type;
      // Só no crítico: entra uma vez, sem dobrar ((normal) × 2 + só crítico).
      final critOnly = e['critical'] == 'only';
      final noCrit = e['critical'] == 'none';
      final part = save && degree != null
          ? (critOnly ? rolled : saveDamage(rolled, degree, halfOnSave: basic))
          : (!hit ? 0 : (crit && !critOnly && !noCrit ? rolled * 2 : rolled));
      dmg += cb.adjustDamage(part, type.isEmpty ? null : type);
    }
    for (final e in effects.where((e) => e['kind'] == 'special' && e['id'] == 'dropTo1')) {
      if (hit && e.isNotEmpty) dmg = max(dmg, cb.hp - 1);
    }
    if (dmg > 0) {
      _applyToTarget(t, cb, damage: dmg, by: src.name, source: source, crit: crit);
      _float(t, '-$dmg', damageColor(firstType ?? ''));
      out.add('$dmg ${_damageName(firstType)}');
    }
    for (final e in effects) {
      switch (e['kind']) {
        case 'heal':
          if (!hit) break;
          final h = _roller.roll(resolveDice('${e['dice'] ?? '1d8'}', _logicLevel(src))).total;
          _applyToTarget(t, cb, heal: h);
          _float(t, '+$h', const Color(0xFF6FE38A));
          out.add('+$h ${s.t('combat.hp')}');
        case 'condition':
          if (!hit) break;
          final id = '${e['id'] ?? ''}';
          final v = ((e['value'] as num?) ?? 1).toInt() + (crit && save ? 1 : 0);
          final def = _engine.conditionDef(id);
          if (def == null) break;
          _logicCondition(t, cb, id, v);
          out.add('${s.pick(def['name'])}${def['valued'] == true ? ' $v' : ''}');
        case 'special':
          if (!hit) break;
          switch (e['id']) {
            case 'drain':
              final me = _combatantOf(src);
              if (me != null && dmg > 0) {
                _applyToTarget(src, me, heal: dmg);
                out.add(s.t('logic.sp.drainDone', {'n': '$dmg'}));
              }
            case 'push' || 'pull':
              final n = ((e['value'] as num?) ?? 1).toInt();
              final moved = _logicShove(src, t, e['id'] == 'pull' ? -n : n);
              out.add(s.t(e['id'] == 'pull' ? 'logic.sp.pullDone' : 'logic.sp.pushDone', {'n': '$moved'}));
            case 'recharge':
              src.creature?.remove('spent');
              out.add(s.t('logic.sp.rechargeDone'));
            case 'noMap':
              src.creature?['noMap'] = true;
              out.add(s.t('logic.sp.noMapDone'));
            case 'dropTo1':
              out.add(s.t('logic.sp.dropTo1'));
          }
      }
    }
    return out;
  }

  /// Efeitos em si mesmo (cura, bônus até o próximo turno, condição).
  List<String> _logicSelf(MapToken tok, List<Map<String, dynamic>> effects, String source) {
    final s = context.strings;
    final cb = _combatantOf(tok);
    if (cb == null) return const [];
    final out = <String>[];
    for (final e in effects) {
      switch (e['kind']) {
        case 'bonus' when e['stat'] == 'actions':
          // Ações extras: já neste turno, se for a vez dela; senão, no próximo.
          final v = ((e['value'] as num?) ?? 1).toInt();
          final cr = tok.creature;
          if (cr == null) break;
          if (_logicFacts(tok, null).contains('self.ownTurn')) {
            final used = (cr['actionsUsed'] as Map?) ?? (cr['actionsUsed'] = <String, dynamic>{});
            used['action'] = ((used['action'] as num?) ?? 0) - v;
          } else {
            cr['extraActions'] = ((cr['extraActions'] as num?) ?? 0) + v;
          }
          out.add(s.t('logic.extraActions', {'n': '$v'}));
        case 'bonus':
          final stat = '${e['stat'] ?? 'attack'}';
          final v = ((e['value'] as num?) ?? 1).toInt();
          final round = ((_combatState?['round'] as num?) ?? 1).toInt();
          final cr = tok.creature;
          if (cr != null) {
            ((cr['gmBonus'] as List?) ?? (cr['gmBonus'] = <dynamic>[])).add({
              'id': 'logic-${DateTime.now().microsecondsSinceEpoch}',
              'name': source,
              'gm': true,
              'target': switch (stat) { 'ac' || 'damage' || 'speed' => stat, _ => 'roll' },
              'amount': v,
              'gmExpire': {'round': round, 'index': ((_combatState?['current'] as num?) ?? 0).toInt()},
            });
          }
          out.add('${s.t('logic.stat.$stat')} +$v');
        case 'special' when selfSpecials.contains(e['id']):
          if (e['id'] == 'recharge') {
            tok.creature?.remove('spent');
            out.add(s.t('logic.sp.rechargeDone'));
          } else {
            tok.creature?['noMap'] = true;
            out.add(s.t('logic.sp.noMapDone'));
          }
        default:
          out.addAll(_logicApply(tok, tok, cb, [e], source: source));
      }
    }
    return out;
  }

  /// Ação ativa com lógica (botão da barra da criatura). O custo já foi
  /// gasto; [refund] devolve se a mira for cancelada.
  bool _logicAbility(MapToken tok, GrantedAction ga, VoidCallback refund) {
    final s = context.strings;
    final a = ga.action;
    final cr = tok.creature;
    final name = s.pick(ga.name);
    final label = '${tok.name} · $name';
    if (!_spendNpcSlot(tok, a)) {
      refund();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.t('npcSpell.noSlot'))));
      return true;
    }
    final effects = logicEffects(a);
    final check = '${a['check'] ?? 'auto'}';
    final target = '${a['target'] ?? 'single'}';
    final dc = ((a['dc'] as num?) ?? 10).toInt();
    final bonus = ((a['attackBonus'] as num?) ?? 0).toInt();
    final saveId = '${a['saveAttribute'] ?? 'reflex'}';
    final basic = a['halfOnSave'] != false;
    if (target == 'self') {
      final lines = _logicSelf(tok, effects, name);
      if (cr != null) markSpent(cr, ga);
      _log({'label': label, 'expr': s.t('logic.target.self'), 'total': '✦', 'detail': lines.join(' · ')});
      _table.save();
      _changed();
      if (!_isDm) _sendToHost();
      return true;
    }
    final area = target == 'area';
    final shape = '${a['shape'] ?? 'sphere'}';
    final resolver = CombatResolver(roller: _roller);
    _table.startTargeting(TargetRequest(
      actorTokenId: tok.id,
      label: label,
      rangeSquares: area ? ((a['range'] as num?) ?? 0).toInt() : max(1, ((a['range'] as num?) ?? 1).toInt()),
      areaRadius: area ? ((a['size'] as num?) ?? 2).toInt().clamp(1, 60) : 0,
      areaFromSelf: area && shape != 'sphere',
      areaShape: switch (shape) { 'cone' => 'cone', 'line' => 'line', _ => 'burst' },
      needsSight: !area,
      onCancel: refund,
      chance: (t) {
        final cb = _combatantOf(t);
        if (cb == null) return null;
        if (check == 'attack') return attackChance(bonus, cb.ac);
        if (check == 'save') return saveFailChance(cb.saveBonus(saveId), dc);
        return null;
      },
      chanceLabel: s.t(check == 'attack' ? 'target.hit' : 'target.fail'),
      onConfirm: (targets) {
        if (!mounted) return;
        // Área: o dano é rolado uma vez para todos.
        final shared = area ? [for (final e in effects.where((e) => e['kind'] == 'damage')) _roller.roll('${e['dice'] ?? '1d6'}').total] : null;
        final lines = <String>[];
        for (final t in targets) {
          final cb = _combatantOf(t);
          if (cb == null || !_logicAllows(tok, t, a)) continue;
          Degree? deg;
          var head = cb.name;
          if (check == 'attack') {
            final res = resolver.attack(cb, bonus: bonus, damage: '0', apply: false, cheat: _cheatVs(false, cb), mask: _house.flag('cheats', 'mask'));
            deg = res.degree;
            head = '${cb.name}: ${res.total} vs ${_acText(s, cb, 0)} · ${_degreeText(res.degree)}';
            if (!res.hit) _floatAttack(t, res.degree, 0, null);
          } else if (check == 'save') {
            final res = resolver.save(cb, saveId: saveId, dc: dc, apply: false, cheat: _cheatVs(false, cb), mask: _house.flag('cheats', 'mask'));
            deg = res.degree;
            head = '${cb.name}: ${res.total} vs ${s.t('combat.dc')} $dc · ${_degreeText(res.degree, save: true)}';
            if (res.degree.index >= Degree.success.index) _logicSoon(t, 'saveSuccess', tok);
          }
          _lastDealt = 0;
          final parts = _logicApply(tok, t, cb, effects, degree: deg, save: check == 'save', basic: basic, totals: shared, source: name);
          if (_lastDealt > 0) _notifyAttacked(t, tok.name, attackerId: tok.id);
          _reactAfterHit(tok, t, attack: check == 'attack' ? deg : null, save: check == 'save' ? deg : null, damage: _lastDealt);
          lines.add([head, ...parts].join(' · '));
        }
        if (cr != null) markSpent(cr, ga);
        _log({
          'label': label,
          'expr': switch (check) {
            'save' => '${s.t('logic.save.$saveId')} · ${s.t('combat.dc')} $dc',
            'attack' => '1d20${bonus >= 0 ? '+$bonus' : '$bonus'}',
            _ => s.t('logic.check.auto'),
          },
          'total': '✦',
          'detail': targets.isEmpty ? s.t('combat.noTargets') : lines.join('\n'),
        });
        _table.save();
        _changed();
        if (!_isDm) _sendToHost();
      },
    ));
    return true;
  }

  // ------------------------------------------------------------ Golpes

  /// Bônus das passivas na hora do golpe (matilha, sempre ativa, cargas
  /// completas): bônus no ataque, dados extras de dano e os nomes.
  (int, List<Map<String, dynamic>>, List<String>) _logicStrikeBonus(MapToken tok, MapToken target, {bool? melee}) {
    var atk = 0;
    final extra = <Map<String, dynamic>>[];
    final names = <String>[];
    final self = _actorOf(tok, tok);
    final tgt = _actorOf(target, tok);
    final others = [for (final o in _table.map.tokens) if (o.id != tok.id && !o.hidden && !o.isBlank) _actorOf(o, tok)];
    final conds = _condsOf(target);
    final facts = _logicFacts(tok, target, melee: melee);
    final level = _logicLevel(tok);
    for (final (a, l) in _logicOf(tok)) {
      if (!logicConditionsMet(l, facts) || !_logicAllows(tok, target, l)) continue;
      if (tok.creature != null && !limitAllows(tok.creature!, abilityId(a), l, turnKey: _turnKey, targetId: target.id)) continue;
      final pack = isPassive(l, 'pack') && packSatisfied(l, self: self, target: tgt, others: others, targetConditions: conds);
      final always = isPassive(l, 'always');
      if (!pack && !always) continue;
      var used = false;
      for (final e in logicEffects(l)) {
        if (e['kind'] == 'bonus' && e['stat'] == 'attack') {
          atk += ((e['value'] as num?) ?? 0).toInt();
          used = true;
        } else if (pack && e['kind'] == 'damage') {
          extra.add({...e, 'dice': resolveDice('${e['dice'] ?? '0'}', level), if (l['limit'] is Map) '_limit': abilityId(a)});
          used = true;
        } else if (pack && e['kind'] == 'bonus' && e['stat'] == 'damage') {
          extra.add({'kind': 'damage', 'dice': '${e['value'] ?? 1}', 'type': ''});
          used = true;
        }
      }
      if (used) names.add('${a['name']}');
    }
    // Auras contínuas de aliados (ex.: Aura de Coragem): bônus enquanto dentro.
    for (final o in _table.map.tokens) {
      if (o.hidden || o.isBlank) continue;
      for (final (a, l) in _logicOf(o)) {
        if (!isPassive(l, 'aura') || l['pulse'] != 'continuous') continue;
        final ally = _friendly(o) == _friendly(tok);
        if ((l['who'] ?? 'enemies') == 'allies' ? !ally : ally) continue;
        if (o.id == tok.id && l['includeSelf'] == false) continue;
        if (!_logicAllows(o, tok, l)) continue;
        if (logicDistance(_actorOf(tok, o), _actorOf(o, o)) > ((l['radius'] as num?) ?? 2).toInt()) continue;
        if (!logicConditionsMet(l, _logicFacts(tok, target, melee: melee))) continue;
        var used = false;
        for (final e in logicEffects(l)) {
          if (e['kind'] == 'bonus' && e['stat'] == 'attack') {
            atk += ((e['value'] as num?) ?? 0).toInt();
            used = true;
          } else if (e['kind'] == 'damage' || (e['kind'] == 'bonus' && e['stat'] == 'damage')) {
            extra.add(e['kind'] == 'damage' ? {...e, 'dice': resolveDice('${e['dice'] ?? '0'}', _logicLevel(o))} : {'kind': 'damage', 'dice': '${e['value'] ?? 1}', 'type': ''});
            used = true;
          }
        }
        if (used) names.add('${a['name']} (${o.name})');
      }
    }
    // Bônus de dano de habilidades ativas em si mesmo (até o próximo turno).
    final cr = tok.creature;
    final dmgBonus = cr == null ? 0 : creatureGmBonus(cr, 'damage');
    if (dmgBonus != 0) extra.add({'kind': 'damage', 'dice': '$dmgBonus', 'type': ''});
    // Cargas completas guardadas para o próximo acerto.
    final emp = (cr?['empowered'] as List?)?.whereType<Map>().toList() ?? const [];
    for (final e in emp) {
      if (e['kind'] == 'damage') extra.add(Map<String, dynamic>.from(e));
    }
    return (atk, extra, names);
  }

  /// Depois do golpe da criatura: gatilhos de acerto e crítico, cargas e
  /// o que estava guardado. Devolve as linhas para o registro.
  /// Empurra (n > 0) ou puxa (n < 0) [t] em relação a [src], casa a casa,
  /// parando em muro, terreno intransponível, borda ou outro token.
  /// Devolve quantas casas andou.
  int _logicShove(MapToken src, MapToken t, int n) {
    if (n == 0 || src.id == t.id) return 0;
    final map = _table.map;
    var dx = (t.x - src.x).sign, dy = (t.y - src.y).sign;
    if (dx == 0 && dy == 0) dx = 1;
    if (n < 0) {
      dx = -dx;
      dy = -dy;
    }
    var moved = 0;
    for (var i = 0; i < n.abs(); i++) {
      final nx = t.x + dx, ny = t.y + dy;
      final busy = map.tokens.any((o) => o.id != t.id && !o.isBlank && nx >= o.x && nx < o.x + o.footW && ny >= o.y && ny < o.y + o.footH);
      if (busy || !map.canEnter(nx, ny) || map.stepBlocked(t.x, t.y, nx, ny)) break;
      t.x = nx;
      t.y = ny;
      moved++;
    }
    if (moved > 0) _table.save();
    return moved;
  }

  /// Gatilhos de evento ([trig]: move, miss, spellHit, saveSuccess) em
  /// [tok]. Efeitos só em si viram bônus/cura nele; os outros vão em
  /// [other] (quem atacou, lançou a magia...). Devolve as linhas.
  List<String> _logicEventLines(MapToken tok, String trig, {MapToken? other}) {
    final cr = tok.creature;
    if (_logicDepth > 0 || !_isDm || cr == null) return const [];
    final out = <String>[];
    _logicDepth++;
    try {
      for (final (a, l) in _logicOf(tok)) {
        if (triggerOf(l) != trig) continue;
        final reaction = isReactionLogic(l);
        if (reaction && !_canReactCreature(tok)) continue;
        if (other != null && !logicConditionsMet(l, _logicFacts(tok, other))) continue;
        if (!limitAllows(cr, abilityId(a), l, turnKey: _turnKey, targetId: other?.id)) continue;
        final name = '${a['name']}';
        final fx = logicEffects(l);
        final selfOnly = l['target'] == 'self' ||
            fx.every((e) => e['kind'] == 'heal' || e['kind'] == 'bonus' || (e['kind'] == 'special' && selfSpecials.contains(e['id'])));
        final ocb = other == null ? null : _combatantOf(other);
        final List<String> r;
        if (selfOnly) {
          r = _logicSelf(tok, fx, name);
        } else if (other != null && ocb != null) {
          r = _logicTriggered(tok, other, ocb, l, name);
        } else {
          continue;
        }
        recordLimitUse(cr, abilityId(a), l, turnKey: _turnKey, targetId: other?.id);
        if (reaction) _useCreatureReaction(tok);
        out.add('$name: ${r.join(', ')}');
      }
    } finally {
      _logicDepth--;
    }
    return out;
  }

  /// "Ao andar": dispara uma vez por deslocamento, quando o token para
  /// (sem pausa de 0,7 s entre casas), não a cada casa.
  void _logicStepped(MapToken t) {
    if (!_isDm || t.creature == null || _logicOf(t).every((x) => triggerOf(x.$2) != 'move')) return;
    _moveTimers.remove(t.id)?.cancel();
    _moveTimers[t.id] = Timer(const Duration(milliseconds: 700), () {
      _moveTimers.remove(t.id);
      if (mounted) _logicEvent(t, 'move');
    });
  }

  /// Gatilho de evento depois do que está acontecendo agora (fora da
  /// resolução atual, para um gatilho não ser engolido pela trava de laço).
  void _logicSoon(MapToken t, String trig, MapToken? other) => Future.microtask(() {
        if (mounted) _logicEvent(t, trig, other: other);
      });

  /// [_logicEventLines] com registro e salvamento.
  void _logicEvent(MapToken tok, String trig, {MapToken? other}) {
    final lines = _logicEventLines(tok, trig, other: other);
    if (lines.isEmpty || !mounted) return;
    _log({'label': tok.name, 'expr': context.strings.t('logic.triggered'), 'total': '⚡', 'detail': lines.join('\n')});
    _table.save();
  }

  List<String> _logicAfterStrike(MapToken tok, MapToken t, Combatant cb, {required bool hit, required bool crit, required String source, bool? melee}) {
    if (_logicDepth > 0) return const [];
    if (!hit) return _logicEventLines(tok, 'miss', other: t);
    final s = context.strings;
    final cr = tok.creature;
    final out = <String>[];
    _logicDepth++;
    try {
      // Condições guardadas pelas cargas (o dano já entrou no golpe).
      final emp = (cr?['empowered'] as List?)?.whereType<Map>().toList() ?? const [];
      if (emp.isNotEmpty) {
        final rest = [for (final e in emp) if (e['kind'] != 'damage') Map<String, dynamic>.from(e)];
        if (rest.isNotEmpty) out.addAll(_logicApply(tok, t, cb, rest, source: source));
        cr?.remove('empowered');
      }
      final facts = _logicFacts(tok, t, melee: melee);
      for (final (a, l) in _logicOf(tok)) {
        final name = '${a['name']}';
        final trig = triggerOf(l);
        if ((trig == 'hit' || (trig == 'crit' && crit)) && logicConditionsMet(l, facts) && cr != null && limitAllows(cr, abilityId(a), l, turnKey: _turnKey, targetId: t.id)) {
          recordLimitUse(cr, abilityId(a), l, turnKey: _turnKey, targetId: t.id);
          out.add('$name: ${_logicTriggered(tok, t, cb, l, name, crit: crit).join(', ')}');
        }
        if (isPassive(l, 'charges') && (l['charges'] as Map?)?['gain'] == 'hit' && cr != null) {
          if (gainCharge(cr, abilityId(a), l)) {
            out.add('$name: ${_logicPayoff(tok, t, cb, l, name).join(', ')}');
          } else {
            out.add('$name: ${s.t('logic.chargeN', {'n': '${chargesOf(cr, abilityId(a))}', 'max': '${(l['charges'] as Map?)?['max'] ?? 3}'})}');
          }
        }
      }
    } finally {
      _logicDepth--;
    }
    return out;
  }

  /// Efeito de gatilho em [t]: com resistência quando a lógica pede.
  List<String> _logicTriggered(MapToken src, MapToken t, Combatant cb, Map l, String name, {String? key, bool crit = false}) {
    final s = context.strings;
    if (!_logicAllows(src, t, l)) return [s.t('logic.filtered')];
    final effects = logicEffects(l);
    final holder = src.creature;
    if (l['check'] == 'save') {
      final dc = ((l['dc'] as num?) ?? abilityDc(_logicLevel(src))).toInt();
      final saveId = '${l['save'] ?? 'fortitude'}';
      final res = CombatResolver(roller: _roller).save(cb, saveId: saveId, dc: dc, apply: false, cheat: _cheatVs(false, cb), mask: _house.flag('cheats', 'mask'));
      if (res.degree.index >= Degree.success.index) _logicSoon(t, 'saveSuccess', src);
      // Resistiu bem: fica imune a esta origem (ex.: 24 h).
      final immune = key != null && holder != null && immunityEarned(l, res.degree.index);
      if (immune) grantImmunity(holder, key, t.id);
      return [
        '${s.t('logic.save.$saveId')} ${res.total} vs ${s.t('combat.dc')} $dc · ${_degreeText(res.degree, save: true)}',
        ..._logicApply(src, t, cb, effects, degree: res.degree, save: true, basic: l['basic'] != false, source: name),
        if (immune) s.t('logic.immuneNow', {'h': '${(l['immunity'] as Map?)?['hours'] ?? 24}'}),
      ];
    }
    return _logicApply(src, t, cb, effects, degree: crit ? Degree.criticalSuccess : null, source: name);
  }

  /// Cargas completas: cura e bônus agora em si; dano e condições ficam
  /// para o próximo acerto (ou saem já em [t], se houver alvo).
  List<String> _logicPayoff(MapToken tok, MapToken? t, Combatant? cb, Map l, String name) {
    final s = context.strings;
    final self = [for (final e in logicEffects(l)) if (e['kind'] == 'heal' || e['kind'] == 'bonus' || (e['kind'] == 'special' && e['id'] == 'recharge')) e];
    final other = [for (final e in logicEffects(l)) if (!self.contains(e)) e];
    final out = <String>[s.t('logic.chargesFull'), if (self.isNotEmpty) ..._logicSelf(tok, self, name)];
    if (other.isEmpty) return out;
    if (t != null && cb != null) {
      out.addAll(_logicApply(tok, t, cb, other, source: name));
    } else {
      final cr = tok.creature;
      if (cr != null) cr['empowered'] = [...((cr['empowered'] as List?) ?? const []), ...other];
      out.add(s.t('logic.empowered'));
    }
    return out;
  }

  // --------------------------------------------------------- Sofrer dano

  /// A criatura sofreu dano: reações e passivas "ao sofrer dano", cargas e
  /// "ao cair a 0 PV" (Ferocidade, explosões).
  void _logicDamaged(CreatureCombatant cb, int damage, String? by) {
    if (_logicDepth > 0 || !_isDm || !mounted) return;
    final tok = _table.map.tokens.where((t) => t.id == cb.tokenId).firstOrNull;
    if (tok == null) return;
    final abilities = _logicOf(tok);
    if (abilities.isEmpty) return;
    final s = context.strings;
    final attacker = by == null ? null : _table.map.tokens.where((t) => t.name == by && t.id != tok.id).firstOrNull;
    final lines = <String>[];
    _logicDepth++;
    try {
      for (final (a, l) in abilities) {
        final name = '${a['name']}';
        final trig = triggerOf(l);
        final reaction = isReactionLogic(l);
        if (trig == 'zeroHp' && cb.hp <= 0) {
          if (reaction && !_canReactCreature(tok)) continue;
          if (logicEffects(l).any((e) => e['kind'] == 'special' && e['id'] == 'stayAt1')) {
            final uses = ((tok.creature!['ferocity'] as num?) ?? 0).toInt();
            if (uses >= 3) continue;
            tok.creature!['ferocity'] = uses + 1;
            tok.creature!['hpNow'] = 1;
            if (reaction) _useCreatureReaction(tok);
            lines.add('$name: ${s.t('logic.sp.stayAt1Done')}');
            continue;
          }
          // Explosão ao cair: área em volta.
          final radius = ((l['radius'] as num?) ?? 2).toInt();
          final hit = <String>[];
          for (final o in _table.map.tokens) {
            if (o.id == tok.id || o.hidden || o.isBlank) continue;
            if (logicDistance(_actorOf(o, tok), _actorOf(tok, tok)) > radius) continue;
            final ocb = _combatantOf(o);
            if (ocb == null) continue;
            hit.add('${ocb.name}: ${_logicTriggered(tok, o, ocb, l, name).join(', ')}');
          }
          lines.add('$name: ${hit.isEmpty ? s.t('combat.noTargets') : hit.join(' · ')}');
          continue;
        }
        if (trig == 'damaged' && cb.hp > 0) {
          if (reaction && !_canReactCreature(tok)) continue;
          final selfOnly = logicEffects(l).every((e) => e['kind'] == 'heal' || e['kind'] == 'bonus');
          if (selfOnly || l['target'] == 'self') {
            lines.add('$name: ${_logicSelf(tok, logicEffects(l), name).join(', ')}');
          } else if (attacker != null) {
            final acb = _combatantOf(attacker);
            if (acb == null) continue;
            lines.add('$name → ${acb.name}: ${_logicTriggered(tok, attacker, acb, l, name).join(', ')}');
          } else {
            continue;
          }
          if (reaction) _useCreatureReaction(tok);
        }
        if (isPassive(l, 'charges') && (l['charges'] as Map?)?['gain'] == 'damaged' && cb.hp > 0) {
          if (gainCharge(tok.creature!, abilityId(a), l)) lines.add('$name: ${_logicPayoff(tok, null, null, l, name).join(', ')}');
        }
      }
    } finally {
      _logicDepth--;
    }
    if (lines.isEmpty) return;
    _log({'label': tok.name, 'expr': s.t('logic.triggered'), 'total': '⚡', 'detail': lines.join('\n')});
  }

  bool _canReactCreature(MapToken tok) {
    final used = (((tok.creature?['actionsUsed'] as Map?)?['reaction'] as num?) ?? 0).toInt();
    return used < _reactionsPerTurn;
  }

  void _useCreatureReaction(MapToken tok) {
    final cr = tok.creature;
    if (cr == null) return;
    final used = (cr['actionsUsed'] as Map?) == null ? <String, dynamic>{} : Map<String, dynamic>.from(cr['actionsUsed'] as Map);
    used['reaction'] = ((used['reaction'] as num?) ?? 0).toInt() + 1;
    cr['actionsUsed'] = used;
  }

  // ------------------------------------------------------ Começo do turno

  /// Começo do turno de [t]: auras das criaturas em volta (inimigas de [t]),
  /// gatilhos "no começo do turno" e cargas por turno da própria criatura.
  void _logicTurnStart(MapToken t, {bool end = false}) {
    if (!_isDm || !mounted || _logicDepth > 0) return;
    final s = context.strings;
    final lines = <String>[];
    _logicDepth++;
    try {
      final cb = _combatantOf(t);
      // Auras de quem está em volta.
      for (final o in _table.map.tokens) {
        if (o.id == t.id || o.hidden || cb == null) continue;
        for (final (a, l) in _logicOf(o)) {
          if (!isPassive(l, 'aura')) continue;
          // Pulso no começo (padrão) ou no fim do turno; contínua não rola.
          final pulse = '${l['pulse'] ?? 'turnStart'}';
          if (pulse == 'continuous' || (pulse == 'turnEnd') != end) continue;
          final enemy = _friendly(o) != _friendly(t);
          if ((l['who'] ?? 'enemies') == 'enemies' ? !enemy : enemy) continue;
          if (logicDistance(_actorOf(t, o), _actorOf(o, o)) > ((l['radius'] as num?) ?? 2).toInt()) continue;
          if (!logicConditionsMet(l, _logicFacts(o, t)) || !_logicAllows(o, t, l)) continue;
          final key = abilityId(a);
          if (isImmuneTo(o.creature!, key, t.id)) continue;
          final onlyConds = logicEffects(l).every((e) => e['kind'] == 'condition');
          final done = ((o.creature!['auraDone'] as Map?)?[key] as List?) ?? const [];
          // Aura só de condição (Presença Aterradora): uma vez por alvo.
          if (onlyConds && done.contains(t.id)) continue;
          if (onlyConds) {
            o.creature!['auraDone'] = {...((o.creature!['auraDone'] as Map?) ?? const {}), key: [...done, t.id]};
          }
          lines.add('${a['name']} (${o.name}) → ${cb.name}: ${_logicTriggered(o, t, cb, l, '${a['name']}', key: key).join(', ')}');
        }
      }
      // A própria criatura.
      final cr = t.creature;
      if (cr != null) {
        for (final (a, l) in _logicOf(t)) {
          final name = '${a['name']}';
          if (triggerOf(l) == (end ? 'turnEnd' : 'turnStart')) lines.add('$name: ${_logicSelf(t, logicEffects(l), name).join(', ')}');
          if (!end && isPassive(l, 'charges') && (l['charges'] as Map?)?['gain'] == 'turn') {
            if (gainCharge(cr, abilityId(a), l)) {
              lines.add('$name: ${_logicPayoff(t, null, null, l, name).join(', ')}');
            } else {
              lines.add('$name: ${s.t('logic.chargeN', {'n': '${chargesOf(cr, abilityId(a))}', 'max': '${(l['charges'] as Map?)?['max'] ?? 3}'})}');
            }
          }
        }
      }
    } finally {
      _logicDepth--;
    }
    if (lines.isEmpty) return;
    _log({'label': t.name, 'expr': s.t(end ? 'logic.turnEnd' : 'logic.turnStart'), 'total': '⚡', 'detail': lines.join('\n')});
    _table.save();
    _changed();
  }

  // -------------------------------------------------------- Magias de NPC

  /// Magia de NPC com espaço: gasta um espaço do grau (truques não gastam).
  bool _spendNpcSlot(MapToken tok, Map a) {
    final rank = (a['slotRank'] as num?)?.toInt();
    final cr = tok.creature;
    if (rank == null || rank <= 0 || cr == null) return true;
    final left = npcSlotsLeft(cr, rank);
    if (left <= 0) return false;
    final used = Map<String, dynamic>.from((cr['slotsUsed'] as Map?) ?? const {});
    used['$rank'] = ((used['$rank'] as num?) ?? 0).toInt() + 1;
    cr['slotsUsed'] = used;
    return true;
  }
}
