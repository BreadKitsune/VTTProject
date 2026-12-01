import 'package:material_ui/material_ui.dart';

import '../../core/dice.dart';
import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../widgets/hub_widgets.dart';
import 'character_sheet.dart' show signed;

/// Criação de personagem: nome, classe, ancestralidade, jogador e,
/// se o sistema definir `abilityGeneration`, o método de atributos
/// (compra de pontos, 4d6, arranjo padrão ou manual) com bônus +2/+1.
class NewCharacterDialog extends StatefulWidget {
  const NewCharacterDialog({super.key, required this.engine, this.owner, this.lockOwner = false});
  final RulesEngine engine;

  /// Jogador já definido (ex.: jogador criando a própria ficha).
  final String? owner;
  final bool lockOwner;

  @override
  State<NewCharacterDialog> createState() => _NewCharacterDialogState();
}

class _NewCharacterDialogState extends State<NewCharacterDialog> {
  final _name = TextEditingController();
  late final _owner = TextEditingController(text: widget.owner ?? 'DM');
  final _roller = DiceRoller();
  String? _classId;
  String? _ancestryId;
  late String _method;

  /// Compra de pontos e manual: valor direto por atributo.
  late Map<String, int> _scores;

  /// Arranjo/4d6: valores disponíveis e qual índice foi para cada atributo.
  List<int> _pool = [];
  List<String> _rollDetails = [];
  Map<String, int?> _assign = {};

  /// Bônus +2/+1: atributo escolhido para cada bônus.
  List<String?> _bonusTargets = [];

  RulesEngine get e => widget.engine;
  List<String> get _attrIds => [for (final a in e.system.attributes) a['id'] as String];

  @override
  void initState() {
    super.initState();
    _method = e.generationMethods.isEmpty ? 'manual' : e.generationMethods.first;
    _bonusTargets = List.filled(e.generationBonuses.length, null);
    _resetMethod();
  }

  void _resetMethod() {
    _rollDetails = [];
    switch (_method) {
      case 'pointBuy':
        final min = (e.pointBuyCfg['min'] as num?)?.toInt() ?? 8;
        _scores = {for (final id in _attrIds) id: min};
      case 'standardArray':
        _setPool(e.standardArray);
      case 'random':
        _rollAll();
      default:
        _scores = {for (final id in _attrIds) id: e.scoreDefault};
    }
  }

  void _setPool(List<int> values) {
    _pool = values;
    _assign = {
      for (var i = 0; i < _attrIds.length; i++) _attrIds[i]: i < values.length ? i : null,
    };
  }

  void _rollAll() {
    final results = List.generate(_attrIds.length, (_) => _roller.roll(e.randomRoll));
    _rollDetails = [for (final r in results) r.breakdown];
    _setPool([for (final r in results) r.total]);
  }

  bool get _usesPool => _method == 'standardArray' || _method == 'random';
  bool get _usesBonuses => _method != 'manual' && e.generationBonuses.isNotEmpty;

  int get _budget => (e.pointBuyCfg['budget'] as num?)?.toInt() ?? 27;
  int get _spent => e.pointBuyCost(_scores) ?? 999;

  /// Valores finais (antes do bônus) de cada atributo.
  Map<String, int> get _baseScores {
    if (!_usesPool) return _scores;
    return {
      for (final id in _attrIds)
        id: _assign[id] == null ? e.scoreDefault : _pool[_assign[id]!],
    };
  }

  Map<String, int> get _finalScores {
    final base = Map.of(_baseScores);
    if (_usesBonuses) {
      for (var i = 0; i < _bonusTargets.length; i++) {
        final t = _bonusTargets[i];
        if (t != null) base[t] = (base[t]! + e.generationBonuses[i]).clamp(e.scoreMin, e.scoreMax);
      }
    }
    return base;
  }

  bool get _valid {
    if (_name.text.trim().isEmpty) return false;
    if (_method == 'pointBuy' && _spent > _budget) return false;
    if (_usesPool && _assign.values.any((v) => v == null)) return false;
    return true;
  }

  void _create() {
    if (!_valid) return;
    final c = e.createCharacter(
      name: _name.text.trim(),
      owner: _owner.text.trim().isEmpty ? 'DM' : _owner.text.trim(),
      classId: _classId,
      ancestryId: _ancestryId,
    );
    c.scores.addAll(_finalScores);
    c.hp = e.maxHp(c);
    Navigator.pop<Character>(context, c);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    DropdownButtonFormField<String?> dropdown(String label, String? value,
            List<Map<String, dynamic>> items, ValueChanged<String?> on) =>
        DropdownButtonFormField<String?>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            const DropdownMenuItem(value: null, child: Text('—')),
            for (final i in items)
              DropdownMenuItem(value: i['id'] as String, child: Text(s.pick(i['name']))),
          ],
          onChanged: on,
        );

    return AlertDialog(
      title: Text(s.t('sheet.new')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                maxLength: 40,
                decoration: InputDecoration(labelText: s.t('sheet.name')),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _create(),
              ),
              if (e.classes.isNotEmpty) ...[
                dropdown(s.t('sheet.class'), _classId, e.classes,
                    (v) => setState(() => _classId = v)),
                const SizedBox(height: 12),
              ],
              if (e.ancestries.isNotEmpty) ...[
                dropdown(s.t('sheet.ancestry'), _ancestryId, e.ancestries,
                    (v) => setState(() => _ancestryId = v)),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _owner,
                enabled: !widget.lockOwner,
                maxLength: 24,
                decoration: InputDecoration(labelText: s.t('sheet.owner')),
              ),
              if (e.generationMethods.isNotEmpty) ..._generation(s),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(onPressed: _valid ? _create : null, child: Text(s.t('common.confirm'))),
      ],
    );
  }

  List<Widget> _generation(AppStrings s) {
    String attrName(String id) =>
        s.pick(e.system.attributes.firstWhere((a) => a['id'] == id)['name']);
    final finals = _finalScores;

    Widget scoreRow(String id, Widget control) {
      final mod = e.modifier(Character(id: '', name: '', scores: {id: finals[id]!}), id);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 120, child: Text(attrName(id))),
          Expanded(child: control),
          SizedBox(
            width: 70,
            child: Text('${finals[id]} (${signed(mod)})',
                textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );
    }

    return [
      SectionTitle(s.t('gen.title')),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final m in e.generationMethods)
          ChoiceChip(
            label: Text(s.t('gen.$m')),
            selected: _method == m,
            onSelected: (_) => setState(() {
              _method = m;
              _resetMethod();
            }),
          ),
      ]),
      const SizedBox(height: 6),
      Text(s.t('gen.$_method.hint'),
          style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      const SizedBox(height: 8),
      if (_method == 'pointBuy') ...[
        Text(
          s.t('gen.points', {'left': '${_budget - _spent}', 'total': '$_budget'}),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: _spent > _budget ? HubColors.ember : HubColors.gold,
          ),
        ),
        for (final id in _attrIds)
          scoreRow(
            id,
            Row(children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _scores[id]! > ((e.pointBuyCfg['min'] as num?) ?? 8)
                    ? () => setState(() => _scores[id] = _scores[id]! - 1)
                    : null,
              ),
              Text('${_scores[id]}'),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: _scores[id]! < ((e.pointBuyCfg['max'] as num?) ?? 15) &&
                        (e.pointBuyCost({..._scores, id: _scores[id]! + 1}) ?? 999) <= _budget
                    ? () => setState(() => _scores[id] = _scores[id]! + 1)
                    : null,
              ),
            ]),
          ),
      ],
      if (_usesPool) ...[
        if (_method == 'random')
          Row(children: [
            Expanded(
              child: Text(_rollDetails.join('  '),
                  style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.casino),
              label: Text(s.t('gen.reroll')),
              onPressed: () => setState(_rollAll),
            ),
          ]),
        for (final id in _attrIds)
          scoreRow(
            id,
            DropdownButton<int?>(
              value: _assign[id],
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: null, child: Text('—')),
                for (var i = 0; i < _pool.length; i++)
                  if (_assign[id] == i || !_assign.values.contains(i))
                    DropdownMenuItem(value: i, child: Text('${_pool[i]}')),
              ],
              onChanged: (v) => setState(() => _assign[id] = v),
            ),
          ),
      ],
      if (_method == 'manual')
        for (final id in _attrIds)
          scoreRow(
            id,
            Row(children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => setState(
                    () => _scores[id] = (_scores[id]! - 1).clamp(e.scoreMin, e.scoreMax)),
              ),
              Text('${_scores[id]}'),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => setState(
                    () => _scores[id] = (_scores[id]! + 1).clamp(e.scoreMin, e.scoreMax)),
              ),
            ]),
          ),
      if (_usesBonuses) ...[
        const SizedBox(height: 8),
        Text(s.t('gen.bonuses'), style: const TextStyle(color: HubColors.textMuted)),
        Wrap(spacing: 12, children: [
          for (var i = 0; i < e.generationBonuses.length; i++)
            SizedBox(
              width: 160,
              child: DropdownButtonFormField<String?>(
                initialValue: _bonusTargets[i],
                isExpanded: true,
                decoration: InputDecoration(labelText: '+${e.generationBonuses[i]}', isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('—')),
                  for (final id in _attrIds)
                    if (_bonusTargets[i] == id || !_bonusTargets.contains(id))
                      DropdownMenuItem(value: id, child: Text(attrName(id))),
                ],
                onChanged: (v) => setState(() => _bonusTargets[i] = v),
              ),
            ),
        ]),
      ],
    ];
  }
}
