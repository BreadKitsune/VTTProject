part of 'new_character_dialog.dart';

/// Etapas do assistente quando o sistema tem catálogos do compêndio (SF2e):
/// ancestralidade, antecedente, classe, atributos, perícias, talentos e o
/// resumo final. Tudo lê e grava o rascunho `_b`; a ficha provisória é
/// recalculada do zero a cada mudança (`_built`).
extension _CatalogSteps on _NewCharacterDialogState {
  Map<String, dynamic> get _choicesB => (_b['choices'] as Map<String, dynamic>?) ?? (_b['choices'] = <String, dynamic>{});

  /// Muda o rascunho. Mexer numa etapa anterior desfaz as escolhas das
  /// etapas seguintes, que precisam ser refeitas em ordem.
  void _setB(void Function() f) => _set(() {
        f();
        if (_step < _reached) {
          for (final later in _steps.skip(_step + 1)) {
            _clearStage(later);
          }
          _reached = _step;
        }
        _bc = null;
      });

  /// Apaga as escolhas feitas numa etapa.
  void _clearStage(String stage) {
    void drop(List<String> prefixes) => _choicesB.removeWhere((k, _) {
          final key = k.startsWith('confirm:') ? k.substring(8) : k;
          return prefixes.any(key.startsWith);
        });
    switch (stage) {
      case 'ancestry':
        for (final k in const ['ancestry', 'heritage', 'ancBoosts', 'ancFlaws', 'altBoosts', 'languages']) {
          _b.remove(k);
        }
        _b['ancestryMode'] = 'standard';
        _ancestryId = null;
        drop(const ['ancestry:', 'heritage:', 'ability:']);
      case 'background':
        _b.remove('background');
        _b.remove('bgBoosts');
        drop(const ['background:', 'granted:', 'deity']);
      case 'class':
        _b.remove('classId');
        _b.remove('keyAttr');
        _classId = null;
        drop(const ['class:', 'classAxis:', 'classFeature:', 'classOption:']);
      case 'attributes':
        _b.remove('free');
      case 'skills':
        _b.remove('skills');
        _b.remove('fallbacks');
        drop(const ['fallback:']);
      case 'feats':
        _b.remove('ancestryFeat');
        _b.remove('classFeat');
        _b.remove('featChoices');
        drop(const ['feat:']);
      case 'spells':
        _cantrips.clear();
        _firstSpells.clear();
        _focus.clear();
      case 'equipment':
        _bought = null;
        _change = 0;
    }
  }

  /// Depois de um editor de escolhas mexer na ficha provisória, traz as
  /// escolhas (origens, talentos, substitutas) de volta para o rascunho.
  void _harvest(Character d) => _setB(() {
        _b['choices'] = {for (final x in d.choices.entries) x.key: [...x.value]};
        _b['featChoices'] = {
          for (final f in d.feats)
            if (f['choices'] is Map) '${f['id']}': Map<String, dynamic>.from(f['choices'] as Map),
        };
        _b['fallbacks'] = {
          for (final x in d.grantLedger.entries)
            if (x.value['fallback'] == 'choice' && x.value['chosen'] != null) x.key: x.value['chosen'],
        };
      });

  List<String?> _list(String key, int n) {
    final cur = [for (final x in ((_b[key] as List?) ?? const [])) x == null ? null : '$x'];
    return List.generate(n, (i) => i < cur.length ? cur[i] : null);
  }

  Widget _issues(AppStrings s, String stage) {
    final issues = e.buildIssues(_b, stage, draft: _built, allowRestricted: widget.allowRestricted);
    if (issues.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final i in issues.toSet())
          Row(children: [
            const Icon(Icons.error_outline, size: 14, color: HubColors.ember),
            const SizedBox(width: 4),
            Flexible(child: Text(s.t('build.err.${i.code}', {...i.args, if (i.args['attr'] != null) 'attr': _attrName(s, i.args['attr']!)}), style: const TextStyle(fontSize: 12, color: HubColors.ember))),
          ]),
      ]),
    );
  }

  Widget _attrDrop(AppStrings s, String label, String? value, List<String> options, ValueChanged<String?> on, {Set<String> blocked = const {}}) => SizedBox(
        width: 170,
        child: DropdownButtonFormField<String?>(
          key: ValueKey('$label-$value-${options.join()}'),
          initialValue: options.contains(value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [
            const DropdownMenuItem(value: null, child: Text('—')),
            for (final id in options)
              DropdownMenuItem(
                value: id,
                enabled: !blocked.contains(id) || id == value,
                child: Text(_attrName(s, id), style: TextStyle(color: blocked.contains(id) && id != value ? HubColors.textMuted : null)),
              ),
          ],
          onChanged: on,
        ),
      );

  Widget _searchList(AppStrings s, List<Map<String, dynamic>> items, String? selected, ValueChanged<String> on, String queryKey) {
    final q = (_queries[queryKey] ?? '').toLowerCase();
    final list = [
      for (final i in items)
        if (q.isEmpty || originalText(i['name']).toLowerCase().contains(q) || s.pick(i['name']).toLowerCase().contains(q)) i,
    ];
    return Column(children: [
      TextField(
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('build.search'), isDense: true),
        onChanged: (v) => _set(() => _queries[queryKey] = v),
      ),
      SizedBox(
        height: 470,
        child: ListView.builder(
          itemCount: list.length,
          itemBuilder: (_, k) {
            final i = list[k];
            final rare = e.restricted(i);
            return ListTile(
              dense: true,
              selected: i['id'] == selected,
              selectedTileColor: HubColors.gold.withValues(alpha: 0.15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              title: Text(s.pick(i['name'])),
              subtitle: rare ? Text('${i['rarity']}', style: const TextStyle(fontSize: 10, color: HubColors.ember)) : null,
              onTap: () => on('${i['id']}'),
            );
          },
        ),
      ),
    ]);
  }

  Widget _grantChips(AppStrings s, List grants) => Wrap(spacing: 4, runSpacing: 4, children: [
        for (final g in grants.whereType<Map>())
          Chip(
            visualDensity: VisualDensity.compact,
            label: Text(switch (g['type']) {
              'skill' => '${_skillName(s, '${g['skill']}')} (${s.t('prof.rank.1')})',
              'lore' => s.pick(g['name']),
              'feat' => s.featName(e.featDef(g['feat']) ?? {'name': g['feat']}),
              'sense' => ancestryTerm(s, 'sense', '${g['sense']}'),
              'speed' => '${ancestryTerm(s, 'speed', '${g['mode']}')} ${meters(s, g['value'] as num)}',
              'ancestryHp' => '${g['value']} PV',
              _ => '${g['type']}',
            }, style: const TextStyle(fontSize: 11)),
          ),
      ]);

  Widget _manualList(AppStrings s, List? manual) {
    final list = (manual ?? const []).whereType<Map>().toList();
    if (list.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      dense: true,
      tilePadding: EdgeInsets.zero,
      title: Text('${s.t('build.manual')} (${list.length})', style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      children: [
        for (final m in list)
          Align(
            alignment: Alignment.centerLeft,
            child: Text('• ${s.pick(m['text'])}${m['condition'] != null ? ' [${m['condition']}]' : ''}', style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- ancestralidade

  List<Widget> _catAncestryStep(AppStrings s, bool wide) {
    final a = e.ancestryById(_b['ancestry']);
    final her = e.heritageById(a, _b['heritage']);
    final heritages = ((a?['heritages'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final alt = _b['ancestryMode'] == 'alternate';
    final creation = (her?['creation'] as Map?) ?? const {};
    final openBoosts = e.openAncestryBoostSlots(a);
    final openFlaws = e.openAncestryFlawSlots(a, her);
    final ancB = _list('ancBoosts', openBoosts.length);
    final ancF = _list('ancFlaws', openFlaws.length);
    final altB = _list('altBoosts', 2);
    final slots = [for (final x in ((a?['boostSlots'] as List?) ?? const [])) (x as List)];
    final fixed = [for (final x in slots) if (x.length == 1) '${x.first}', ?creation['boost'] as String?];
    final excluded = {for (final x in ((creation['excludeFromFree'] as List?) ?? const [])) '$x'};
    final langs = ((a?['languages'] as List?) ?? const []).join(', ');
    final extra = (((a?['additionalLanguages'] as Map?) ?? const {})['count'] as num?) ?? 0;
    final detail = <Widget>[
      if (a == null)
        _para(s.t('wiz.pickAncestry'), muted: true)
      else ...[
        Text(s.pick(a['name']), style: const TextStyle(fontFamily: headingFont, fontSize: 22, color: HubColors.gold)),
        Text('${a['source']}', style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        if ('${a['description'] ?? ''}'.isNotEmpty) _para(s.pick(a['description'])),
        Wrap(spacing: 6, runSpacing: 4, children: [
          Chip(visualDensity: VisualDensity.compact, label: Text('${s.t('wiz.field.hp')}: ${creation['ancestryHp'] ?? (a['fields'] as Map)['hp']}', style: const TextStyle(fontSize: 11))),
          Chip(visualDensity: VisualDensity.compact, label: Text('${s.t('wiz.field.speed')}: ${meters(s, (a['fields'] as Map)['speed'] as num)}', style: const TextStyle(fontSize: 11))),
          Chip(visualDensity: VisualDensity.compact, label: Text('${s.t('anc.size')}: ${ancestryTerm(s, 'size', '${e.sizeOf(_built) ?? a['size']}')}', style: const TextStyle(fontSize: 11))),
        ]),
        SectionTitle(s.pick(a['heritageLabel'] ?? s.t('wiz.heritage'))),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final x in heritages)
            if (widget.allowRestricted || !e.restricted(x) || x['id'] == _b['heritage'])
              ChoiceChip(
                label: Text('${s.pick(x['name'])}${x['versatile'] == true ? ' · ${s.t('build.versatile')}' : ''}', style: const TextStyle(fontSize: 12)),
                selected: x['id'] == _b['heritage'],
                onSelected: (on) => _setB(() {
                  _b['heritage'] = on ? x['id'] : null;
                  _choicesB.removeWhere((k, _) => k.startsWith('heritage:'));
                }),
              ),
        ]),
        if (her != null) ...[
          const SizedBox(height: 6),
          _para(s.pick(her['text'] ?? her['summary']), muted: true),
          if (creation.isNotEmpty && creation['boost'] != null)
            _para(s.t('build.heritageCreation', {
              'boost': _attrName(s, '${creation['boost']}'),
              'flaw': _attrName(s, '${creation['flaw'] ?? '—'}'),
              'exclude': excluded.isEmpty ? '' : s.t('build.heritageExclude', {'list': excluded.map((x) => _attrName(s, x)).join(', ')}),
              'hp': creation['ancestryHp'] == null ? '' : s.t('build.heritageHp', {'hp': '${creation['ancestryHp']}'}),
            })),
          _grantChips(s, (her['grants'] as List?) ?? const []),
          _manualList(s, her['manual'] as List?),
        ],
        SectionTitle(s.t('build.mode')),
        Wrap(spacing: 6, children: [
          for (final m in const ['standard', 'alternate'])
            ChoiceChip(
              label: Text(s.t('build.mode.$m'), style: const TextStyle(fontSize: 12)),
              selected: (_b['ancestryMode'] ?? 'standard') == m,
              onSelected: (_) => _setB(() => _b['ancestryMode'] = m),
            ),
        ]),
        const SizedBox(height: 8),
        if (alt)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < 2; i++)
              _attrDrop(s, s.t('build.altBoost', {'n': '${i + 1}'}), altB[i], _attrIds, (v) => _setB(() => _b['altBoosts'] = [...altB]..[i] = v),
                  blocked: {?altB[1 - i]}),
          ])
        else
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final b in fixed) Chip(label: Text('+1 ${_attrName(s, b)}')),
            for (var i = 0; i < openBoosts.length; i++)
              _attrDrop(s, s.t('build.ancBoost'), ancB[i], openBoosts[i], (v) => _setB(() => _b['ancBoosts'] = [...ancB]..[i] = v),
                  blocked: {...fixed, ...excluded, for (var j = 0; j < ancB.length; j++) if (j != i) ?ancB[j]}),
            for (final x in ((a['flawSlots'] as List?) ?? const []))
              if ((x as List).length == 1) Chip(label: Text('−1 ${_attrName(s, '${x.first}')}'), backgroundColor: HubColors.ember.withValues(alpha: 0.25)),
            if (creation['flaw'] != null)
              Chip(label: Text('−1 ${_attrName(s, '${creation['flaw']}')}'), backgroundColor: HubColors.ember.withValues(alpha: 0.25)),
            for (var i = 0; i < openFlaws.length; i++)
              _attrDrop(s, s.t('build.ancFlaw'), ancF[i], openFlaws[i], (v) => _setB(() => _b['ancFlaws'] = [...ancF]..[i] = v), blocked: {...fixed, ...ancB.whereType<String>()}),
          ]),
        SectionTitle(s.t('build.languages')),
        _para(s.t('build.languagesHint', {'fixed': langs.isEmpty ? '—' : langs, 'n': '$extra'}), muted: true),
        TextFormField(
          initialValue: ((_b['languages'] as List?) ?? const []).join(', '),
          decoration: InputDecoration(isDense: true, labelText: s.t('build.languages')),
          onChanged: (v) => _b['languages'] = [for (final x in v.split(',')) if (x.trim().isNotEmpty) x.trim()],
        ),
        for (final t in ((a['traits'] as List?) ?? const []).whereType<Map>())
          ExpansionTile(
            dense: true,
            tilePadding: EdgeInsets.zero,
            title: Text(s.pick(t['name']), style: const TextStyle(fontSize: 13, color: HubColors.gold)),
            children: [_para(s.pick(t['text'] ?? ''), muted: true), _manualList(s, t['manual'] as List?)],
          ),
        SectionTitle(s.t('anc.choices')),
        AncestryChoicesEditor(engine: e, character: _built, kinds: const {'ancestry', 'heritage', 'ability'}, onChanged: () => _harvest(_built)),
        AncestrySummary(engine: e, character: _built),
        _issues(s, 'ancestry'),
      ],
    ];
    return [
      _sideBySide(
        wide,
        _searchList(s, [for (final x in e.ancestries) if (widget.allowRestricted || !e.restricted(x)) x], _b['ancestry'] as String?, (v) => _setB(() {
              _b['ancestry'] = v;
              _ancestryId = v;
              _b.remove('heritage');
              _b.remove('ancBoosts');
              _b.remove('ancFlaws');
              _b.remove('ancestryFeat');
              _choicesB.removeWhere((k, _) => k.startsWith('ancestry:') || k.startsWith('heritage:') || k.startsWith('ability:'));
            }), 'ancestry'),
        detail,
      ),
    ];
  }

  // ---------------------------------------------------------------- antecedente

  List<Widget> _catBackgroundStep(AppStrings s, bool wide) {
    final bg = e.backgroundById(_b['background']);
    final options = e.backgroundSlotOptions(_b);
    final selectors = e.backgroundSelectors(_b);
    final picks = _list('bgBoosts', options.length);
    final dep = (bg?['dependent'] as Map?) ?? const {};
    final deities = e.system.listOf('deities');
    final deityId = (_choicesB['deity'] as List?)?.firstOrNull as String?;
    final custom = deityId != null && !deities.any((d) => d['id'] == deityId);
    final detail = <Widget>[
      if (bg == null)
        _para(s.t('build.err.backgroundMissing'), muted: true)
      else ...[
        Text(s.pick(bg['name']), style: const TextStyle(fontFamily: headingFont, fontSize: 22, color: HubColors.gold)),
        Text('${bg['source']}', style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        _para(s.pick(bg['text'] ?? bg['summary']), muted: true),
        if (dep.isNotEmpty) ...[
          SectionTitle(s.t('build.deity')),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in deities)
              ChoiceChip(
                label: Text(s.pick(d['name'])),
                selected: deityId == d['id'],
                onSelected: (_) => _setB(() => _choicesB['deity'] = [d['id']]),
              ),
            ChoiceChip(
              label: Text(s.t('build.deityOther')),
              selected: custom,
              onSelected: (_) => _setB(() => _choicesB['deity'] = ['custom']),
            ),
          ]),
          if (custom) ...[
            TextFormField(
              initialValue: ((_choicesB['deity:name'] as List?)?.firstOrNull ?? '') as String,
              decoration: InputDecoration(isDense: true, labelText: '${s.t('build.deityName')} · ${s.t('build.manualDecision')}'),
              onChanged: (v) => _setB(() => _choicesB['deity:name'] = [v]),
            ),
            Text(s.t('build.deityAttrs'), style: const TextStyle(fontSize: 12)),
            Wrap(spacing: 4, children: [
              for (final id in _attrIds)
                FilterChip(
                  label: Text(_attrName(s, id), style: const TextStyle(fontSize: 11)),
                  selected: ((_choicesB['deity:attributes'] as List?) ?? const []).contains(id),
                  onSelected: (on) => _setB(() {
                    final l = [...((_choicesB['deity:attributes'] as List?) ?? const [])];
                    on ? l.add(id) : l.remove(id);
                    _choicesB['deity:attributes'] = l;
                  }),
                ),
            ]),
            Text(s.t('build.deitySkill'), style: const TextStyle(fontSize: 12)),
            Wrap(spacing: 4, children: [
              for (final sk in e.system.skills.where((x) => x['id'] != 'lore'))
                ChoiceChip(
                  label: Text(s.pick(sk['name']), style: const TextStyle(fontSize: 11)),
                  selected: ((_choicesB['deity:skills'] as List?) ?? const []).contains(sk['id']),
                  onSelected: (_) => _setB(() => _choicesB['deity:skills'] = [sk['id']]),
                ),
            ]),
          ],
        ],
        SectionTitle(s.t('gen.boosts.background')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < options.length; i++)
            _attrDrop(s, '${s.t('build.bgSlot', {'n': '${i + 1}'})}${selectors[i] == 'gm' ? ' ${s.t('build.bgGm')}' : ''}', picks[i], options[i],
                (v) => _setB(() => _b['bgBoosts'] = [...picks]..[i] = v), blocked: {for (var j = 0; j < picks.length; j++) if (j != i) ?picks[j]}),
        ]),
        SectionTitle(s.t('build.grants')),
        _grantChips(s, (bg['grants'] as List?) ?? const []),
        _manualList(s, bg['manual'] as List?),
        AncestryChoicesEditor(engine: e, character: _built, kinds: const {'background', 'granted'}, onChanged: () => _harvest(_built)),
        _issues(s, 'background'),
      ],
    ];
    return [
      _sideBySide(
        wide,
        _searchList(s, [for (final x in e.system.listOf('backgrounds')) if (widget.allowRestricted || !e.restricted(x)) x], _b['background'] as String?,
            (v) => _setB(() {
                  _b['background'] = v;
                  _b.remove('bgBoosts');
                  _choicesB.removeWhere((k, _) => k.startsWith('background:') || k.startsWith('granted:') || k.startsWith('deity'));
                }),
            'background'),
        detail,
      ),
    ];
  }

  // ---------------------------------------------------------------- classe

  List<Widget> _catClassStep(AppStrings s, bool wide) {
    final c = e.classById(_b['classId']);
    final keys = e.keyAttributes(_b['classId'] as String?);
    final axes = ((c?['choiceAxes'] as List?) ?? const []).whereType<Map>().toList();
    final detail = <Widget>[
      if (c == null)
        _para(s.t('wiz.pickClass'), muted: true)
      else ...[
        Text(s.pick(c['name']), style: const TextStyle(fontFamily: headingFont, fontSize: 22, color: HubColors.gold)),
        Text('${c['source'] ?? ''}', style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        _para('${c['description'] ?? ''}'.isEmpty ? '—' : s.pick(c['description'])),
        _para(s.t('wiz.hp', {'hp': '${(c['fields'] as Map?)?['hp']}'})),
        ClassProficiencies(engine: e, cls: c),
        ClassTables(cls: c),
        SectionTitle(s.t('build.keyAttr')),
        Wrap(spacing: 8, children: [
          for (final k in keys)
            ChoiceChip(
              avatar: const Icon(Icons.star, size: 16, color: HubColors.gold),
              label: Text('+1 ${_attrName(s, k)}'),
              selected: _b['keyAttr'] == k,
              onSelected: (_) => _setB(() => _b['keyAttr'] = k),
            ),
        ]),
        if (c['autoManifestations'] != null)
          _para((c['autoManifestations'] as List).map((x) => '$x'.replaceAll('_', ' ')).join(' · ')),
        for (final axis in axes) ...[
          SectionTitle('${s.pick(axis['label'])}${((axis['level'] as num?) ?? 1) > 1 ? ' (${s.t('lvl.featLevel', {'n': '${axis['level']}'})})' : ''}'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in ((axis['options'] as List?) ?? const []).whereType<Map>())
              ChoiceChip(
                label: Text(s.pick(o['name'])),
                selected: ((_choicesB['classAxis:${axis['id']}'] as List?) ?? const []).contains(o['id']),
                onSelected: ((axis['level'] as num?) ?? 1) > 1 ? null : (_) => _setB(() => _choicesB['classAxis:${axis['id']}'] = [o['id']]),
              ),
          ]),
          for (final o in ((axis['options'] as List?) ?? const []).whereType<Map>())
            if (((_choicesB['classAxis:${axis['id']}'] as List?) ?? const []).contains(o['id'])) ...[
              _para(s.pick(o['summary']), muted: true),
              _grantChips(s, (o['grants'] as List?) ?? const []),
              _manualList(s, o['manual'] as List?),
            ],
        ],
        AncestryChoicesEditor(engine: e, character: _built, kinds: const {'classFeature', 'class'}, onChanged: () => _harvest(_built)),
        _issues(s, 'class'),
      ],
    ];
    return [
      _sideBySide(
        wide,
        _pickList(e.classes, _b['classId'] as String?, (v) => _setB(() {
              _b['classId'] = v;
              _classId = v;
              final ks = e.keyAttributes(v);
              _b['keyAttr'] = ks.length == 1 ? ks.first : null;
              _b.remove('classFeat');
              _b.remove('skills');
              _choicesB.removeWhere((k, _) => k.startsWith('classAxis:') || k.startsWith('classFeature:') || k.startsWith('classOption:'));
              _cantrips.clear();
              _firstSpells.clear();
              _focus.clear();
            }), s),
        detail,
      ),
    ];
  }

  // ---------------------------------------------------------------- atributos

  List<Widget> _catAttributesStep(AppStrings s) {
    final r = e.buildAttributes(_b);
    final free = [for (final x in ((_b['free'] as List?) ?? const [])) '$x'];
    return [
      SectionTitle(s.t('build.free', {'n': '${free.length}'})),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final id in _attrIds)
          FilterChip(
            label: Text(_attrName(s, id)),
            selected: free.contains(id),
            onSelected: (on) => _setB(() {
              final l = [...free];
              if (on && l.length < 4) l.add(id);
              if (!on) l.remove(id);
              _b['free'] = l;
            }),
          ),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final id in _attrIds)
          Tooltip(
            message: [for (final (src, d) in r.sources[id]!) '${d > 0 ? '+' : ''}$d ${s.t('build.src.$src')}'].join('\n'),
            child: KeyAttributeBox(label: _attrName(s, id), value: signed(r.mods[id]!), isKey: id == _b['keyAttr']),
          ),
      ]),
      SectionTitle(s.t('build.sources')),
      for (final id in _attrIds)
        if (r.sources[id]!.isNotEmpty)
          Text('${_attrName(s, id)}: ${[for (final (src, d) in r.sources[id]!) '${d > 0 ? '+' : ''}$d ${s.t('build.src.$src')}'].join(', ')}',
              style: const TextStyle(fontSize: 12)),
      _issues(s, 'attributes'),
      for (final st in const ['ancestry', 'background', 'class']) _issues(s, st),
    ];
  }

  // ---------------------------------------------------------------- perícias

  List<Widget> _catSkillsStep(AppStrings s) {
    final d = _built;
    final chosen = [for (final x in ((_b['skills'] as List?) ?? const [])) '$x'];
    final max = e.classSkillPicks(_b);
    return [
      Text(s.t('wiz.fixedSkills'), style: const TextStyle(fontWeight: FontWeight.w700)),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final sk in e.system.skills)
          if ((d.skillRanks[sk['id']] ?? 0) > 0 && !chosen.contains(sk['id']))
            Chip(avatar: const Icon(Icons.lock, size: 14), label: Text(s.pick(sk['name']))),
        for (final l in e.loresOf(d)) Chip(avatar: const Icon(Icons.menu_book, size: 14), label: Text(s.pick(l['name']))),
      ]),
      SectionTitle(s.t('build.fallbacks')),
      AncestryChoicesEditor(engine: e, character: d, kinds: const {'fallback'}, onChanged: () => _harvest(d)),
      SectionTitle(s.t('build.classSkills', {'n': '${chosen.length}', 'max': '$max'})),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final sk in e.system.skills)
          if (sk['id'] != 'lore' && ((d.skillRanks[sk['id']] ?? 0) < 1 || chosen.contains(sk['id'])))
            FilterChip(
              label: Text(s.pick(sk['name'])),
              selected: chosen.contains(sk['id']),
              onSelected: (on) => _setB(() {
                final l = [...chosen];
                if (on && l.length < max) l.add('${sk['id']}');
                if (!on) l.remove(sk['id']);
                _b['skills'] = l;
              }),
            ),
      ]),
      _issues(s, 'skills'),
    ];
  }

  // ---------------------------------------------------------------- talentos

  List<Widget> _catFeatsStep(AppStrings s) {
    final d = _built;
    Widget pick(String type) {
      final key = type == 'ancestry' ? 'ancestryFeat' : 'classFeat';
      final def = _b[key] == null ? null : e.featDef(_b[key]);
      return Card(
        child: ListTile(
          leading: const Icon(Icons.stars, color: HubColors.gold),
          title: Text(def == null ? s.t('lvl.feat.$type') : s.featName(def)),
          subtitle: Text(def == null ? s.t('lvl.pickFeat') : '${s.t('lvl.feat.$type')} · ${s.pick(def['summary'] ?? '')}',
              maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          trailing: const Icon(Icons.search),
          onTap: () async {
            final probe = Character.fromJson(d.toJson())..feats.removeWhere((f) => f['type'] == type);
            final f = await showFeatPicker(context, engine: e, character: probe, type: type, level: 1, allowRestricted: widget.allowRestricted);
            if (f != null && f['id'] != null) _setB(() => _b[key] = f['id']);
          },
        ),
      );
    }

    return [
      Text(s.t('wiz.featsHint'), style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 8),
      for (final t in e.featTypesAtLevel1(_b)) pick(t),
      AncestryChoicesEditor(engine: e, character: d, kinds: const {'feat'}, onChanged: () => _harvest(d)),
      for (final f in d.feats)
        if (e.featDef(f['id']) != null) _manualList(s, e.featDef(f['id'])!['manual'] as List?),
      _issues(s, 'feats'),
    ];
  }

  // ---------------------------------------------------------------- resumo

  List<Widget> _catSummaryStep(AppStrings s) {
    final d = _built;
    final rows = e.buildSummary(d);
    String src(String x) {
      final t = s.t('build.src.$x');
      return t == 'build.src.$x' ? x.replaceAll('_', ' ') : t;
    }

    String what(Map<String, String> r) => switch (r['kind']) {
          'attribute' => _attrName(s, r['what']!),
          'skill' => _skillName(s, r['what']!),
          'feat' => s.featName(e.featDef(r['what']) ?? {'name': r['what']}),
          'sense' => ancestryTerm(s, 'sense', r['what']!),
          'speed' => ancestryTerm(s, 'speed', r['what']!),
          _ => r['what']!,
        };
    final groups = <String, List<Map<String, String>>>{};
    for (final r in rows) {
      groups.putIfAbsent(r['kind']!, () => []).add(r);
    }
    return [
      SectionTitle(s.t('build.summaryTitle')),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final id in _attrIds) KeyAttributeBox(label: _attrName(s, id), value: signed(d.scores[id] ?? 0), isKey: id == d.keyAttribute),
        KeyAttributeBox(label: s.t('wiz.field.hp'), value: '${e.maxHp(d)}', isKey: false),
      ]),
      for (final g in groups.entries) ...[
        const SizedBox(height: 6),
        Text(g.key == 'manual' ? s.t('build.manual') : g.key, style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
        for (final r in g.value)
          Text('• ${what(r)}${r['value']!.isEmpty ? '' : ' ${r['value']}'} ← ${src(r['source']!)}', style: const TextStyle(fontSize: 12)),
      ],
    ];
  }
}
