part of 'campaign_screen.dart';

/// Munição mágica elemental (José, 28/12): o efeito em volta do alvo roda
/// no mestre (mapa, gelo, empurrão e dano em área); o jogador só pede.
extension _CampaignAmmo on _CampaignScreenState {
  /// Acertou com munição elemental: aplica aqui (mestre) ou manda o pedido.
  void _requestAmmoFx(String element, MapToken from, MapToken t, String by) {
    final op = {'el': element, 'from': from.id, 'to': t.id, 'by': by};
    if (_isDm) {
      _ammoFx(op);
    } else {
      _pendingCombat.add({'ammoFx': op});
    }
  }

  /// Mestre: efeito da munição [op] (`el`, `from`, `to`, `by`).
  void _ammoFx(Map op) {
    final map = _table.map;
    MapToken? tok(Object? id) => map.tokens.where((x) => x.id == id).firstOrNull;
    final from = tok(op['from']), t = tok(op['to']);
    final el = '${op['el']}';
    if (from == null || t == null || !ammoElements.containsKey(el)) return;
    final s = context.strings;
    final by = '${op['by'] ?? from.name}';
    final source = s.t('ammo.fx.$el');
    final type = ammoElements[el]!.type;
    final lines = <String>[];

    // Dano em quem está perto do alvo (sem o alvo), com resistências.
    void splash(int radius, String dice) {
      for (final o in map.tokens) {
        if (o.id == t.id || o.isBlank) continue;
        if (_cellsBetween(t, o) > radius) continue;
        final cb = _combatantOf(o);
        if (cb == null) continue;
        final dealt = cb.adjustDamage(_roller.roll(dice).total, type);
        if (dealt > 0) _applyToTarget(o, cb, damage: dealt, by: by, source: source);
        _float(o, dealt > 0 ? '-$dealt' : s.t('dmgw.immune'), damageColor(type));
        lines.add('${o.name} $dealt');
      }
    }

    switch (el) {
      case 'fire':
        splash(1, '1d4');
      case 'electric':
        splash(2, '1d6');
      case 'ice':
        final cells = <int>[
          for (var y = t.y - 1; y <= t.y + t.footH; y++)
            for (var x = t.x - 1; x <= t.x + t.footW; x++)
              if (map.inside(x, y)) map.key(x, y),
        ];
        map.addFx('ice', cells, rounds: 2);
        lines.add(s.t('ammo.fx.iceCells', {'n': '${cells.length}'}));
      case 'acid':
        _ammoAcBreak(t, source);
        lines.add(s.t('ammo.fx.acidAc'));
      case 'sonic':
        final moved = _ammoPush(from, t);
        lines.add(s.t(moved ? 'ammo.fx.pushed' : 'ammo.fx.notPushed'));
    }
    _float(t, source, damageColor(type));
    _log({'label': '$by → ${t.name}', 'expr': source, 'total': '✦', 'detail': lines.join(' · ')});
    _table.save();
    _changed();
  }

  /// Acertou com munição do livro: o efeito roda no mestre (rolagens de
  /// salvaguarda, dano em área, persistente); o jogador só pede.
  void _requestBookAmmo(Attack atk, MapToken from, MapToken t, String by, {required bool crit}) {
    final op = {
      'id': atk.item['ammoBook'],
      'from': from.id,
      'to': t.id,
      'by': by,
      'crit': crit,
      'wDice': int.tryParse(RegExp(r'^(\d+)d').firstMatch(atk.damage)?[1] ?? '') ?? 1,
      'sniper': atk.traits.any((x) => x.toLowerCase() == 'sniper'),
    };
    if (_isDm) {
      _bookAmmoFx(op);
    } else {
      _pendingCombat.add({'bookAmmo': op});
    }
  }

  /// Mestre: aplica o efeito da munição do livro [op] no alvo e em volta.
  void _bookAmmoFx(Map op) {
    final map = _table.map;
    MapToken? tok(Object? id) => map.tokens.where((x) => x.id == id).firstOrNull;
    final from = tok(op['from']), t = tok(op['to']);
    final e = AmmoBook.byId(op['id']);
    final cb = t == null ? null : _combatantOf(t);
    if (from == null || t == null || cb == null || e == null || e['auto'] != true) return;
    final s = context.strings;
    final by = '${op['by'] ?? from.name}';
    final crit = op['crit'] == true;
    final source = s.pick(_ammoBookName(op['id']));
    final resolver = CombatResolver(roller: _roller);
    final lines = <String>[];
    List<Map> list(Object? v) => ((v as List?) ?? const []).whereType<Map>().toList();

    void hurt(MapToken o, String dice, String? type, {Degree? save, bool half = true}) {
      final ocb = _combatantOf(o);
      if (ocb == null) return;
      var n = _roller.roll(dice).total;
      if (save != null) n = saveDamage(n, save, halfOnSave: half);
      final dealt = ocb.adjustDamage(n, type);
      if (dealt > 0) _applyToTarget(o, ocb, damage: dealt, by: by, source: source);
      _float(o, dealt > 0 ? '-$dealt' : s.t('dmgw.immune'), damageColor(type ?? ''));
      lines.add('${o.name} $dealt ${_damageName(type)}');
    }

    // Condições do livro; com prazo, ficam marcadas no token para sair sozinhas.
    void condition(MapToken o, Map c, int? rounds) {
      final ocb = _combatantOf(o);
      final id = '${c['id']}';
      final def = _engine.conditionDef(id);
      if (ocb == null || def == null) return;
      final v = ((c['value'] as num?) ?? 1).toInt();
      ocb.addCondition(id, v);
      if (rounds != null && rounds > 0) o.lingering.add({'kind': 'cond', 'id': id, 'value': v, 'rounds': rounds, 'source': source});
      lines.add('${o.name}: ${s.pick(def['name'])}${v > 1 ? ' $v' : ''}${rounds == null ? '' : ' (${s.t('ammo.rounds', {'n': '$rounds'})})'}');
    }

    // Acelerador (SF2e): bônus pela distância, em dados da arma.
    if (e['distanceBonus'] == true) {
      final grid = (_engine.system.mapOf('movement')['gridSquare'] as num?)?.toDouble() ?? 1.5;
      final ft = _cellsBetween(from, t) * grid / 0.3;
      final dice = ((op['wDice'] as num?) ?? 1).toInt();
      final sniper = op['sniper'] == true;
      final bonus = ft > 120 ? dice * (sniper ? 3 : 2) : (ft > 60 ? dice * (sniper ? 2 : 1) : 0);
      if (bonus > 0) hurt(t, '$bonus', null);
    }
    if (e['splash'] is Map) {
      final sp = e['splash'] as Map;
      for (final o in map.tokens) {
        if (o.isBlank || _cellsBetween(t, o) > 1) continue;
        hurt(o, '${sp['dice']}', '${sp['type']}');
      }
    }
    for (final p in [...list(e['persistent']), if (crit) ...list(e['critPersistent'])]) {
      t.lingering.add({'kind': 'persistent', 'dice': '${p['dice']}', 'type': '${p['type']}', 'source': source});
      lines.add('${t.name}: ${s.t('ammo.persistent', {'d': '${p['dice']}', 't': _damageName('${p['type']}')})}');
    }
    for (final c in [...list(e['conditions']), if (crit) ...list(e['critConditions'])]) {
      condition(t, c, null);
    }
    // Salvaguarda do alvo: dano extra básico e condições pelo grau.
    if (e['save'] is Map) {
      final sv = e['save'] as Map;
      final res = resolver.save(cb, saveId: '${sv['type']}', dc: ((sv['dc'] as num?) ?? 15).toInt(), apply: false, cheat: _cheatVs(true, cb));
      lines.add('${cb.name}: ${res.total} vs ${s.t('combat.dc')} ${sv['dc']} · ${_degreeText(res.degree, save: true)}');
      if (sv['basic'] == true) {
        for (final x in list(e['extra'])) {
          hurt(t, '${x['dice']}', '${x['type']}', save: res.degree);
        }
      }
      final conds = switch (res.degree) {
        Degree.criticalFailure => list(sv['critFail']).isNotEmpty ? list(sv['critFail']) : list(sv['fail']),
        Degree.failure => list(sv['fail']),
        Degree.success => list(sv['success']),
        Degree.criticalSuccess => const <Map>[],
      };
      for (final c in conds) {
        condition(t, c, (sv['rounds'] as num?)?.toInt());
      }
      if (res.degree.index >= Degree.success.index) _logicSoon(t, 'saveSuccess', from);
    }
    // Explosão ou emanação em volta do alvo: cada um faz a salvaguarda.
    if (e['area'] is Map) {
      final a = e['area'] as Map;
      final sv = a['save'] as Map?;
      final rolled = _roller.roll('${a['dice']}').total;
      for (final o in [...map.tokens]) {
        if (o.isBlank || _cellsBetween(t, o) > ((a['radius'] as num?) ?? 1).toInt()) continue;
        if (o.id == t.id && a['includeTarget'] != true) continue;
        final ocb = _combatantOf(o);
        if (ocb == null) continue;
        var n = rolled;
        var tag = '';
        if (sv != null) {
          final r = resolver.save(ocb, saveId: '${sv['type']}', dc: ((sv['dc'] as num?) ?? 15).toInt(), apply: false, cheat: _cheatVs(true, ocb));
          n = saveDamage(rolled, r.degree);
          tag = ' (${_degreeText(r.degree, save: true)})';
        }
        final dealt = ocb.adjustDamage(n, '${a['type']}');
        if (dealt > 0) _applyToTarget(o, ocb, damage: dealt, by: by, source: source);
        _float(o, dealt > 0 ? '-$dealt' : s.t('dmgw.immune'), damageColor('${a['type']}'));
        lines.add('${o.name} $dealt ${_damageName('${a['type']}')}$tag');
      }
    }
    if (e['nonlethal'] == true) lines.add(s.t('cap.nonlethalTag'));
    if (lines.isEmpty) return;
    _log({'label': '$by → ${t.name}', 'expr': source, 'total': '✦', 'detail': lines.join('\n')});
    _table.save();
    _changed();
  }

  /// Nome da munição do livro pelo id (para o registro).
  Object _ammoBookName(Object? id) {
    for (final c in _visibleCharacters) {
      for (final i in c.inventory) {
        if ('${i['compendiumId'] ?? i['id']}' == '$id') return i['name'] ?? '$id';
      }
    }
    return '$id'.replaceAll('_', ' ');
  }

  /// Mestre, fim do turno de [t]: dano persistente (teste simples CD 15
  /// para acabar) e condições com prazo que vencem.
  void _lingeringTurnEnd(MapToken t) {
    if (t.lingering.isEmpty) return;
    final cb = _combatantOf(t);
    final s = context.strings;
    final lines = <String>[];
    for (final l in [...t.lingering]) {
      if (l['kind'] == 'persistent') {
        if (cb != null) {
          final dealt = cb.adjustDamage(_roller.roll('${l['dice']}').total, '${l['type']}');
          if (dealt > 0) _applyToTarget(t, cb, damage: dealt, by: '${l['source']}', source: '${l['source']}');
          _float(t, dealt > 0 ? '-$dealt' : s.t('dmgw.immune'), damageColor('${l['type']}'));
          final flat = _roller.roll('1d20').total;
          final ends = flat >= 15;
          if (ends) t.lingering.remove(l);
          lines.add('${l['source']}: $dealt ${_damageName('${l['type']}')} · ${s.t(ends ? 'ammo.persistEnds' : 'ammo.persistStays', {'n': '$flat'})}');
        } else {
          t.lingering.remove(l);
        }
      } else if (l['kind'] == 'cond') {
        final left = ((l['rounds'] as num?) ?? 1).toInt() - 1;
        if (left > 0) {
          l['rounds'] = left;
          continue;
        }
        t.lingering.remove(l);
        cb?.addCondition('${l['id']}', 0);
        final def = _engine.conditionDef('${l['id']}');
        lines.add('${l['source']}: ${s.t('ammo.condEnds', {'c': def == null ? '${l['id']}' : s.pick(def['name'])})}');
      }
    }
    if (lines.isEmpty) return;
    _log({'label': t.name, 'expr': s.t('ammo.lingering'), 'total': '✦', 'detail': lines.join('\n')});
    _table.save();
    _changed();
  }

  /// Casas entre os corpos de dois tokens (0 = encostados ou sobrepostos).
  int _cellsBetween(MapToken a, MapToken b) {
    int gap(int a0, int a1, int b0, int b1) => b0 > a1 ? b0 - a1 : (a0 > b1 ? a0 - b1 : 0);
    return max(gap(a.x, a.x + a.footW - 1, b.x, b.x + b.footW - 1), gap(a.y, a.y + a.footH - 1, b.y, b.y + b.footH - 1));
  }

  /// Ácido: −2 na CA por 2 rodadas (bônus do mestre que expira sozinho).
  void _ammoAcBreak(MapToken t, String source) {
    final round = ((_combatState?['round'] as num?) ?? 1).toInt();
    final fx = <String, dynamic>{
      'id': 'ammo-${DateTime.now().microsecondsSinceEpoch}',
      'name': source,
      'gm': true,
      'target': 'ac',
      'amount': -2,
      'effects': {
        'modifiers': [
          {'to': ['ac'], 'amount': -2},
        ],
      },
      'gmExpire': _combatState == null ? 'combat' : {'round': round, 'index': ((_combatState?['current'] as num?) ?? 0).toInt(), 'rounds': 2},
    };
    final ch = _charOfTok(t);
    if (ch != null) {
      ch.activeEffects.add(fx);
    } else if (t.creature != null) {
      ((t.creature!['gmBonus'] as List?) ?? (t.creature!['gmBonus'] = <dynamic>[])).add(fx);
    }
  }

  /// Sônica: empurra 1 casa para longe de quem atirou. Pode cair num abismo
  /// (sem voar) ou de uma altura (dano de queda). Devolve se andou.
  bool _ammoPush(MapToken from, MapToken t) {
    final map = _table.map;
    var dx = (t.x - from.x).sign, dy = (t.y - from.y).sign;
    if (dx == 0 && dy == 0) dx = 1;
    final nx = t.x + dx, ny = t.y + dy;
    if (!map.inside(nx, ny) || !map.inside(nx + t.footW - 1, ny + t.footH - 1)) return false;
    final busy = map.tokens.any((o) =>
        o.id != t.id && !o.isBlank && nx < o.x + o.footW && nx + t.footW > o.x && ny < o.y + o.footH && ny + t.footH > o.y);
    if (busy || map.stepBlocked(t.x, t.y, nx, ny)) return false;
    // Abismo não barra o empurrão (é aí que se cai); muro e móvel barram.
    final tile = map.tileAt(nx, ny);
    if (!(tile?.impassable ?? false) && !map.canEnter(nx, ny)) return false;
    final before = map.tokenLevel(t);
    t.x = nx;
    t.y = ny;
    t.elev = null;
    final flies = fliesNow(t, _charOfTok(t));
    if (!flies && map.deadlyAt(nx, ny)) {
      _table.fallCheck?.call(t);
    } else {
      final drop = before - map.tokenLevel(t);
      if (!flies && drop >= fallDamageLevels) _applyFall(t, drop);
    }
    return true;
  }
}
