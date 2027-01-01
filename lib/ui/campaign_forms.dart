part of 'campaign_screen.dart';

/// Disfarces, transformações, invocações e companheiros na mesa (José,
/// 30/12). As regras ficam em rules/forms_summons.dart. A forma fica na
/// ficha (vai do jogador para o mestre como o resto da ficha); o token
/// invocado é criado pelo mestre (o jogador pede, como ao soltar um item).
extension _CampaignForms on _CampaignScreenState {
  /// Grau efetivo da magia: o espaço usado; foco e truque sobem com o nível.
  int _castRank(Character c, Map sp, int? slotLevel) {
    final base = (sp['level'] as num?)?.toInt() ?? 1;
    final auto = sp['focus'] == true || base == 0 ? (c.level + 1) ~/ 2 : 0;
    return max(max(slotLevel ?? base, base), auto);
  }

  /// Magia de forma ou invocação: abre o seletor e trata a magia. Devolve
  /// true se a magia era uma delas (a mesa não mira).
  bool _formSpell(Character c, Map<String, dynamic> sp, int? slotLevel, VoidCallback? refund) {
    final sid = '${sp['id'] ?? ''}';
    if (disguiseSpellIds.contains(sid)) {
      unawaited(_pickDisguise(c, sp, refund));
      return true;
    }
    final rank = _castRank(c, sp, slotLevel);
    if (summonTraits.containsKey(sid)) {
      unawaited(_pickSummon(c, sp, rank, refund));
      return true;
    }
    if (formTraits.containsKey(sid)) {
      unawaited(_pickForm(c, sp, rank, refund));
      return true;
    }
    return false;
  }

  RadialOption<Map<String, dynamic>> _creatureOption(Map<String, dynamic> cr) {
    final s = context.strings;
    final strikes = creatureStrikes(cr, unarmedName: s.t('bar.unarmed'));
    return RadialOption(
      cr,
      name: '${Bestiary.nameOf(cr)} (${s.t('sheet.level', {'n': '${cr['level']}'})})',
      description: [
        '${s.t('bestiary.hp')} ${cr['hp']} · CA ${cr['ac']} · ${cr['speed'] ?? ''}',
        for (final st in strikes.take(3)) '${st['name']} +${st['bonus']} (${st['damage']})',
      ].join('\n'),
      image: creatureArtFor(widget.system.id, cr),
      icon: Icons.pets,
    );
  }

  void _noCreatures(VoidCallback? refund) {
    refund?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('summon.none'))));
  }

  // ------------------------------------------------------------ Disfarce

  Future<void> _pickDisguise(Character c, Map<String, dynamic> sp, VoidCallback? refund) async {
    final s = context.strings;
    final assets = await AncestryImages.assets();
    if (!mounted) return;
    final options = <RadialOption<Map<String, dynamic>>>[];
    for (final a in _engine.ancestries) {
      final imgs = AncestryImages.imagesFor(widget.system.id, a, assets);
      if (imgs.isEmpty) continue;
      options.add(RadialOption(a, name: a['name'], description: a['summary'] ?? a['description'], image: imgs.first.$1));
    }
    options.sort((a, b) => s.pick(a.name).compareTo(s.pick(b.name)));
    final pick = options.isEmpty
        ? null
        : await showRadialPicker<Map<String, dynamic>>(context, title: s.t('form.disguiseTitle'), options: options, keyPrefix: 'disguise');
    if (pick == null || !mounted) {
      refund?.call();
      return;
    }
    final img = AncestryImages.imagesFor(widget.system.id, pick, assets).firstOrNull?.$1;
    c.form = {
      'kind': 'disguise',
      'ancestry': pick['id'],
      'name': pick['name'],
      'image': ?img,
      'rounds': formRounds(sp['duration']),
      'spell': sp['id'],
    };
    if (_engine.conditionDef('disguised') != null) _engine.setConditionValue(c, 'disguised', 1);
    _log({'label': '${c.name} · ${s.pick(sp['name'])}', 'expr': s.t('form.disguisedAs', {'name': s.pick(pick['name'])}), 'total': '🎭', 'detail': ''});
    _formChanged(c);
  }

  // ------------------------------------------------------------ Rede de Vitalidade

  /// Transferir Vitalidade (Místico do SF2e; José, 30/12): o místico ou um
  /// aliado com token no mapa recebe até o limite da ação, tirado da rede.
  Future<void> _transferVitality(Character c, VoidCallback? refund) async {
    final s = context.strings;
    final me = _tokenOf(c);
    final allies = [
      ?me,
      for (final t in _table.map.tokens)
        if (t.id != me?.id && (t.characterId != null || t.creature?['summoner'] == c.id) && _combatantOf(t) != null) t,
    ];
    final top = min(transferCap(c), vitalityLeft(c));
    if (allies.isEmpty || top <= 0) {
      refund?.call();
      return;
    }
    var target = allies.first;
    var amount = top.toDouble();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          scrollable: true,
          title: Text(s.t('vit.title')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('vit.pool', {'n': '${vitalityLeft(c)}', 'max': '${vitalityMax(c)}'}), style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in allies)
                ChoiceChip(
                  key: ValueKey('vit-target-${t.id}'),
                  label: Text(t.id == me?.id ? s.t('vit.self') : t.name),
                  selected: target.id == t.id,
                  onSelected: (_) => setLocal(() => target = t),
                ),
            ]),
            const SizedBox(height: 8),
            Text(s.t('vit.amount', {'n': '${amount.round()}'})),
            if (top > 1)
              Slider(key: const ValueKey('vit-amount'), min: 1, max: top.toDouble(), divisions: top - 1, value: amount, onChanged: (v) => setLocal(() => amount = v)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
            FilledButton(key: const ValueKey('vit-ok'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('vit.confirm'))),
          ],
        ),
      ),
    );
    final cb = _combatantOf(target);
    if (ok != true || !mounted || cb == null) {
      refund?.call();
      return;
    }
    final n = spendVitality(c, amount.round());
    _applyToTarget(target, cb, heal: n);
    _log({'label': '${c.name} · ${s.t('vit.title')}', 'expr': s.t('vit.done', {'name': target.id == me?.id ? c.name : target.name}), 'total': '+$n', 'detail': ''});
    _changed();
    if (!_isDm) _sendToHost();
  }

  // ------------------------------------------------------------ Mudar de Forma

  /// Mudar de Forma da ancestralidade (kitsune, tanuki...; José, 30/12): a
  /// forma natural ou uma das formas da ancestralidade. Muda a arte do token
  /// e marca a forma na ficha; os efeitos de cada forma seguem no texto.
  Future<void> _pickShape(Character c, VoidCallback? refund) async {
    final s = context.strings;
    final forms = _engine.changeShapeForms(c);
    final assets = await AncestryImages.assets();
    final animals = forms.any((f) => shapeAnimal('${f['id']}') != null) ? (await Bestiary.load(widget.system.id)).creatures : const <Map<String, dynamic>>[];
    if (!mounted) return;
    String? ancestryArt(String? id) {
      final a = _engine.ancestries.where((x) => x['id'] == id).firstOrNull;
      return a == null ? null : AncestryImages.imagesFor(widget.system.id, a, assets).firstOrNull?.$1;
    }

    String? animalArt(String key) {
      final cr = animals.where((x) => originalText(x['name']).toLowerCase() == key).firstOrNull ??
          animals.where((x) => originalText(x['name']).toLowerCase().contains(key)).firstOrNull;
      return cr == null ? null : creatureArtFor(widget.system.id, cr);
    }

    final current = c.form?['kind'] == 'shape' ? '${c.form!['shape']}' : null;
    final options = <RadialOption<Map<String, dynamic>>>[
      if (current != null) RadialOption(const {'id': 'natural'}, name: s.t('form.natural'), image: ancestryArt(c.ancestryId), icon: Icons.undo),
      for (final f in forms)
        if ('${f['id']}' != current)
          RadialOption(f,
              name: f['label'] ?? f['id'],
              // Imagem que o jogador escolheu para a forma (José, 31/12) ou a arte padrão.
              image: c.formImages['${f['id']}'] ?? switch (shapeAnimal('${f['id']}')) {
                final key? => animalArt(key),
                // Humanoide sem os traços da ancestralidade: arte de humano.
                _ when const {'tailless', 'humanoid', 'human'}.contains(f['id']) => ancestryArt('human'),
                _ => ancestryArt(c.ancestryId),
              },
              icon: Icons.change_circle_outlined),
    ];
    final pick = options.length == 1
        ? options.first.value
        : await showRadialPicker<Map<String, dynamic>>(context, title: s.t('form.shapeTitle'), options: options, keyPrefix: 'shape');
    if (pick == null || !mounted) {
      refund?.call();
      return;
    }
    if (pick['id'] == 'natural') {
      endForm(c);
      _log({'label': c.name, 'expr': s.t('form.ended'), 'total': '🦊', 'detail': ''});
    } else {
      final opt = options.firstWhere((o) => identical(o.value, pick));
      c.form = {'kind': 'shape', 'shape': '${pick['id']}', 'name': pick['label'] ?? pick['id'], 'image': ?opt.image};
      _log({'label': c.name, 'expr': s.t('form.shapeTo', {'name': s.pick(pick['label'] ?? pick['id'])}), 'total': '🦊', 'detail': ''});
    }
    _formChanged(c);
  }

  // ------------------------------------------------------------ Transformação

  Future<void> _pickForm(Character c, Map<String, dynamic> sp, int rank, VoidCallback? refund) async {
    final s = context.strings;
    final sid = '${sp['id']}';
    final all = (await Bestiary.load(widget.system.id)).creatures;
    if (!mounted) return;
    final list = creaturesFor(all, formTraits[sid]!, formMaxLevel(sid, rank));
    if (list.isEmpty) return _noCreatures(refund);
    final pick = await showRadialPicker<Map<String, dynamic>>(context,
        title: s.pick(sp['name']), options: [for (final cr in list) _creatureOption(cr)], keyPrefix: 'form');
    if (pick == null || !mounted) {
      refund?.call();
      return;
    }
    c.form = {
      'kind': 'transform',
      'creature': Map<String, dynamic>.from(pick),
      'name': pick['name'],
      'image': ?creatureArtFor(widget.system.id, pick),
      'size': pick['size'],
      'rounds': formRounds(sp['duration']),
      'spell': sid,
    };
    _log({'label': '${c.name} · ${s.pick(sp['name'])}', 'expr': s.t('form.turnedInto', {'name': Bestiary.nameOf(pick)}), 'total': '🐾', 'detail': ''});
    _formChanged(c);
  }

  /// Fim da forma pela hotbar (Desfazer disfarce / Dispensar forma).
  void _endFormOf(Character c) {
    final f = c.form;
    if (f == null) return;
    endForm(c);
    _log({'label': c.name, 'expr': context.tr('form.ended'), 'total': f['kind'] == 'disguise' ? '🎭' : '🐾', 'detail': ''});
    _formChanged(c);
  }

  /// Forma mudou: o mestre ajusta o tamanho do token; o jogador manda a ficha.
  void _formChanged(Character c) {
    _syncFormToken(c);
    _changed();
    if (!_isDm) _sendToHost();
  }

  /// Mestre: o token do personagem ocupa o tamanho da forma (ou volta ao seu).
  void _syncFormToken(Character c) {
    if (!_isDm) return;
    final f = c.form;
    final size = f?['kind'] == 'transform' ? '${f!['size'] ?? 'medium'}' : null;
    for (final m in _table.maps) {
      for (final t in m.tokens.where((t) => t.characterId == c.id)) {
        if (t.formSize != size) {
          t.formSize = size;
          m.layersChanged();
        }
      }
    }
  }

  // ------------------------------------------------------------ Invocação

  Future<void> _pickSummon(Character c, Map<String, dynamic> sp, int rank, VoidCallback? refund) async {
    final s = context.strings;
    final sid = '${sp['id']}';
    final all = (await Bestiary.load(widget.system.id)).creatures;
    if (!mounted) return;
    final list = creaturesFor(all, summonTraits[sid]!, summonMaxLevel(rank));
    if (list.isEmpty) return _noCreatures(refund);
    // Uma opção só: vai direto; mais de uma: o seletor no centro.
    final pick = list.length == 1
        ? list.first
        : await showRadialPicker<Map<String, dynamic>>(context,
            title: s.pick(sp['name']), options: [for (final cr in list) _creatureOption(cr)], keyPrefix: 'summon');
    if (pick == null || !mounted) {
      refund?.call();
      return;
    }
    _requestSummon(c, pick, key: 'spell:$sid', rounds: formRounds(sp['duration']), range: 6, label: s.pick(sp['name']), refund: refund);
  }

  /// Ação especial do companheiro (familiar, companhia animal, drone).
  void _summonCompanion(Character c, Map<String, dynamic> comp) {
    final cr = liveCompanion(_engine, c, comp);
    if (cr == null) return;
    _requestSummon(c, cr, key: 'companion:${comp['id']}', rounds: null, range: 1, label: '${comp['name'] ?? Bestiary.nameOf(cr)}', name: '${comp['name'] ?? ''}');
  }

  /// Quem invoca escolhe a casa no mapa (José, 31/12): a mesa mostra o
  /// alcance e um quadrado do tamanho da criatura; o primeiro clique
  /// posiciona e o segundo confirma. Sem o token na mesa à vista, o mestre
  /// põe na casa livre mais perto (como antes).
  void _requestSummon(Character c, Map<String, dynamic> cr,
      {required String key, required int? rounds, required int range, required String label, String name = '', VoidCallback? refund}) {
    final op = {'char': c.id, 'key': key, 'creature': cr, 'rounds': ?rounds, 'range': range, 'label': label, if (name.isNotEmpty) 'name': name};
    final tok = _tokenOf(c);
    if (tok == null) return _sendSummon(op);
    final probe = MapToken(id: '', name: '', x: 0, y: 0, size: '${cr['size'] ?? 'medium'}');
    _table.startTargeting(TargetRequest(
      actorTokenId: tok.id,
      label: context.tr('summon.pickSpot', {'name': label}),
      rangeSquares: range,
      areaRadius: probe.footprint,
      areaShape: 'square',
      onCancel: refund,
      onAreaCells: (cells) {
        if (cells.isEmpty) return;
        final w = _table.map.width;
        final pts = [for (final k in cells) Point(k % w, k ~/ w)];
        op['x'] = pts.map((p) => p.x).reduce(min);
        op['y'] = pts.map((p) => p.y).reduce(min);
      },
      onConfirm: (_) => _sendSummon(op),
    ));
  }

  void _sendSummon(Map<String, dynamic> op) {
    if (_isDm) {
      _placeSummon(op, by: 'DM');
    } else {
      _pendingCombat.add({'summon': op});
      _sendToHost();
    }
  }

  /// Mestre: cria o token invocado perto de quem invocou (até [range] casas),
  /// dispensando a invocação anterior da mesma fonte (limite).
  void _placeSummon(Map op, {required String by}) {
    final c = _characters.where((x) => x.id == op['char']).firstOrNull;
    final cr = op['creature'];
    if (c == null || cr is! Map || (by != 'DM' && c.owner != by)) return;
    final map = _table.maps.where((m) => m.tokens.any((t) => t.characterId == c.id)).firstOrNull;
    final me = map?.tokens.where((t) => t.characterId == c.id).firstOrNull;
    if (map == null || me == null) {
      if (by == 'DM' && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('summon.noToken'))));
      }
      return;
    }
    final key = '${op['key']}';
    map.tokens.removeWhere((t) => t.creature?['summoner'] == c.id && t.creature?['summonKey'] == key);
    final range = ((op['range'] as num?) ?? 6).toInt().clamp(1, 12);
    final size = '${cr['size'] ?? 'medium'}';
    final probe = MapToken(id: '', name: '', x: 0, y: 0, size: size);
    final f0 = probe.footprint;
    bool free(int x, int y) =>
        x >= 0 && y >= 0 && x + f0 <= map.width && y + f0 <= map.height && map.canEnter(x, y, size: probe.sizeCategory) && !map.tokens.any((t) => t.overlaps(x, y, f0, f0));
    // Casa escolhida por quem invocou, se ainda estiver livre e no alcance.
    final ox = (op['x'] as num?)?.toInt(), oy = (op['y'] as num?)?.toInt();
    Point<int>? spot = ox != null && oy != null && free(ox, oy) && map.gapToCell(me, ox, oy) <= range ? Point(ox, oy) : null;
    for (var r = 1; r <= range && spot == null; r++) {
      for (var dy = -r; dy <= r && spot == null; dy++) {
        for (var dx = -r; dx <= r; dx++) {
          if (max(dx.abs(), dy.abs()) != r) continue;
          final x = me.x + dx, y = me.y + dy;
          final f = probe.footprint;
          if (x < 0 || y < 0 || x + f > map.width || y + f > map.height) continue;
          if (!map.canEnter(x, y, size: probe.sizeCategory)) continue;
          if (map.tokens.any((t) => t.overlaps(x, y, f, f))) continue;
          spot = Point(x, y);
          break;
        }
      }
    }
    if (spot == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('table.noSpace'))));
      return;
    }
    final base = Bestiary.nameOf(Map<String, dynamic>.from(cr));
    final custom = '${op['name'] ?? ''}';
    map.tokens.add(MapToken(
      id: TableMap.newId(),
      name: custom.isNotEmpty ? custom : '$base (${c.name})',
      x: spot.x,
      y: spot.y,
      disposition: 'friendly',
      color: 0xFF3E7C59,
      creature: {
        ...Map<String, dynamic>.from(cr),
        'hpNow': cr['hpNow'] ?? cr['hp'],
        'summoner': c.id,
        'summonKey': key,
        'summonRounds': ?op['rounds'],
        // Lacaio: 2 ações por turno, cada uma gasta uma de quem comanda.
        'actionsUsed': <String, dynamic>{'action': 1},
      },
    ));
    map.layersChanged();
    _log({'label': c.name, 'expr': context.tr('summon.done', {'name': custom.isNotEmpty ? custom : base}), 'total': '✨', 'detail': '${op['label'] ?? ''}'});
    _table.save();
    _changed();
  }

  /// Dispensar uma invocação (quem invocou ou o mestre).
  void _dismissSummon(String tokenId, {required String by}) {
    for (final m in _table.maps) {
      final t = m.tokens.where((t) => t.id == tokenId).firstOrNull;
      final owner = _characters.where((c) => c.id == t?.creature?['summoner']).firstOrNull;
      if (t == null || owner == null || (by != 'DM' && owner.owner != by)) continue;
      m.tokens.remove(t);
      m.layersChanged();
      _log({'label': owner.name, 'expr': context.tr('summon.dismissed', {'name': t.name}), 'total': '✨', 'detail': ''});
      _table.save();
      _changed();
    }
  }

  void _requestDismiss(MapToken t) {
    if (_isDm) {
      _dismissSummon(t.id, by: 'DM');
    } else {
      _pendingCombat.add({'dismissSummon': t.id});
      _sendToHost();
    }
  }

  /// Personagem que comanda o token invocado (null = não é invocação).
  Character? _summonerOf(MapToken? t) {
    final id = t?.creature?['summoner'];
    return id == null ? null : _characters.where((c) => c.id == id).firstOrNull;
  }

  // ------------------------------------------------------------ Turnos

  /// Começo do turno de quem invocou: as invocações dele recebem 2 ações.
  void _summonsTurnStart(MapToken t) {
    final c = _characters.where((x) => x.id == t.characterId).firstOrNull;
    if (c == null) return;
    // Rede de Vitalidade: recarrega no começo de cada turno em combate.
    if (_mode == TableMode.combat && hasVitalityNetwork(_engine, c) && regainVitality(c, vitalityTurnRegain(_engine, c))) _changed();
    for (final s in _table.map.tokens.where((x) => x.creature?['summoner'] == c.id)) {
      s.creature!['actionsUsed'] = <String, dynamic>{'action': 1};
    }
  }

  /// Fim do turno: a forma e as invocações perdem uma rodada.
  void _formsTurnEnd(MapToken t) {
    final c = _characters.where((x) => x.id == t.characterId).firstOrNull;
    if (c == null) return;
    _tickRound(c);
  }

  /// Uma rodada para o personagem [c]: forma e invocações com duração. Na
  /// exploração as invocações não correm (José, 30/12): só turnos e combate.
  void _tickRound(Character c, {bool summons = true}) {
    final s = context.strings;
    final had = c.form;
    if (tickForm(c)) {
      _log({'label': c.name, 'expr': s.t('form.ended'), 'total': had?['kind'] == 'disguise' ? '🎭' : '🐾', 'detail': ''});
      _syncFormToken(c);
      _changed();
    }
    if (!summons) return;
    for (final m in _table.maps) {
      final gone = <MapToken>[];
      for (final t in m.tokens.where((x) => x.creature?['summoner'] == c.id && x.creature?['summonRounds'] != null)) {
        final left = ((t.creature!['summonRounds'] as num?) ?? 0).toInt() - 1;
        if (left > 0) {
          t.creature!['summonRounds'] = left;
        } else {
          gone.add(t);
        }
      }
      for (final t in gone) {
        m.tokens.remove(t);
        _log({'label': c.name, 'expr': s.t('summon.ended', {'name': t.name}), 'total': '✨', 'detail': ''});
      }
      if (gone.isNotEmpty) {
        m.layersChanged();
        _table.save();
        _changed();
      }
    }
  }

  /// Exploração: a cada 6 s (uma rodada), as durações correm.
  void _formsClockTick() {
    if (!_isDm || _mode != TableMode.exploration) return;
    for (final c in _characters.where((c) => c.form?['rounds'] != null)) {
      _tickRound(c, summons: false);
    }
  }
}
