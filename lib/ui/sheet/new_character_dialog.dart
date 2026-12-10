import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/dice.dart';
import '../../core/image_store.dart';
import '../../core/l10n.dart';
import '../../games/translations.dart';
import '../../core/name_generator.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../items/item_compendium.dart';
import '../widgets/hub_widgets.dart';
import 'character_sheet.dart' show signed;
import 'ancestry_panel.dart';
import 'level_up_dialog.dart' show showFeatPicker;
import 'proficiency_view.dart';
import '../../rules/catalog_build.dart';

part 'new_character_catalog.dart';

/// Criação de personagem: nome, classe, ancestralidade, jogador e,
/// se o sistema definir `abilityGeneration`, o método de atributos
/// (compra de pontos, 4d6, arranjo padrão ou manual) com bônus +2/+1.
class NewCharacterDialog extends StatefulWidget {
  const NewCharacterDialog({super.key, required this.engine, this.owner, this.lockOwner = false, this.allowRestricted = true});
  final RulesEngine engine;

  /// Mestre: mostra ancestralidades e talentos incomuns/raros.
  final bool allowRestricted;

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

  /// Sistema com catálogos do compêndio (SF2e): assistente por rascunho.
  late final bool _cat = e.usesCatalogBuild;
  final Map<String, dynamic> _b = {'ancestryMode': 'standard'};
  Character? _bc;
  Character get _built => _bc ??= e.materializeBuild(_b, name: _name.text, owner: _ownerName);
  final Map<String, String> _queries = {};
  void _set(VoidCallback f) => setState(f);
  String get _ownerName => _owner.text.trim().isEmpty ? 'DM' : _owner.text.trim();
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

  /// Aumentos (Paizo): livres da ancestralidade, antecedente, chave e livres.
  List<String?> _ancFree = [];
  final List<String?> _bgBoosts = [null, null];
  String? _classKey;
  final Set<String> _freeBoosts = {};

  /// Imagens escolhidas (token e retrato).
  String? _tokenImage;
  String? _portraitImage;

  /// Equipamento inicial: compras (PF/SF, com dinheiro inicial) ou kit (5e).
  ItemCatalog? _catalog;
  List<Map<String, dynamic>>? _bought;
  int _change = 0;
  String? _packId;

  /// 5e: opção escolhida em cada escolha do kit e itens escolhidos nas
  /// categorias ("uma arma marcial"): chave "escolha:opção:pick:n".
  final Map<int, int> _kitChoice = {};
  final Map<String, String> _kitPicks = {};

  List<Map<String, dynamic>> get _kitOptions => (((e.system.raw['startingEquipment'] as Map?)?[_classId] as Map?)?['options'] as List? ?? const [])
      .whereType<Map>()
      .map((m) => Map<String, dynamic>.from(m))
      .toList();

  bool get _usesShop => e.startingMoney != null;

  /// Itens iniciais: por padrão só os que a classe sabe usar.
  bool _showAllItems = false;

  /// Opções de uma escolha do kit ("uma arma marcial"), filtradas pela
  /// proficiência da classe (se o filtro esvaziar, mostra todas).
  List<String> _pickFrom(Map pick) {
    final from = ((pick['from'] as List?) ?? const []).map((x) => '$x').toList();
    final cat = _catalog;
    if (_showAllItems || cat == null) return from;
    final ok = from.where((id) {
      final it = cat.byId(id);
      return it == null || e.classCanUse(_class, it);
    }).toList();
    return ok.isEmpty ? from : ok;
  }

  String? _pickValue(String key, List<String> from) {
    final v = _kitPicks[key];
    return v != null && from.contains(v) ? v : from.firstOrNull;
  }
  bool get _usesKits => e.system.raw['startingEquipment'] is Map;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_catalog == null && (_usesKits || _usesShop)) {
      ItemCatalog.load(e.system.id).then((c) {
        if (mounted) setState(() => _catalog = c);
      });
    }
  }

  /// Pacotes de equipamento da 5e (itens do compêndio com conteúdo).
  List<Map<String, dynamic>> get _packs =>
      (_catalog?.items ?? const []).where((i) => ((i['contents'] as List?) ?? const []).isNotEmpty).toList();

  /// Itens que entram no inventário na criação.
  List<Map<String, dynamic>> _startingItems(AppStrings s) {
    final cat = _catalog;
    if (_usesShop) return _bought ?? const [];
    if (!_usesKits || cat == null) return const [];
    final out = <Map<String, dynamic>>[];
    final start = (e.system.raw['startingEquipment'] as Map)[_classId] as Map?;
    void add(String id, int qty) {
      final it = cat.byId(id);
      if (it == null) return;
      final contents = ((it['contents'] as List?) ?? const []).whereType<Map>().toList();
      if (contents.isNotEmpty) {
        // Pacote (de explorador, de aventureiro...): entra o conteúdo.
        for (final x in contents) {
          add('${x['id']}', ((x['qty'] as num?)?.toInt() ?? 1) * qty);
        }
        return;
      }
      out.add(compendiumToInventory(e, s, it, qty: qty));
    }

    for (final x in ((start?['fixed'] as List?) ?? const []).whereType<Map>()) {
      add('${x['id']}', (x['qty'] as num?)?.toInt() ?? 1);
    }
    final options = _kitOptions;
    for (var ci = 0; ci < options.length; ci++) {
      final opts = ((options[ci]['options'] as List?) ?? const []).whereType<Map>().toList();
      if (opts.isEmpty) continue;
      final oi = (_kitChoice[ci] ?? 0).clamp(0, opts.length - 1);
      final opt = opts[oi];
      for (final x in ((opt['items'] as List?) ?? const []).whereType<Map>()) {
        add('${x['id']}', (x['qty'] as num?)?.toInt() ?? 1);
      }
      final picks = ((opt['picks'] as List?) ?? const []).whereType<Map>().toList();
      for (var pi = 0; pi < picks.length; pi++) {
        final from = _pickFrom(picks[pi]);
        for (var n = 0; n < ((picks[pi]['count'] as num?)?.toInt() ?? 1); n++) {
          final id = _pickValue('$ci:$oi:$pi:$n', from);
          if (id != null) add(id, 1);
        }
      }
    }
    final pack = cat.byId(_packId ?? '');
    for (final x in ((pack?['contents'] as List?) ?? const []).whereType<Map>()) {
      final it = cat.byId('${x['id']}');
      if (it != null) out.add(compendiumToInventory(e, s, it, qty: (x['qty'] as num?)?.toInt() ?? 1));
    }
    return out;
  }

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
  bool get _usesBonuses => _method != 'manual' && _method != 'boosts' && e.generationBonuses.isNotEmpty;

  Map<String, dynamic>? get _ancestry => e.ancestries.where((a) => a['id'] == _ancestryId).firstOrNull;
  List<String> get _ancFixed =>
      ((_ancestry?['boosts'] as List?) ?? const []).map((x) => '$x').where((x) => x != 'free').toList();
  List<String> get _ancFlaws => ((_ancestry?['flaws'] as List?) ?? const []).map((x) => '$x').toList();
  int get _ancFreeCount => ((_ancestry?['boosts'] as List?) ?? const []).where((x) => x == 'free').length;
  int get _freeCount => (((e.generationCfg['boosts'] as Map?)?['free']) as num?)?.toInt() ?? 4;

  /// Ao trocar ancestralidade/classe, ajusta as escolhas dependentes.
  void _syncBoostSlots() {
    _ancFree = List.generate(_ancFreeCount, (i) => i < _ancFree.length ? _ancFree[i] : null);
    for (var i = 0; i < _ancFree.length; i++) {
      if (_ancFixed.contains(_ancFree[i])) _ancFree[i] = null;
    }
    final keys = e.keyAttributes(_classId);
    if (!keys.contains(_classKey)) _classKey = keys.firstOrNull;
  }

  int get _budget => (e.pointBuyCfg['budget'] as num?)?.toInt() ?? 27;
  int get _spent => e.pointBuyCost(_scores) ?? 999;

  /// Valores finais (antes do bônus) de cada atributo.
  Map<String, int> get _baseScores {
    if (_method == 'boosts') {
      return e.boostedModifiers(
        ancestryId: _ancestryId,
        ancestryFree: _ancFree,
        background: _bgBoosts,
        classKey: _classKey,
        free: _freeBoosts,
      );
    }
    if (!_usesPool) return _scores;
    return {
      for (final id in _attrIds)
        id: _assign[id] == null ? e.scoreDefault : _pool[_assign[id]!],
    };
  }

  Map<String, int> get _finalScores {
    if (_cat) return {for (final id in _attrIds) id: _built.scores[id] ?? 0};
    final base = Map.of(_baseScores);
    if (_usesBonuses) {
      for (var i = 0; i < _bonusTargets.length; i++) {
        final t = _bonusTargets[i];
        if (t != null) base[t] = (base[t]! + e.generationBonuses[i]).clamp(e.scoreMin, e.scoreMax);
      }
    }
    return base;
  }

  /// Perícias a escolher: as da classe, limitadas ao que sobra para escolher.
  int get _skillsNeeded {
    final pool = _skillPool.where((id) => !_fixedSkills.contains(id)).length;
    return _skillPicks < pool ? _skillPicks : pool;
  }

  /// Magias a escolher em cada grupo, limitadas ao que existe na lista.
  int _spellsNeeded(String group) {
    final available = e.spellsAvailable(_draft);
    final (want, have) = switch (group) {
      'cantrips' => (_cantripCount, available.where(e.isCantrip).length),
      'first' => (_spellCount, available.where((sp) => !e.isCantrip(sp) && ((sp['level'] as num?) ?? 1) == 1).length),
      _ => (
          e.focusSpells(_classId).isEmpty ? 0 : _focusCount,
          e.focusSpells(_classId).where((sp) => ((sp['level'] as num?) ?? 1) <= 1).length
        ),
    };
    return want < have ? want : have;
  }

  bool get _valid {
    // Conclui só com todas as etapas completas, na ordem.
    if (!_steps.every(_stepValid)) return false;
    if (_name.text.trim().isEmpty) return false;
    if (_cat) return !(_usesShop && _bought == null);
    if (_method == 'pointBuy' && _spent > _budget) return false;
    if (_usesPool && _assign.values.any((v) => v == null)) return false;
    if (_method == 'boosts') {
      if (_ancFree.any((x) => x == null) || _bgBoosts.any((x) => x == null)) return false;
      if (_freeBoosts.length != _freeCount) return false;
      if (e.keyAttributes(_classId).isNotEmpty && _classKey == null) return false;
    }
    // PF/SF: passar pela loja do dinheiro inicial antes de concluir.
    if (_usesShop && _bought == null) return false;
    return true;
  }

  void _create() {
    if (!_valid) return;
    final c = _cat
        ? e.materializeBuild(_b, name: _name.text.trim(), owner: _ownerName)
        : _legacyCharacter();
    c.tokenImage = _tokenImage;
    c.portraitImage = _portraitImage;
    for (final id in [..._cantrips, ..._firstSpells]) {
      c.spells.add({'id': id, 'prepared': true});
    }
    for (final id in _focus) {
      c.spells.add({'id': id, 'prepared': true, 'focus': true});
    }
    final s = context.strings;
    if (!_cat) {
      e.applyClassProficiencyRanks(c);
      // Concessões únicas da ancestralidade e dos talentos (perícias, Adaga de Clã...).
      e.syncGrants(c, itemName: (b) => s.pick(b['name']));
    }
    _finish(c, s);
  }

  /// Ficha do assistente clássico (sem catálogos).
  Character _legacyCharacter() {
    final c = e.createCharacter(
      name: _name.text.trim(),
      owner: _owner.text.trim().isEmpty ? 'DM' : _owner.text.trim(),
      classId: _classId,
      ancestryId: _ancestryId,
    );
    c.scores.addAll(_finalScores);
    c.keyAttribute = _classKey ?? e.keyAttributes(_classId).firstOrNull;
    c.heritageId = _heritageId;
    c.choices.addAll({for (final x in _ancDraft.choices.entries) x.key: [...x.value]});
    if (_subclassId != null) {
      e.ensureClassLevels(c);
      if (c.classLevels.isNotEmpty) c.classLevels.first['subclassId'] = _subclassId;
    }
    for (final entry in _feats.entries) {
      if (entry.value != null) c.feats.add({...entry.value!, 'type': entry.key, 'level': 1});
    }
    for (final id in {..._fixedSkills, ..._skills}) {
      c.skillRanks[id] = (c.skillRanks[id] ?? 0) < 1 ? 1 : c.skillRanks[id]!;
    }
    return c;
  }

  /// Comum aos dois assistentes: inventário inicial, suprimentos, troco e PV.
  void _finish(Character c, AppStrings s) {
    c.inventory.addAll(_startingItems(s));
    // Todo personagem novo ganha um pacote de suprimentos (para os descansos);
    // na 5e, também um pergaminho de Revivificar.
    c.inventory.add({
      'id': Character.newId(),
      'name': s.t('wiz.supplies'),
      'kind': 'gear',
      'tags': ['supplies'],
      'qty': 1,
      'notes': s.t('wiz.suppliesNotes'),
    });
    if (e.system.id == 'dnd5e') {
      c.inventory.add({
        'id': Character.newId(),
        'name': s.t('wiz.revivify'),
        'kind': 'consumable',
        'tags': ['scroll', 'revive'],
        'qty': 1,
        'notes': s.t('wiz.revivifyNotes'),
      });
    }
    if (_usesShop) e.setMoneyTotal(c, _change);
    _autoEquip(c);
    c.hp = e.maxHp(c);
    Navigator.pop<Character>(context, c);
  }

  // ---------------------------------------------------------------- Etapas

  int _step = 0;
  String? _heritageId;
  String? _subclassId;
  final Set<String> _skills = {};

  /// Magias escolhidas na criação: truques, de 1º círculo e de foco.
  final Set<String> _cantrips = {};
  final Set<String> _firstSpells = {};
  final Set<String> _focus = {};
  String _spellQuery = '';

  Map<String, dynamic>? get _startSpells => e.startingSpells(_classId);
  Map<String, dynamic>? get _focusCfg => e.focusCfg(_classId);
  bool get _hasSpellStep =>
      ((_startSpells?['cantrips'] as num?) ?? 0) > 0 ||
      _spellCount > 0 ||
      (_focusCfg != null && e.focusSpells(_classId).any((s) => ((s['level'] as num?) ?? 1) <= 1));
  int get _cantripCount => (_startSpells?['cantrips'] as num?)?.toInt() ?? 0;

  /// Magias de 1º círculo: número fixo ou "mod+1" (atributo de conjuração + 1).
  int get _spellCount {
    final v = _startSpells?['spells'];
    if (v is num) return v.toInt();
    if (v == 'mod+1') {
      final ab = (e.classById(_classId)?['spellcasting'] as Map?)?['ability'] as String?;
      if (ab == null || !_attrIds.contains(ab)) return 1;
      final mod = e.modifier(Character(id: '', name: '', scores: {ab: _finalScores[ab]!}), ab);
      return (mod + 1).clamp(1, 10);
    }
    return 0;
  }

  int get _focusCount => (_focusCfg?['pick'] as num?)?.toInt() ?? 0;

  /// Talentos do 1º nível (Paizo): tipo → talento escolhido.
  final Map<String, Map<String, dynamic>?> _feats = {};

  /// Classe escolhe a subclasse já no 1º nível?
  bool get _subclassAt1 =>
      ((_class?['subclasses'] as List?) ?? const []).isNotEmpty && ((_class?['subclassLevel'] as num?)?.toInt() ?? 3) <= 1;

  /// Tipos de talento ganhos no 1º nível (PF2e/SF2e: ancestralidade e classe).
  List<String> get _featTypes => [
        for (final f in (((e.system.raw['levelUp'] as Map?)?['feats'] as List?) ?? const []).whereType<Map>())
          if (((f['levels'] as List?) ?? const []).contains(1)) '${f['type']}',
      ];

  /// Personagem provisório (para filtrar talentos pela classe e ancestralidade).
  /// Guarda também as escolhas da ancestralidade/herança e os talentos
  /// escolhidos (com as escolhas deles) até a ficha ser criada.
  final Character _ancDraft = Character(id: 'draft', name: '');

  /// No assistente por catálogo a ficha provisória é [_built], montada do
  /// rascunho: ela não pode ser alterada aqui (antes os campos do assistente
  /// clássico, vazios, apagavam a herança e os talentos dela, e as etapas
  /// seguintes ficavam travadas).
  Character get _draft => _cat ? _built : _legacyDraft;
  Character get _legacyDraft => _ancDraft
    ..name = _name.text
    ..classId = _classId
    ..ancestryId = _ancestryId
    ..heritageId = _heritageId
    ..feats.clear()
    ..feats.addAll([for (final e in _feats.entries) if (e.value != null) {...?e.value, 'type': e.key, 'level': 1}]);

  /// Escolhas obrigatórias da ancestralidade (tamanho, variante, ataque).
  bool get _ancestryChoicesDone {
    final d = _draft;
    if (!e.isStructuredAncestry(_ancestry)) return true;
    if (((_ancestry?['heritages'] as List?) ?? const []).isNotEmpty && _heritageId == null) return false;
    return e.grantChoices(d).every((ch) => ch.def['required'] != true || ch.done);
  }

  static const _buildStages = {'ancestry', 'background', 'class', 'attributes', 'skills', 'feats'};

  List<String> get _steps => _cat
      ? [
          'name',
          'ancestry',
          'background',
          'class',
          'attributes',
          'skills',
          'feats',
          if (_hasSpellStep) 'spells',
          'equipment',
          'summary',
        ]
      : [
        'name',
        if (e.ancestries.isNotEmpty) 'ancestry',
        if (e.classes.isNotEmpty) 'class',
        if (_subclassAt1) 'subclass',
        if (e.generationMethods.isNotEmpty) 'attributes',
        if (e.system.skills.isNotEmpty) 'skills',
        if (_featTypes.isNotEmpty) 'feats',
        if (_hasSpellStep) 'spells',
        'equipment',
      ];

  Map<String, dynamic>? get _class => e.classes.where((c) => c['id'] == _classId).firstOrNull;
  Map<String, dynamic> get _skillCfg => Map<String, dynamic>.from((_class?['skillChoices'] as Map?) ?? const {});
  List<String> get _fixedSkills => ((_skillCfg['fixed'] as List?) ?? const []).map((x) => '$x').toList();

  /// Atributos principais da classe (Paizo: atributo-chave; 5e: primários).
  List<String> get _primary {
    final keys = e.keyAttributes(_classId);
    if (keys.isNotEmpty) return keys;
    return ((_class?['primaryAttributes'] as List?) ?? const []).map((x) => '$x').toList();
  }

  /// Perícias que o jogador escolhe (classe + modificador de INT no Paizo).
  int get _skillPicks {
    var n = (_skillCfg['count'] as num?)?.toInt() ?? 0;
    if (_skillCfg['plusInt'] == true) {
      final intId = _attrIds.contains('int') ? 'int' : null;
      if (intId != null) {
        n += e.modifier(Character(id: '', name: '', scores: {intId: _finalScores[intId]!}), intId);
      }
    }
    return n.clamp(0, 30);
  }

  List<String> get _skillPool {
    final from = _skillCfg['from'];
    final all = [for (final sk in e.system.skills) '${sk['id']}'];
    if (from is List) return from.map((x) => '$x').toList();
    return all;
  }

  bool _stepValid(String step) => _cat && _buildStages.contains(step)
      ? e.buildIssues(_b, step, draft: _built, allowRestricted: widget.allowRestricted).isEmpty
      : switch (step) {
        'name' => _name.text.trim().isNotEmpty,
        'ancestry' => _ancestryChoicesDone,
        'attributes' => !(_method == 'pointBuy' && _spent > _budget) &&
            !(_usesPool && _assign.values.any((v) => v == null)) &&
            !(_method == 'boosts' &&
                (_ancFree.any((x) => x == null) ||
                    _bgBoosts.any((x) => x == null) ||
                    _freeBoosts.length != _freeCount ||
                    (e.keyAttributes(_classId).isNotEmpty && _classKey == null))),
        // Todas as escolhas são obrigatórias (o que dá para escolher).
        'skills' => _skills.length == _skillsNeeded,
        'subclass' => _subclassId != null,
        'spells' => _cantrips.length == _spellsNeeded('cantrips') &&
            _firstSpells.length == _spellsNeeded('first') &&
            _focus.length == _spellsNeeded('focus'),
        // Só exige o talento quando dá para escolher (classe/ancestralidade definidas).
        'feats' => _featTypes.every((t) =>
            _feats[t] != null || (t == 'class' && _classId == null) || (t == 'ancestry' && _ancestryId == null)),
        'equipment' => !(_usesShop && _bought == null),
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final steps = _steps;
    final step = steps[_step.clamp(0, steps.length - 1)];
    final last = _step >= steps.length - 1;
    final wide = MediaQuery.sizeOf(context).width > 760;

    final body = switch (step) {
      'name' => _nameStep(s),
      'ancestry' when _cat => _catAncestryStep(s, wide),
      'background' => _catBackgroundStep(s, wide),
      'class' when _cat => _catClassStep(s, wide),
      'attributes' when _cat => _catAttributesStep(s),
      'skills' when _cat => _catSkillsStep(s),
      'feats' when _cat => _catFeatsStep(s),
      'summary' => _catSummaryStep(s),
      'ancestry' => _ancestryStep(s, wide),
      'class' => _classStep(s, wide),
      'attributes' => _generation(s),
      'skills' => _skillsStep(s),
      'subclass' => _subclassStep(s, wide),
      'feats' => _featsStep(s),
      'spells' => _spellsStep(s),
      _ => _equipmentStep(s),
    };

    return AlertDialog(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.t('sheet.new')),
        const SizedBox(height: 8),
        // Etapas: as já vistas podem ser reabertas com um clique.
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (var k = 0; k < steps.length; k++)
            ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: Text('${k + 1}. ${s.t('wiz.${steps[k]}')}', style: const TextStyle(fontSize: 12)),
              selected: k == _step,
              onSelected: k <= _step || steps.take(k).every(_stepValid) ? (_) => setState(() => _step = k) : null,
            ),
        ]),
      ]),
      content: SizedBox(
        width: wide ? 860 : 520,
        height: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        if (_step > 0) TextButton(onPressed: () => setState(() => _step--), child: Text(s.t('wiz.back'))),
        if (!last)
          FilledButton(
            onPressed: _stepValid(step) ? () => setState(() => _step++) : null,
            child: Text(s.t('wiz.next')),
          )
        else
          FilledButton(onPressed: _valid ? _create : null, child: Text(s.t('wiz.create'))),
      ],
    );
  }

  // ---- 1. Nome
  List<Widget> _nameStep(AppStrings s) => [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _name,
              autofocus: true,
              maxLength: 40,
              decoration: InputDecoration(labelText: s.t('sheet.name')),
              onChanged: (_) => setState(() {}),
            ),
          ),
          IconButton.filledTonal(
            tooltip: s.t('wiz.randomName'),
            icon: const Icon(Icons.casino),
            onPressed: () async {
              final n = await NameGenerator.random();
              if (n.isNotEmpty && mounted) setState(() => _name.text = n);
            },
          ),
        ]),
        if (NameGenerator.filePath != null)
          Text(s.t('wiz.namesFile', {'path': NameGenerator.filePath!}),
              style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        SectionTitle(s.t('gen.images')),
        Row(children: [
          Expanded(child: _imagePicker(s, s.t('gen.tokenImage'), _tokenImage, true, (v) => _tokenImage = v)),
          const SizedBox(width: 10),
          Expanded(child: _imagePicker(s, s.t('gen.portrait'), _portraitImage, false, (v) => _portraitImage = v)),
        ]),
      ];

  Widget _pickList(List<Map<String, dynamic>> items, String? selected, ValueChanged<String> on, AppStrings s) =>
      Column(children: [
        for (final i in items)
          ListTile(
            dense: true,
            selected: i['id'] == selected,
            selectedTileColor: HubColors.gold.withValues(alpha: 0.15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            leading: Icon(i['id'] == selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: HubColors.gold, size: 18),
            title: Text(s.pick(i['name'])),
            onTap: () => on('${i['id']}'),
          ),
      ]);

  Widget _sideBySide(bool wide, Widget list, List<Widget> detail) => wide
      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 240, child: list),
          const SizedBox(width: 16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: detail)),
        ])
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [list, const Divider(), ...detail]);

  Widget _para(String text, {bool muted = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 13, color: muted ? HubColors.textMuted : null)),
      );

  // ---- 2. Raça / ancestralidade e sub-raça / herança
  List<Widget> _ancestryStep(AppStrings s, bool wide) {
    final a = _ancestry;
    final heritages = ((a?['heritages'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final h = heritages.where((x) => x['id'] == _heritageId).firstOrNull;
    final detail = <Widget>[
      if (a == null)
        _para(s.t('wiz.pickAncestry'), muted: true)
      else ...[
        Text(s.pick(a['name']), style: const TextStyle(fontFamily: headingFont, fontSize: 22, color: HubColors.gold)),
        if ('${a['description'] ?? ''}'.isNotEmpty) _para(s.pick(a['description'])),
        if ('${a['physical'] ?? ''}'.isNotEmpty) ...[
          Text(s.t('wiz.physical'), style: const TextStyle(fontWeight: FontWeight.w700)),
          _para(s.pick(a['physical'])),
        ],
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final f in ((a['fields'] as Map?) ?? const {}).entries)
            Chip(visualDensity: VisualDensity.compact, label: Text('${s.t('wiz.field.${f.key}')}: ${f.value}', style: const TextStyle(fontSize: 11))),
          for (final b in _ancFixed) Chip(visualDensity: VisualDensity.compact, label: Text('+ ${_attrName(s, b)}', style: const TextStyle(fontSize: 11))),
          for (final b in _ancFlaws)
            Chip(visualDensity: VisualDensity.compact, backgroundColor: HubColors.ember.withValues(alpha: 0.25), label: Text('− ${_attrName(s, b)}', style: const TextStyle(fontSize: 11))),
        ]),
        if (((a['traits'] as List?) ?? const []).isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(s.t('wiz.traits'), style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final t in (a['traits'] as List).whereType<Map>())
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: Text(s.pick(t['name']), style: const TextStyle(fontSize: 13, color: HubColors.gold)),
              children: [_para(s.pick(t['text']), muted: true)],
            ),
        ],
        if ('${a['progression'] ?? ''}'.isNotEmpty) ...[
          Text(s.t('wiz.progression'), style: const TextStyle(fontWeight: FontWeight.w700)),
          _para(s.pick(a['progression'])),
        ],
        if (heritages.isNotEmpty) ...[
          SectionTitle(s.pick(a['heritageLabel'] ?? s.t('wiz.heritage'))),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final x in heritages)
              ChoiceChip(
                label: Text(s.pick(x['name'])),
                selected: x['id'] == _heritageId,
                onSelected: (on) => setState(() {
                  _heritageId = on ? '${x['id']}' : null;
                  _ancDraft.choices.removeWhere((k, _) => k.startsWith('heritage:') || k.startsWith('confirm:heritage:'));
                }),
              ),
          ]),
          if (h != null) ...[
            const SizedBox(height: 6),
            if ('${h['bonuses'] ?? ''}'.isNotEmpty) _para('${h['bonuses']}'),
            _para(s.pick(h['summary']), muted: true),
          ],
        ],
        if (e.isStructuredAncestry(a)) ...[
          SectionTitle(s.t('anc.choices')),
          AncestryChoicesEditor(
            engine: e,
            character: _draft,
            kinds: const {'ancestry', 'heritage', 'ability', 'fallback'},
            onChanged: () => setState(() {}),
          ),
          AncestrySummary(engine: e, character: _draft),
        ],
      ],
    ];
    return [
      _sideBySide(
        wide,
        _pickList([for (final x in e.ancestries) if (widget.allowRestricted || !e.restricted(x)) x], _ancestryId,
            (v) => setState(() {
              _ancestryId = v;
              _heritageId = null;
              _ancDraft.choices.clear();
              _feats.remove('ancestry');
              _syncBoostSlots();
            }), s),
        detail,
      ),
    ];
  }

  String _attrName(AppStrings s, String id) =>
      s.pick(e.system.attributes.where((a) => a['id'] == id).firstOrNull?['name'] ?? id);

  // ---- 3. Classe
  List<Widget> _classStep(AppStrings s, bool wide) {
    final c = _class;
    final fields = (c?['fields'] as Map?) ?? const {};
    final hp = fields['hitDie'] != null ? 'd${fields['hitDie']}' : (fields['hp'] != null ? '${fields['hp']}' : null);
    final saves = ((c?['saveRanks'] as Map?) ?? const {}).keys.map((k) {
      final def = [...e.saves, ...e.otherChecks].where((d) => d['id'] == k).firstOrNull;
      return def == null ? '$k' : s.pick(def['name']);
    }).toList();
    final detail = <Widget>[
      if (c == null)
        _para(s.t('wiz.pickClass'), muted: true)
      else ...[
        Text(s.pick(c['name']), style: const TextStyle(fontFamily: headingFont, fontSize: 22, color: HubColors.gold)),
        Text(s.t('wiz.role'), style: const TextStyle(fontWeight: FontWeight.w700)),
        _para('${c['description'] ?? ''}'.isEmpty ? '—' : s.pick(c['description'])),
        Text(s.t('wiz.primary'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Wrap(spacing: 6, children: [
            for (final k in _primary)
              Chip(avatar: const Icon(Icons.star, size: 16, color: HubColors.gold), label: Text(_attrName(s, k))),
          ]),
        ),
        if (hp != null) _para(s.t('wiz.hp', {'hp': hp})),
        if (saves.isNotEmpty) _para(s.t('wiz.saves', {'list': saves.join(', ')})),
        ClassProficiencies(engine: e, cls: c),
        if (_fixedSkills.isNotEmpty || _skillCfg.isNotEmpty)
          _para(s.t('wiz.classSkills', {
            'fixed': _fixedSkills.isEmpty ? '—' : _fixedSkills.map((id) => _skillName(s, id)).join(', '),
            'n': '${_skillCfg['count'] ?? 0}${_skillCfg['plusInt'] == true ? ' + INT' : ''}',
          })),
        if (((c['subclasses'] as List?) ?? const []).isNotEmpty)
          _para(s.t('wiz.subclasses', {
            'label': s.pick(c['subclassLabel'] ?? s.t('class.subclass')),
            'level': '${c['subclassLevel'] ?? 1}',
            'list': ((c['subclasses'] as List).whereType<Map>().map((x) => s.pick(x['name'])).join(', ')),
          }), muted: true),
      ],
    ];
    return [
      _sideBySide(
        wide,
        _pickList(e.classes, _classId, (v) => setState(() {
              _classId = v;
              _subclassId = null;
              _cantrips.clear();
              _firstSpells.clear();
              _focus.clear();
              _feats.remove('class');
              // Perícias da classe anterior que não existem na nova contavam no
              // limite sem aparecer (nenhuma outra podia ser marcada).
              _skills.removeWhere((id) => _fixedSkills.contains(id) || !_skillPool.contains(id));
              _syncBoostSlots();
            }), s),
        detail,
      ),
    ];
  }

  String _skillName(AppStrings s, String id) =>
      s.pick(e.system.skills.where((x) => x['id'] == id).firstOrNull?['name'] ?? id);

  // ---- 5. Perícias
  List<Widget> _skillsStep(AppStrings s) {
    final pool = _skillPool.where((id) => !_fixedSkills.contains(id)).toList();
    _skills.retainWhere(pool.contains);
    final picks = _skillPicks;
    return [
      Text(s.t('wiz.skillsHint', {'n': '$picks'}), style: const TextStyle(fontSize: 13)),
      for (final n in ((_skillCfg['notes'] as List?) ?? const []).where((x) => '$x'.trim().isNotEmpty))
        _para('• $n', muted: true),
      const SizedBox(height: 8),
      if (_fixedSkills.isNotEmpty) ...[
        Text(s.t('wiz.fixedSkills'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final id in _fixedSkills)
            Chip(avatar: const Icon(Icons.lock, size: 14), label: Text(_skillName(s, id))),
        ]),
        const SizedBox(height: 10),
      ],
      Text(s.t('wiz.chosenSkills', {'n': '${_skills.length}', 'max': '$picks'}),
          style: TextStyle(fontWeight: FontWeight.w700, color: _skills.length > picks ? HubColors.ember : HubColors.gold)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final id in pool)
          FilterChip(
            label: Text(_skillName(s, id)),
            selected: _skills.contains(id),
            onSelected: (on) => setState(() {
              if (on && _skills.length < picks) _skills.add(id);
              if (!on) _skills.remove(id);
            }),
          ),
      ]),
    ];
  }

  // ---- Subclasse (classes que escolhem no 1º nível)
  List<Widget> _subclassStep(AppStrings s, bool wide) {
    final subs = ((_class?['subclasses'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final sc = subs.where((x) => x['id'] == _subclassId).firstOrNull;
    final features = ((sc?['features'] as List?) ?? const []).whereType<Map>().where((f) => ((f['level'] as num?) ?? 1) <= 1).toList();
    return [
      Text(s.t('wiz.subclassHint', {'label': s.pick(_class?['subclassLabel'] ?? s.t('class.subclass'))}),
          style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 8),
      _sideBySide(wide, _pickList(subs, _subclassId, (v) => setState(() => _subclassId = v), s), [
        if (sc == null)
          _para(s.t('wiz.pickSubclass'), muted: true)
        else ...[
          Text(s.pick(sc['name']), style: const TextStyle(fontFamily: headingFont, fontSize: 22, color: HubColors.gold)),
          if ('${sc['description'] ?? ''}'.isNotEmpty) _para(s.pick(sc['description'])),
          if (features.isNotEmpty) Text(s.t('wiz.level1Features'), style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final f in features)
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: Text(s.pick(f['name']), style: const TextStyle(fontSize: 13, color: HubColors.gold)),
              children: [_para(s.pick(f['description'] ?? ''), muted: true)],
            ),
        ],
      ]),
    ];
  }

  // ---- Talentos do 1º nível (PF2e/SF2e)
  List<Widget> _featsStep(AppStrings s) => [
        Text(s.t('wiz.featsHint'), style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        for (final type in _featTypes)
          Card(
            child: ListTile(
              leading: const Icon(Icons.stars, color: HubColors.gold),
              title: Text(_feats[type] == null ? s.t('lvl.feat.$type') : s.featName(_feats[type]!)),
              subtitle: Text(
                _feats[type] == null ? s.t('lvl.pickFeat') : '${s.t('lvl.feat.$type')} · ${s.pick(_feats[type]!['summary'] ?? '')}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.search),
              onTap: () async {
                final f = await showFeatPicker(context,
                    engine: e, character: _draft, type: type, level: 1, allowRestricted: widget.allowRestricted);
                if (f != null) setState(() => _feats[type] = f);
              },
            ),
          ),
        // Escolhas dos talentos (ex.: sentido de Sentidos Naturais): ficam
        // gravadas no próprio talento.
        AncestryChoicesEditor(
          engine: e,
          character: _draft,
          kinds: const {'feat'},
          onChanged: () => setState(() {
            for (final f in _ancDraft.feats) {
              _feats[f['type']]?['choices'] = f['choices'];
            }
          }),
        ),
      ];

  // ---- Magias iniciais (conjuradores)
  String? _spellsCacheKey;
  List<Map<String, dynamic>>? _spellsCache;

  List<Widget> _spellsStep(AppStrings s) {
    final draft = _draft;
    final q = _spellQuery.toLowerCase();
    bool match(Map<String, dynamic> sp) =>
        q.isEmpty || '${originalText(sp['name'])} ${translatedText(sp['name']) ?? ''}'.toLowerCase().contains(q);
    // A lista do sistema (centenas de magias) só é refiltrada quando muda
    // algo que a afeta, não a cada toque ou letra digitada.
    final key = '${draft.classId}|${draft.ancestryId}|${draft.heritageId}|${draft.backgroundId}|${jsonEncode(draft.choices)}';
    final available = _spellsCacheKey == key ? _spellsCache! : (_spellsCache = e.spellsAvailable(draft));
    _spellsCacheKey = key;
    final cantrips = available.where(e.isCantrip).where(match).toList();
    final first = available.where((sp) => !e.isCantrip(sp) && ((sp['level'] as num?) ?? 1) == 1).where(match).toList();
    final focusAll = e.focusSpells(_classId).where((sp) => ((sp['level'] as num?) ?? 1) <= 1).toList();
    final focus = focusAll.where(match).toList();
    // Escolhas que saíram da lista (trocou herança, eixo da classe...) não
    // podem ocupar vaga escondidas.
    _cantrips.retainWhere((id) => available.any((sp) => sp['id'] == id && e.isCantrip(sp)));
    _firstSpells.retainWhere((id) => available.any((sp) => sp['id'] == id && !e.isCantrip(sp)));
    _focus.retainWhere((id) => focusAll.any((sp) => sp['id'] == id));

    Widget group(String title, String hint, List<Map<String, dynamic>> list, Set<String> chosen, int max) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle('$title (${chosen.length}/$max)'),
            if (hint.isNotEmpty) _para(hint, muted: true),
            RepaintBoundary(
              child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final sp in list)
                Tooltip(
                  message: s.pick(sp['description'] ?? ''),
                  waitDuration: const Duration(milliseconds: 500),
                  child: FilterChip(
                    label: Text(s.pick(sp['name']), style: const TextStyle(fontSize: 12)),
                    selected: chosen.contains(sp['id']),
                    onSelected: (on) => setState(() {
                      if (on && chosen.length < max) chosen.add('${sp['id']}');
                      if (!on) chosen.remove(sp['id']);
                    }),
                  ),
                ),
              ]),
            ),
          ],
        );

    return [
      TextField(
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('wiz.spellSearch'), isDense: true),
        onChanged: (v) => setState(() => _spellQuery = v),
      ),
      if (_cantripCount > 0) group(s.t('wiz.cantrips'), s.t('wiz.cantripsHint'), cantrips, _cantrips, _cantripCount),
      if (_spellCount > 0) group(s.t('wiz.firstSpells'), s.t('wiz.slotSpellsHint'), first, _firstSpells, _spellCount),
      if (_focusCount > 0 && e.focusSpells(_classId).isNotEmpty)
        group(
          s.pick(_focusCfg?['label'] ?? s.t('spell.focus')),
          s.t('wiz.focusHint', {'n': '${_focusCfg?['points'] ?? 1}'}),
          focus,
          _focus,
          _focusCount,
        ),
    ];
  }

  // ---- 6. Equipamento
  List<Widget> _equipmentStep(AppStrings s) => [
        if (_usesShop || _usesKits) ..._equipment(s) else _para(s.t('wiz.noEquipment'), muted: true),
        SectionTitle(s.t('wiz.freebies')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          Chip(avatar: const Icon(Icons.backpack, size: 16), label: Text(s.t('wiz.supplies'))),
          if (e.system.id == 'dnd5e')
            Chip(avatar: const Icon(Icons.auto_fix_high, size: 16), label: Text(s.t('wiz.revivify'))),
        ]),
        _para(s.t('wiz.freebiesHint'), muted: true),
      ];

  List<Widget> _equipment(AppStrings s) {
    final items = _startingItems(s);
    return [
      SectionTitle(s.t('gen.equipment')),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        value: _showAllItems,
        title: Text(s.t('prof.showAll')),
        subtitle: Text(s.t('prof.showAllHint'), style: const TextStyle(fontSize: 11)),
        onChanged: (v) => setState(() => _showAllItems = v),
      ),
      if (_usesShop) ...[
        Text(s.t('gen.shopHint', {'money': s.pick(e.currencyCfg['startingText'])}),
            style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        const SizedBox(height: 6),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.storefront),
          label: Text(_bought == null ? s.t('gen.openShop') : s.t('gen.reopenShop')),
          onPressed: () async {
            final r = await showStartingShop(context,
                engine: e, budget: e.startingMoney!, cls: _class, showAll: _showAllItems);
            if (r != null) {
              setState(() {
                _bought = r.$1;
                _change = r.$2;
              });
            }
          },
        ),
        if (_bought != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(s.t('gen.change', {'money': e.formatMoney(_change, s.pick)}),
                style: const TextStyle(color: HubColors.gold)),
          ),
      ],
      if (_usesKits && _kitOptions.isNotEmpty) ...[
        Text(s.t('gen.kitChoicesHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        if (_catalog == null) const LinearProgressIndicator() else ..._kitChoices(s),
      ],
      if (_usesKits && _kitOptions.isEmpty) ...[
        Text(s.t('gen.kitsHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        if (_catalog == null)
          const LinearProgressIndicator()
        else
          DropdownButtonFormField<String?>(
            initialValue: _packId,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t('gen.pack')),
            items: [
              DropdownMenuItem(value: null, child: Text(s.t('gen.noPack'))),
              for (final p in _packs) DropdownMenuItem(value: '${p['id']}', child: Text(itemName(s, p))),
            ],
            onChanged: (v) => setState(() => _packId = v),
          ),
      ],
      if (items.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final i in items)
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text('${(i['qty'] as num? ?? 1) > 1 ? '${i['qty']}× ' : ''}${i['name']}', style: const TextStyle(fontSize: 11)),
              ),
          ]),
        ),
    ];
  }

  /// 5e: uma linha por escolha do kit da classe ("(a) cota de malha ou (b)...").
  List<Widget> _kitChoices(AppStrings s) {
    final cat = _catalog!;
    String nameOf(String id) {
      final it = cat.byId(id);
      return it == null ? id : itemName(s, it);
    }

    String optLabel(Map opt) {
      final parts = [
        for (final x in ((opt['items'] as List?) ?? const []).whereType<Map>())
          '${(x['qty'] as num? ?? 1) > 1 ? '${x['qty']}× ' : ''}${nameOf('${x['id']}')}',
        for (final pk in ((opt['picks'] as List?) ?? const []).whereType<Map>()) s.t('gen.kitPick', {'n': '${pk['count'] ?? 1}'}),
      ];
      return parts.join(' + ');
    }

    final options = _kitOptions;
    return [
      for (var ci = 0; ci < options.length; ci++)
        Builder(builder: (context) {
          final opts = ((options[ci]['options'] as List?) ?? const []).whereType<Map>().toList();
          final oi = (_kitChoice[ci] ?? 0).clamp(0, opts.isEmpty ? 0 : opts.length - 1);
          final picks = opts.isEmpty ? const <Map>[] : ((opts[oi]['picks'] as List?) ?? const []).whereType<Map>().toList();
          return Card(
            margin: const EdgeInsets.only(top: 6),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var k = 0; k < opts.length; k++)
                    ChoiceChip(
                      label: Text(optLabel(opts[k]), style: const TextStyle(fontSize: 12)),
                      selected: k == oi,
                      onSelected: (_) => setState(() => _kitChoice[ci] = k),
                    ),
                ]),
                for (var pi = 0; pi < picks.length; pi++)
                  for (var n = 0; n < ((picks[pi]['count'] as num?)?.toInt() ?? 1); n++)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('pick-$ci-$oi-$pi-$n-$_showAllItems'),
                        initialValue: _pickValue('$ci:$oi:$pi:$n', _pickFrom(picks[pi])),
                        isExpanded: true,
                        decoration: InputDecoration(isDense: true, labelText: '${picks[pi]['label'] ?? ''}'),
                        items: [
                          for (final id in _pickFrom(picks[pi]))
                            DropdownMenuItem(value: id, child: Text(nameOf(id), overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (v) => setState(() {
                          if (v != null) _kitPicks['$ci:$oi:$pi:$n'] = v;
                        }),
                      ),
                    ),
              ]),
            ),
          );
        }),
    ];
  }

  /// Equipa armadura, a arma de maior dano máximo e o escudo (se der).
  void _autoEquip(Character c) {
    int maxDamage(Map<String, dynamic> it) {
      final dmg = '${e.weaponBase(it['baseId'])?['damage'] ?? ''}';
      final m = RegExp(r'(\d+)d(\d+)').firstMatch(dmg);
      return m == null ? 0 : int.parse(m.group(1)!) * int.parse(m.group(2)!);
    }

    Map<String, dynamic>? slot(String id) => e.equipmentSlots.where((x) => x['id'] == id).firstOrNull;
    final armorSlot = slot('armor');
    final main = slot('mainHand');
    final off = slot('offHand');
    final armor = c.inventory.where((i) => i['kind'] == 'armor' && armorSlot != null && e.canEquip(armorSlot, i)).toList();
    if (armor.isNotEmpty) e.equip(c, 'armor', '${armor.first['id']}');
    final weapons = c.inventory.where((i) => i['kind'] == 'weapon' && main != null && e.canEquip(main, i)).toList()
      ..sort((a, b) => maxDamage(b).compareTo(maxDamage(a)));
    if (weapons.isNotEmpty) {
      final w = weapons.first;
      e.equip(c, 'mainHand', '${w['id']}');
      final twoHands = e.weaponHands(e.weaponBase(w['baseId'])) >= 2;
      final shield = c.inventory.where((i) => i['kind'] == 'shield' && off != null && e.canEquip(off, i)).firstOrNull;
      if (shield != null && !twoHands) e.equip(c, 'offHand', '${shield['id']}');
    }
  }

  Widget _imagePicker(AppStrings s, String label, String? path, bool round, ValueChanged<String?> set) {
    final file = path == null ? null : File(path);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final dest = await ImageStore.pickAndImport('characters');
        if (dest != null) setState(() => set(dest));
      },
      child: Container(
        height: round ? 96 : 120,
        decoration: BoxDecoration(
          color: HubColors.panelLight.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: HubColors.gold.withValues(alpha: 0.35)),
        ),
        child: Row(children: [
          const SizedBox(width: 10),
          Container(
            width: round ? 64 : 72,
            height: round ? 64 : 96,
            decoration: BoxDecoration(
              shape: round ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: round ? null : BorderRadius.circular(8),
              color: Colors.black26,
              image: file != null ? DecorationImage(image: FileImage(file), fit: BoxFit.cover) : null,
            ),
            child: file == null ? const Icon(Icons.add_photo_alternate_outlined, color: HubColors.textMuted) : null,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          if (file != null)
            IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => set(null))),
        ]),
      ),
    );
  }

  List<Widget> _boostsSection(AppStrings s, String Function(String) attrName, Map<String, int> finals) {
    final keys = e.keyAttributes(_classId);
    Widget pick(String? value, Set<String> exclude, ValueChanged<String?> on, {String label = '+1'}) => SizedBox(
          width: 150,
          child: DropdownButtonFormField<String?>(
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(labelText: label, isDense: true),
            items: [
              const DropdownMenuItem(value: null, child: Text('—')),
              for (final id in _attrIds)
                if (id == value || !exclude.contains(id)) DropdownMenuItem(value: id, child: Text(attrName(id))),
            ],
            onChanged: (v) => setState(() => on(v)),
          ),
        );
    return [
      Text(s.t('gen.boosts.hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      const SizedBox(height: 8),
      Text(s.t('gen.boosts.ancestry'), style: const TextStyle(color: HubColors.gold)),
      if (_ancestry == null)
        Text(s.t('gen.boosts.pickAncestry'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted))
      else
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final b in _ancFixed) Chip(label: Text('+1 ${attrName(b)}')),
          for (final f in _ancFlaws)
            Chip(label: Text('−1 ${attrName(f)}'), backgroundColor: HubColors.ember.withValues(alpha: 0.25)),
          for (var i = 0; i < _ancFree.length; i++)
            pick(_ancFree[i], {..._ancFixed, for (var j = 0; j < _ancFree.length; j++) if (j != i) ?_ancFree[j]},
                (v) => _ancFree[i] = v, label: s.t('gen.boosts.freeOne')),
        ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.background'), style: const TextStyle(color: HubColors.gold)),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < 2; i++)
          pick(_bgBoosts[i], {if (_bgBoosts[1 - i] != null) _bgBoosts[1 - i]!}, (v) => _bgBoosts[i] = v),
      ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.class'), style: const TextStyle(color: HubColors.gold)),
      if (keys.isEmpty)
        Text(s.t('gen.boosts.pickClass'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted))
      else
        Wrap(spacing: 8, children: [
          for (final k in keys)
            ChoiceChip(
              avatar: const Icon(Icons.star, size: 16, color: HubColors.gold),
              label: Text('+1 ${attrName(k)}'),
              selected: _classKey == k,
              onSelected: (_) => setState(() => _classKey = k),
            ),
        ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.free', {'n': '${_freeBoosts.length}', 'max': '$_freeCount'}),
          style: const TextStyle(color: HubColors.gold)),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final id in _attrIds)
          FilterChip(
            label: Text(attrName(id)),
            selected: _freeBoosts.contains(id),
            onSelected: (on) => setState(() {
              if (on && _freeBoosts.length < _freeCount) _freeBoosts.add(id);
              if (!on) _freeBoosts.remove(id);
            }),
          ),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final id in _attrIds)
          KeyAttributeBox(label: attrName(id), value: signed(finals[id]!), isKey: id == _classKey || _primary.contains(id)),
      ]),
    ];
  }

  List<Widget> _generation(AppStrings s) {
    String attrName(String id) =>
        s.pick(e.system.attributes.firstWhere((a) => a['id'] == id)['name']);
    final finals = _finalScores;

    Widget scoreRow(String id, Widget control) {
      final mod = e.modifier(Character(id: '', name: '', scores: {id: finals[id]!}), id);
      final key = _primary.contains(id);
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: key
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: primaryGreen, width: 1.5),
                boxShadow: [BoxShadow(color: primaryGreen.withValues(alpha: 0.45), blurRadius: 12)],
              )
            : null,
        child: Row(children: [
          SizedBox(
            width: 120,
            child: Row(children: [
              if (key) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.star, size: 16, color: primaryGreen)),
              Flexible(child: Text(attrName(id), style: TextStyle(fontWeight: key ? FontWeight.w700 : null))),
            ]),
          ),
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: control)),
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
      if (_primary.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            const Icon(Icons.star, size: 16, color: primaryGreen),
            const SizedBox(width: 4),
            Expanded(
              child: Text(s.t('wiz.primaryHint', {'list': _primary.map((id) => attrName(id)).join(', ')}),
                  style: const TextStyle(fontSize: 12, color: primaryGreen)),
            ),
          ]),
        ),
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
      if (_method == 'boosts') ..._boostsSection(s, attrName, finals),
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
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _scores[id]! > ((e.pointBuyCfg['min'] as num?) ?? 8)
                    ? () => setState(() => _scores[id] = _scores[id]! - 1)
                    : null,
              ),
              Text('${_scores[id]}'),
              IconButton(
                visualDensity: VisualDensity.compact,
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

/// Caixa de atributo; o atributo-chave da classe brilha e ganha uma estrela.
class KeyAttributeBox extends StatelessWidget {
  const KeyAttributeBox({super.key, required this.label, required this.value, required this.isKey});
  final String label;
  final String value;
  final bool isKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 104,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: HubColors.panelLight.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isKey ? primaryGreen : HubColors.gold.withValues(alpha: 0.25), width: isKey ? 2 : 1),
        boxShadow: isKey ? [BoxShadow(color: primaryGreen.withValues(alpha: 0.5), blurRadius: 14)] : null,
      ),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (isKey) const Icon(Icons.star, size: 14, color: primaryGreen),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
        ]),
        Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

/// Verde dos atributos recomendados para a classe.
const primaryGreen = Color(0xFF4CD964);
