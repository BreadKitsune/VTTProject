import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/error_log.dart';
import '../../core/image_store.dart';
import '../../core/json_util.dart';
import '../../core/l10n.dart';
import '../../core/platform.dart' show phoneLayout;
import '../../games/catalog_translation.dart';
import '../../games/translations.dart';
import '../../core/name_generator.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/house_rules.dart' show rarityAllowed, ancestryBanned;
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
import '../widgets/language_picker.dart';
import 'sheet_style.dart';
import 'ancestry_images.dart';
import 'companions_card.dart' show CompanionsCard, companionLines, pickCompanionBase;
import '../../rules/companions.dart';

part 'new_character_catalog.dart';
part 'new_character_pf2e.dart';
part 'new_character_sf2e.dart';

/// Criação de personagem: nome, ancestralidade, classe, atributos (aumentos
/// ou valores manuais), perícias, talentos, magias e equipamento.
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

  /// Sistema com catálogos do compêndio (SF2e): assistente por rascunho.
  late final bool _cat = e.usesCatalogBuild;

  /// Criador do Starfinder (o resto dos sistemas com catálogo usa o do Pathfinder).
  late final bool _sf = e.system.id == 'sf2e';
  final Map<String, dynamic> _b = {'ancestryMode': 'standard'};
  Character? _bc;
  Character get _built => _bc ??= e.materializeBuild(_b, name: _name.text, owner: _ownerName);
  final Map<String, String> _queries = {};
  void _set(VoidCallback f) => setState(f);
  String get _ownerName => _owner.text.trim().isEmpty ? 'DM' : _owner.text.trim();
  String? _classId;

  /// Classe escolhida na grade e confirmada com "Continuar" (José, 31/12):
  /// só então aparece a tela completa (subclasse, atributo, tabelas).
  bool _classConfirmed = false;
  String? _ancestryId;
  late String _method;

  /// Manual: valor direto por atributo.
  late Map<String, int> _scores;

  /// Aumentos: livres da ancestralidade, antecedente, chave e livres.
  List<String?> _ancFree = [];
  final List<String?> _bgBoosts = [null, null];
  String? _classKey;
  final Set<String> _freeBoosts = {};

  /// Imagens escolhidas (token e retrato).
  String? _tokenImage;
  String? _portraitImage;

  /// Equipamento inicial: compras com o dinheiro inicial.
  List<Map<String, dynamic>>? _bought;
  int _change = 0;

  /// Carrinho da última compra (a loja reabre com ele para ajustar).
  List<Map<String, dynamic>> _cart = const [];

  void _setShop(ShopResult r) => setState(() {
        _bought = r.items;
        _change = r.change;
        _cart = r.cart;
      });

  bool get _usesShop => e.startingMoney != null;

  /// Itens iniciais: por padrão só os que a classe sabe usar.
  bool _showAllItems = false;

  /// Itens que entram no inventário na criação.
  List<Map<String, dynamic>> _startingItems(AppStrings s) => _usesShop ? (_bought ?? const []) : const [];

  RulesEngine get e => widget.engine;
  List<String> get _attrIds => [for (final a in e.system.attributes) a['id'] as String];

  /// Métodos de atributos do sistema: aumentos (padrão) ou valores manuais.
  List<String> get _methods => [
        for (final m in ((e.generationCfg['methods'] as List?) ?? const ['boosts']))
          if (m == 'boosts' || m == 'manual') '$m',
      ];

  @override
  void initState() {
    super.initState();
    // Lê a lista de imagens já no começo: na etapa da raça elas aparecem sem atraso.
    AncestryImages.assets();
    _method = _methods.firstOrNull ?? 'boosts';
    _resetMethod();
  }

  void _resetMethod() => _scores = {for (final id in _attrIds) id: e.scoreDefault};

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

  /// Valores finais de cada atributo.
  Map<String, int> get _finalScores {
    if (_cat) return {for (final id in _attrIds) id: _built.scores[id] ?? 0};
    if (_method != 'boosts') return _scores;
    return e.boostedModifiers(
      ancestryId: _ancestryId,
      ancestryFree: _ancFree,
      background: _bgBoosts,
      classKey: _classKey,
      free: _freeBoosts,
    );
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
    // Todo personagem novo ganha um pacote de suprimentos (para os descansos).
    c.inventory.add({
      'id': Character.newId(),
      'name': s.t('wiz.supplies'),
      'kind': 'gear',
      'tags': ['supplies'],
      'qty': 1,
      'notes': s.t('wiz.suppliesNotes'),
    });
    if (_usesShop) e.setMoneyTotal(c, _change);
    for (final kind in _cat ? _pickableCompanions(c) : {?_companionKind}) {
      if (_companionBases[kind] case final base?) {
        c.companions.add(newCompanion(kind, base, level: c.level, name: CompanionCatalog.text(base, 'name', pt: s.language == AppLanguage.pt)));
      }
    }
    _autoEquip(c);
    c.hp = e.maxHp(c);
    Navigator.pop<Character>(context, c);
  }

  // ---------------------------------------------------------------- Etapas

  /// Texto de catálogo que a carga não traduz (traços da ancestralidade).
  Object? _ctr(Object? v) => CatalogTranslation.localizeText(e.system.id, GameTranslations.dataLanguage, v);

  int _step = 0;

  /// Etapa mais adiantada já aberta: só dá para voltar ou seguir em ordem.
  int _reached = 0;
  String? _heritageId;
  String? _subclassId;

  /// Drone e companhia animal escolhidos na criação, por tipo (José, 30/12 e
  /// 31/12): pela subclasse (exocórtex Drone, ordem Animal) ou por talento.
  final Map<String, Map<String, dynamic>> _companionBases = {};
  String? get _companionKind => subclassCompanionKind(_classId, _subclassId);

  /// Tipos de companheiro com chassis/animais no catálogo que a ficha [c]
  /// permite (o familiar sai do bestiário e fica para a aba de classe).
  Set<String> _pickableCompanions(Character c) => {
        for (final k in companionKindsOf(e, c))
          if (k != 'familiar' && CompanionCatalog.forKind(e.system.id, k).isNotEmpty) k,
      };

  /// Todo companheiro que dá para escolher já foi escolhido.
  bool get _companionsPicked => _pickableCompanions(_built).every(_companionBases.containsKey);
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
      ? (_sf ? _sfSteps : _pfSteps)
      : [
        'name',
        if (e.ancestries.isNotEmpty) 'ancestry',
        if (e.classes.isNotEmpty) 'class',
        if (_subclassAt1) 'subclass',
        if (_methods.isNotEmpty) 'attributes',
        if (e.system.skills.isNotEmpty) 'skills',
        if (_featTypes.isNotEmpty) 'feats',
        if (_hasSpellStep) 'spells',
        'equipment',
      ];

  Map<String, dynamic>? get _class => e.classes.where((c) => c['id'] == _classId).firstOrNull;
  Map<String, dynamic> get _skillCfg => Map<String, dynamic>.from((_class?['skillChoices'] as Map?) ?? const {});
  List<String> get _fixedSkills => ((_skillCfg['fixed'] as List?) ?? const []).map((x) => '$x').toList();

  /// Atributos principais da classe (atributo-chave).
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
      ? e.buildIssues(_b, step, draft: _built, allowRestricted: widget.allowRestricted).isEmpty && (step != 'feats' || _companionsPicked)
      : switch (step) {
        'name' => _name.text.trim().isNotEmpty,
        'ancestry' => _ancestryChoicesDone,
        'attributes' => !(_method == 'boosts' &&
                (_ancFree.any((x) => x == null) ||
                    _bgBoosts.any((x) => x == null) ||
                    _freeBoosts.length != _freeCount ||
                    (e.keyAttributes(_classId).isNotEmpty && _classKey == null))),
        // Todas as escolhas são obrigatórias (o que dá para escolher).
        'skills' => _skills.length == _skillsNeeded,
        'subclass' => _subclassId != null && (_companionKind == null || _companionBases.containsKey(_companionKind) || CompanionCatalog.forKind(e.system.id, _companionKind!).isEmpty),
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

    // Etapas próprias do sistema (cada um no seu arquivo); o resto é comum.
    final own = !_cat ? null : (_sf ? _sfStep(step, s, wide) : _pfStep(step, s, wide));
    final body = own ?? switch (step) {
      'name' => _nameStep(s),
      'ancestry' => _ancestryStep(s, wide),
      'class' => _classStep(s, wide),
      'attributes' => _generation(s),
      'skills' => _skillsStep(s),
      'subclass' => _subclassStep(s, wide),
      'feats' => _featsStep(s),
      'spells' => _spellsStep(s),
      _ => _equipmentStep(s),
    };

    // Failsafe: etapa já passada que ficou incompleta (ex.: escolha nova
    // vinda de uma etapa seguinte) fica marcada, e o resumo diz qual reabrir.
    final broken = [for (var k = 0; k < _step && k < steps.length; k++) if (!_stepValid(steps[k])) k];
    Widget chip(int k) => ChoiceChip(
          visualDensity: VisualDensity.compact,
          avatar: broken.contains(k) ? const Icon(Icons.error_outline, size: 16, color: HubColors.ember) : null,
          label: Text('${k + 1}. ${s.t('wiz.${steps[k]}')}', style: const TextStyle(fontSize: 12)),
          selected: k == _step,
          onSelected: k <= _reached ? (_) => setState(() => _step = k) : null,
        );
    final actions = [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
      if (_step > 0) TextButton(onPressed: () => setState(() => _step--), child: Text(s.t('wiz.back'))),
      if (!last)
        FilledButton(
          onPressed: _stepValid(step) ? () => setState(() => _reached = math.max(_reached, ++_step)) : null,
          child: Text(s.t('wiz.next')),
        )
      else
        FilledButton(onPressed: _valid ? _create : null, child: Text(s.t('wiz.create'))),
    ];
    // Celular (José, 30/12): tela cheia; as etapas numa linha que rola de
    // lado e o conteúdo com todo o resto (o teclado não esconde o campo).
    if (phoneLayout) {
      return Dialog.fullscreen(
        backgroundColor: HubColors.panel,
        child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(children: [
                Text(s.t('sheet.new'), style: const TextStyle(fontFamily: headingFont, color: HubColors.gold, fontSize: 15)),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    key: const ValueKey('wiz-steps'),
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (var k = 0; k < steps.length; k++) Padding(padding: const EdgeInsets.only(right: 4), child: chip(k)),
                    ]),
                  ),
                ),
              ]),
            ),
            if (broken.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  s.t('wiz.reopen', {'steps': broken.map((k) => '${k + 1}. ${s.t('wiz.${steps[k]}')}').join(', ')}),
                  style: const TextStyle(fontSize: 12, color: HubColors.ember),
                ),
              ),
            const Divider(height: 8),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                for (final a in actions) Padding(padding: const EdgeInsets.only(left: 6), child: a),
              ]),
            ),
          ]),
        ),
      );
    }
    return AlertDialog(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.t('sheet.new')),
        const SizedBox(height: 8),
        // Etapas: as já vistas podem ser reabertas; nenhuma é pulada.
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (var k = 0; k < steps.length; k++) chip(k),
        ]),
        if (broken.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              s.t('wiz.reopen', {'steps': broken.map((k) => '${k + 1}. ${s.t('wiz.${steps[k]}')}').join(', ')}),
              style: const TextStyle(fontSize: 12, color: HubColors.ember),
            ),
          ),
      ]),
      content: SizedBox(
        width: wide ? 860 : 520,
        height: _contentHeight,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
        ),
      ),
      actions: actions,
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
              style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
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
            selectedTileColor: context.palette.accent.withValues(alpha: 0.15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            leading: Icon(i['id'] == selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: context.palette.accent, size: 18),
            title: Text(s.pick(i['name'])),
            onTap: () => on('${i['id']}'),
          ),
      ]);

  /// Ícone da classe (José, 31/12): `assets/icons/classes/(sistema)/(id).png`.
  String _classIcon(Object? id) => 'assets/icons/classes/${e.system.id}/$id.png';

  /// Etapa de classe em duas partes (José, 31/12). Primeiro a grade de
  /// ícones com o nome embaixo; ao tocar numa classe, um resumo (o que ela
  /// faz, atributo favorecido e PV) e o botão Continuar. Depois, a tela
  /// completa [detail], com o botão para voltar à grade.
  List<Widget> _classGridStep(AppStrings s, bool wide, ValueChanged<String> onSelect, List<Widget> detail) {
    final c = e.classById(_b['classId']);
    if (_classConfirmed && c != null) {
      return [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('wiz-class-back'),
            onPressed: () => _setB(() => _classConfirmed = false),
            icon: const Icon(Icons.grid_view),
            label: Text(s.t('wiz.class.change')),
          ),
        ),
        Row(children: [
          Image.asset(_classIcon(c['id']), width: 56, height: 56, errorBuilder: (_, _, _) => const SizedBox(width: 56)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: detail.take(2).toList())),
        ]),
        ...detail.skip(2),
      ];
    }
    final keys = e.keyAttributes(c?['id'] as String?);
    final tile = phoneLayout ? 92.0 : 112.0;
    final grid = Wrap(spacing: 10, runSpacing: 10, children: [
      for (final x in e.classes)
        InkWell(
          key: ValueKey('wiz-class-${x['id']}'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => onSelect('${x['id']}'),
          child: Container(
            width: tile,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: x['id'] == c?['id'] ? context.palette.accent.withValues(alpha: 0.18) : null,
              border: Border.all(color: x['id'] == c?['id'] ? context.palette.accent : context.palette.inkMuted.withValues(alpha: 0.3), width: x['id'] == c?['id'] ? 2 : 1),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset(_classIcon(x['id']), width: tile - 24, height: tile - 24,
                  errorBuilder: (_, _, _) => Icon(Icons.shield_outlined, size: tile - 40, color: context.palette.inkMuted)),
              const SizedBox(height: 4),
              Text(s.pick(x['name']), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
    ]);
    final summary = c == null
        ? <Widget>[_para(s.t('wiz.pickClass'), muted: true)]
        : <Widget>[
            Row(children: [
              Image.asset(_classIcon(c['id']), width: 64, height: 64, errorBuilder: (_, _, _) => const SizedBox(width: 64)),
              const SizedBox(width: 10),
              Expanded(child: Text(s.pick(c['name']), style: TextStyle(fontFamily: headingFont, fontSize: 22, color: context.palette.accent))),
            ]),
            const SizedBox(height: 8),
            _para('${c['description'] ?? ''}'.isEmpty ? '—' : s.pick(c['description'])),
            if (keys.isNotEmpty)
              _para(s.t('wiz.class.keyAttr', {'attrs': [for (final k in keys) _attrName(s, k)].join(s.t('wiz.class.or'))})),
            if ((c['fields'] as Map?)?['hp'] != null) _para(s.t('wiz.hp', {'hp': '${(c['fields'] as Map)['hp']}'})),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('wiz-class-continue'),
              onPressed: () => _setB(() => _classConfirmed = true),
              icon: const Icon(Icons.arrow_forward),
              label: Text(s.t('wiz.class.continue')),
            ),
          ];
    return [_sideBySideGrid(wide, grid, summary)];
  }

  /// Grade à esquerda (larga) e resumo à direita; no celular, um embaixo do outro.
  Widget _sideBySideGrid(bool wide, Widget grid, List<Widget> summary) => wide
      ? SizedBox(
          height: _contentHeight,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: SingleChildScrollView(child: grid)),
            const SizedBox(width: 16),
            Expanded(flex: 2, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: summary))),
          ]),
        )
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...summary, const Divider(), grid]);

  /// Troca de classe no assistente: limpa o que dependia da anterior.
  void _selectClass(String v) => _setB(() {
        if (_b['classId'] != v) _classConfirmed = false;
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
      });

  /// Altura do conteúdo; no celular, o que sobra da tela (sem o teclado).
  double get _contentHeight {
    if (!phoneLayout) return 560;
    final mq = MediaQuery.of(context);
    return (mq.size.height - mq.viewInsets.bottom - mq.padding.vertical - 110).clamp(160.0, 560.0);
  }

  /// Lista e detalhe lado a lado. Na tela larga, cada um rola sozinho: a
  /// lista fica à vista enquanto se lê o detalhe.
  Widget _sideBySide(bool wide, Widget list, List<Widget> detail) => wide
      ? SizedBox(
          height: _contentHeight,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 240, child: SingleChildScrollView(child: list)),
            const SizedBox(width: 16),
            Expanded(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: detail),
              ),
            ),
          ]),
        )
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [list, const Divider(), ...detail]);

  Widget _para(String text, {bool muted = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 13, color: muted ? context.palette.inkMuted : null)),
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
        Text(s.pick(a['name']), style: TextStyle(fontFamily: headingFont, fontSize: 22, color: context.palette.accent)),
        // Imagens da ancestralidade (e variantes), logo abaixo do nome.
        AncestryImages(key: ValueKey('anc-imgs-${a['id']}'), systemId: e.system.id, ancestry: a),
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
            Chip(visualDensity: VisualDensity.compact, backgroundColor: context.palette.danger.withValues(alpha: 0.25), label: Text('− ${_attrName(s, b)}', style: const TextStyle(fontSize: 11))),
        ]),
        if (((a['traits'] as List?) ?? const []).isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(s.t('wiz.traits'), style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final t in (a['traits'] as List).whereType<Map>())
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: Text(s.pick(_ctr(t['name'])), style: TextStyle(fontSize: 13, color: context.palette.accent)),
              children: [_para(s.pick(_ctr(t['text'])), muted: true)],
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
        Text(s.pick(c['name']), style: TextStyle(fontFamily: headingFont, fontSize: 22, color: context.palette.accent)),
        AncestryImages(key: ValueKey('cls-imgs-${c['id']}'), systemId: e.system.id, ancestry: c, folder: 'classes'),
        Text(s.t('wiz.role'), style: const TextStyle(fontWeight: FontWeight.w700)),
        _para('${c['description'] ?? ''}'.isEmpty ? '—' : s.pick(c['description'])),
        Text(s.t('wiz.primary'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Wrap(spacing: 6, children: [
            for (final k in _primary)
              Chip(avatar: Icon(Icons.star, size: 16, color: context.palette.accent), label: Text(_attrName(s, k))),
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
          style: TextStyle(fontWeight: FontWeight.w700, color: _skills.length > picks ? context.palette.danger : context.palette.accent)),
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
      _sideBySide(wide, _pickList(subs, _subclassId, (v) => setState(() {
            if (subclassCompanionKind(_classId, v) != _companionKind) _companionBases.clear();
            _subclassId = v;
          }), s), [
        if (sc == null)
          _para(s.t('wiz.pickSubclass'), muted: true)
        else ...[
          Text(s.pick(sc['name']), style: TextStyle(fontFamily: headingFont, fontSize: 22, color: context.palette.accent)),
          if ('${sc['description'] ?? ''}'.isNotEmpty) _para(s.pick(sc['description'])),
          if (features.isNotEmpty) Text(s.t('wiz.level1Features'), style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final f in features)
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: Text(s.pick(f['name']), style: TextStyle(fontSize: 13, color: context.palette.accent)),
              children: [_para(s.pick(f['description'] ?? ''), muted: true)],
            ),
          if (_companionKind case final kind? when CompanionCatalog.forKind(e.system.id, kind).isNotEmpty) ..._companionPick(s, kind),
        ],
      ]),
    ];
  }

  /// Escolha dos companheiros do catálogo na etapa de talentos (PF2e/SF2e).
  List<Widget> _companionPicks(AppStrings s) => [for (final kind in _pickableCompanions(_built).toList()..sort()) ..._companionPick(s, kind)];

  List<Widget> _companionPick(AppStrings s, String kind) {
    final label = CompanionsCard.kindLabel(s, kind);
    final base = _companionBases[kind];
    final st = base == null ? null : companionStats(base, level: 1);
    return [
      const SizedBox(height: 12),
      Text(s.t('companion.startPick', {'kind': label}), style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      if (base != null && st != null)
        Card(
          child: ListTile(
            leading: Icon(kind == 'drone' ? Icons.smart_toy : Icons.pets, color: context.palette.accent),
            title: Text(CompanionCatalog.text(base, 'name', pt: s.language == AppLanguage.pt)),
            subtitle: Text(companionLines(s, base, st).join('\n'), style: const TextStyle(fontSize: 12)),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: ValueKey('wiz-companion-$kind'),
          icon: Icon(kind == 'drone' ? Icons.smart_toy : Icons.pets),
          label: Text(base == null ? s.t('companion.pickButton', {'kind': label}) : s.t('companion.change')),
          onPressed: () async {
            final pick = await pickCompanionBase(context, e.system.id, kind, level: 1);
            if (pick != null && mounted) setState(() => _companionBases[kind] = pick);
          },
        ),
      ),
    ];
  }

  // ---- Talentos do 1º nível (PF2e/SF2e)
  List<Widget> _featsStep(AppStrings s) => [
        Text(s.t('wiz.featsHint'), style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        for (final type in _featTypes)
          Card(
            child: ListTile(
              leading: Icon(Icons.stars, color: context.palette.accent),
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
        if (_usesShop) ..._equipment(s) else _para(s.t('wiz.noEquipment'), muted: true),
        SectionTitle(s.t('wiz.freebies')),
        Wrap(spacing: 6, runSpacing: 6, children: [
          Chip(avatar: const Icon(Icons.backpack, size: 16), label: Text(s.t('wiz.supplies'))),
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
            style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.storefront),
            label: Text(_bought == null ? s.t('gen.openShop') : s.t('gen.reopenShop')),
            onPressed: () async {
              final r = await showStartingShop(context,
                  engine: e, budget: e.startingMoney!, cls: _class, showAll: _showAllItems, cart: _cart);
              if (r != null) _setShop(r);
            },
          ),
          // Melhor kit inicial da classe: compra na hora; dá para refazer à mão.
          OutlinedButton.icon(
            key: const ValueKey('gen-class-kit'),
            icon: const Icon(Icons.backpack_outlined),
            label: Text(s.t('gen.classKit')),
            onPressed: _class == null ? null : () async => _setShop(await buyClassKit(e, s, _class, e.startingMoney!)),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(s.t('gen.classKitHint'), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
        ),
        if (_bought != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(s.t('gen.change', {'money': e.formatMoney(_change, s.pick)}),
                style: TextStyle(color: context.palette.accent)),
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
          color: context.palette.surface.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.palette.accent.withValues(alpha: 0.35)),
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
            child: file == null ? Icon(Icons.add_photo_alternate_outlined, color: context.palette.inkMuted) : null,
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
      Text(s.t('gen.boosts.hint'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
      const SizedBox(height: 8),
      Text(s.t('gen.boosts.ancestry'), style: TextStyle(color: context.palette.accent)),
      if (_ancestry == null)
        Text(s.t('gen.boosts.pickAncestry'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted))
      else
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final b in _ancFixed) Chip(label: Text('+1 ${attrName(b)}')),
          for (final f in _ancFlaws)
            Chip(label: Text('−1 ${attrName(f)}'), backgroundColor: context.palette.danger.withValues(alpha: 0.25)),
          for (var i = 0; i < _ancFree.length; i++)
            pick(_ancFree[i], {..._ancFixed, for (var j = 0; j < _ancFree.length; j++) if (j != i) ?_ancFree[j]},
                (v) => _ancFree[i] = v, label: s.t('gen.boosts.freeOne')),
        ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.background'), style: TextStyle(color: context.palette.accent)),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < 2; i++)
          pick(_bgBoosts[i], {if (_bgBoosts[1 - i] != null) _bgBoosts[1 - i]!}, (v) => _bgBoosts[i] = v),
      ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.class'), style: TextStyle(color: context.palette.accent)),
      if (keys.isEmpty)
        Text(s.t('gen.boosts.pickClass'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted))
      else
        Wrap(spacing: 8, children: [
          for (final k in keys)
            ChoiceChip(
              avatar: Icon(Icons.star, size: 16, color: context.palette.accent),
              label: Text('+1 ${attrName(k)}'),
              selected: _classKey == k,
              onSelected: (_) => setState(() => _classKey = k),
            ),
        ]),
      const SizedBox(height: 10),
      Text(s.t('gen.boosts.free', {'n': '${_freeBoosts.length}', 'max': '$_freeCount'}),
          style: TextStyle(color: context.palette.accent)),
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
        for (final m in _methods)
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
          style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
      const SizedBox(height: 8),
      if (_method == 'boosts') ..._boostsSection(s, attrName, finals),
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
        color: context.palette.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isKey ? primaryGreen : context.palette.accent.withValues(alpha: 0.25), width: isKey ? 2 : 1),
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
