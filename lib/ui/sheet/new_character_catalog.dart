part of 'new_character_dialog.dart';

/// Etapas do assistente quando o sistema tem catálogos do compêndio (SF2e):
/// ancestralidade, antecedente, classe, atributos, perícias, talentos e o
/// resumo final. Tudo lê e grava o rascunho `_b`; a ficha provisória é
/// recalculada do zero a cada mudança (`_built`).
extension _CatalogSteps on _NewCharacterDialogState {
  /// Escolhas do rascunho. Um mapa de tipo fechado (ex.: vindo da ficha,
  /// `Map<String, List<String>>`) vira editável, para aceitar qualquer lista.
  Map<String, dynamic> get _choicesB {
    final c = _b['choices'];
    if (c is Map<String, dynamic> && c is! Map<String, Object>) return c;
    return _b['choices'] = mutableMap(c);
  }

  /// Muda o rascunho. Mexer numa etapa anterior desfaz as escolhas das
  /// etapas seguintes, que precisam ser refeitas em ordem.
  ///
  /// Proteção: se a mudança falhar (dado com tipo inesperado, regra
  /// quebrada), o rascunho volta ao que era, o erro vai para o registro e o
  /// jogador vê um aviso, em vez de o botão simplesmente não responder.
  void _setB(void Function() f) {
    final before = mutableMap(_b);
    try {
      _set(() {
        f();
        if (_step < _reached) {
          for (final later in _steps.skip(_step + 1)) {
            _clearStage(later);
          }
          _reached = _step;
        }
        _bc = null;
      });
    } catch (err, st) {
      ErrorLog.instance.report(err, st, context: 'criador de personagem (${e.system.id})');
      _set(() {
        _b
          ..clear()
          ..addAll(before);
        _bc = null;
      });
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(context.strings.t('wiz.choiceFailed'))));
      }
    }
  }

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
        // Cópias abertas: a ficha usa tipos fechados (`List<String>`).
        _b['choices'] = mutableMap(d.choices);
        _b['featChoices'] = <String, dynamic>{
          for (final f in d.feats)
            if (f['choices'] is Map) '${f['id']}': mutableMap(f['choices']),
        };
        _b['fallbacks'] = <String, dynamic>{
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
            Icon(Icons.error_outline, size: 14, color: context.palette.danger),
            const SizedBox(width: 4),
            Flexible(child: Text(s.t('build.err.${i.code}', {...i.args, if (i.args['attr'] != null) 'attr': _attrName(s, i.args['attr']!)}), style: TextStyle(fontSize: 12, color: context.palette.danger))),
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
                child: Text(_attrName(s, id), style: TextStyle(color: blocked.contains(id) && id != value ? context.palette.inkMuted : null)),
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
              selectedTileColor: context.palette.accent.withValues(alpha: 0.15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              title: Text(s.pick(i['name'])),
              subtitle: rare ? Text('${i['rarity']}', style: TextStyle(fontSize: 10, color: context.palette.danger)) : null,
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
      title: Text('${s.t('build.manual')} (${list.length})', style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
      children: [
        for (final m in list)
          Align(
            alignment: Alignment.centerLeft,
            child: Text('• ${s.pick(m['text'])}${m['condition'] != null ? ' [${m['condition']}]' : ''}', style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
          ),
      ],
    );
  }
}
