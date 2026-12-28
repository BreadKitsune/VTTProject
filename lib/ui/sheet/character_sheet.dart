import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/identity.dart';
import '../../core/image_store.dart';
import '../../core/l10n.dart';
import '../../core/settings.dart';
import '../../combat/movement_modes.dart' show characterMoveSquares, moveModeIcons;
import '../../rules/character.dart';
import '../../rules/level_history.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../house_rules_ui.dart';
import '../widgets/damage_icons.dart';
import '../widgets/rule_term.dart';
import 'attribute_menu.dart';
import 'actions_tab.dart';
import 'class_tab.dart';
import 'inventory_grid.dart';
import 'spells_tab.dart';
import 'proficiency_view.dart';
import 'sheet_icons.dart';
import 'sheet_style.dart';

/// Pedido de rolagem vindo da ficha.
typedef RollRequest = void Function(String label, StatLine line);

/// Ficha automatizada: tudo é recalculado pelo [RulesEngine] a cada mudança.
class CharacterSheet extends StatelessWidget {
  const CharacterSheet({
    super.key,
    required this.engine,
    required this.character,
    required this.mode,
    required this.onChanged,
    required this.onRoll,
    required this.onLevelUp,
    required this.onDelete,
    this.onLog,
    this.isDm = true,
  });

  final RulesEngine engine;
  final Character character;
  final TableMode mode;
  final VoidCallback onChanged;
  final RollRequest onRoll;
  final VoidCallback onLevelUp;
  final VoidCallback onDelete;

  /// Registra algo no log de rolagens (ex.: magia conjurada).
  final void Function(Map<String, dynamic> entry)? onLog;

  /// Mestre usa o criador de itens completo no inventário.
  final bool isDm;

  /// Sistemas com subida de nível pelo app (Pathfinder, Starfinder): as
  /// escolhas de criação e de nível ficam travadas para o jogador. O mestre
  /// corrige pelo "Resetar Nível" (ou editando direto).
  bool get buildLocked => !isDm && engine.system.mapOf('levelUp')['feats'] != null;

  @override
  Widget build(BuildContext context) =>
      SheetStyle.apply(
        SheetSkin.forSystem(engine.system.id, dark: AppSettingsScope.maybeOf(context)?.darkSheets ?? false),
        Builder(builder: _body),
      );

  Widget _body(BuildContext context) {
    final s = context.strings;
    final c = character;
    final derived = engine.derived(c);
    final skin = SheetStyle.of(context);

    final left = [
      _Header(sheet: this),
      _HpCard(sheet: this, maxHp: engine.maxHp(c)),
      _DeathCard(sheet: this),
      HouseSheetCard(engine: engine, character: c, isDm: isDm, onChanged: onChanged, ink: context.palette.ink),
      SheetTitle(s.t('sheet.attributes')),
      _Attributes(sheet: this),
      SheetTitle(s.t('sheet.stats')),
      _Derived(sheet: this, values: derived),
      SheetTitle(s.t('sheet.conditions')),
      _Conditions(sheet: this),
    ];
    final right = [
      SheetTitle(s.t('sheet.saves')),
      _RankedList(sheet: this, defs: [...engine.saves, ...engine.otherChecks], isSave: true),
      SheetTitle(s.t('sheet.skills')),
      _RankedList(sheet: this, defs: engine.system.skills, isSave: false),
      if (skin.strikeFrames && engine.equippedWeapons(c).isNotEmpty) ...[
        SheetTitle(s.t('sheet.strikes')),
        _Strikes(sheet: this),
      ],
      SheetTitle(s.t('sheet.equipment')),
      if (engine.hasArmorRules) _Armor(sheet: this),
      _Inputs(sheet: this),
      SheetTitle(s.t('sheet.notes')),
      _Notes(sheet: this),
      const SizedBox(height: 12),
      if (isDm)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: onDelete,
            icon: Icon(Icons.delete_outline, color: context.palette.danger),
            label: Text(s.t('sheet.delete'), style: TextStyle(color: context.palette.danger)),
          ),
        ),
    ];

    // Duas colunas quando o espaço da janela/painel permite.
    final general = LayoutBuilder(
      builder: (context, box) => box.maxWidth > 820
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ListView(padding: const EdgeInsets.all(16), children: left),
                ),
                Expanded(
                  child: ListView(padding: const EdgeInsets.all(16), children: right),
                ),
              ],
            )
          : ListView(padding: const EdgeInsets.all(16), children: [...left, ...right]),
    );

    return Card(
      color: skin.isHub ? null : skin.palette.bg,
      child: DefaultTabController(
        length: 7,
        child: Column(
          children: [
            TabBar(
              tabs: [
                Tab(text: s.t('sheet.tab.general')),
                Tab(text: s.t('sheet.tab.class')),
                Tab(text: s.t('sheet.tab.abilities')),
                Tab(text: s.t('sheet.tab.actions')),
                Tab(text: s.t('sheet.tab.spells')),
                Tab(text: s.t('side.inventory')),
                Tab(text: s.t('rp.tab')),
              ],
            ),
            Expanded(
              child: TabBarView(
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  general,
                  ClassFeaturesTab(sheet: this),
                  AbilitiesTab(sheet: this),
                  ActionsTab(key: ValueKey('acts-${character.id}'), sheet: this),
                  SpellsTab(sheet: this),
                  InventoryGrid(key: ValueKey('inv-${character.id}'), engine: engine, character: character, onChanged: onChanged, isDm: isDm),
                  _RoleplayTab(key: ValueKey('rp-${character.id}'), sheet: this),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Ajudantes compartilhados ----------

  String attrAbbr(AppStrings s, String? id) {
    if (id == null) return '';
    final a = engine.system.attributes.where((a) => a['id'] == id).firstOrNull;
    return a == null ? id : s.pick(a['abbr']);
  }

  /// Texto "FOR +3 · Prof. +2 · Amedrontado 2 −2" para explicar um valor.
  String breakdown(AppStrings s, StatLine line) {
    String label(Part p) {
      if (p.label.startsWith('cond:')) {
        final bits = p.label.split(':');
        final def = engine.conditionDef(bits[1]);
        final name = s.pick(def?['name']);
        return def != null && engine.isValued(def) ? '$name ${bits[2]}' : name;
      }
      if (p.label.startsWith('equip:')) return s.t('equip.${p.label.substring(6)}');
      if (p.label.startsWith('house:')) return s.t('house.part.${p.label.substring(6)}');
      if (p.label == 'set') return s.t('item.setBonus');
      if (p.label == 'prof') return s.t('sheet.prof');
      if (p.label == 'item') return s.t('sheet.item');
      if (p.label == 'map') return s.t('sheet.map');
      if (p.label == 'base') return s.t('sheet.base');
      return attrAbbr(s, p.label);
    }

    final parts = line.parts.map((p) => '${label(p)} ${signed(p.amount)}').toList();
    if (line.mode == RollMode.advantage) parts.add(s.t('roll.advantage'));
    if (line.mode == RollMode.disadvantage) parts.add(s.t('roll.disadvantage'));
    if (line.autoFail != null) {
      parts.add(s.t('sheet.autoFail', {'cond': s.pick(engine.conditionDef(line.autoFail!)?['name'])}));
    }
    return parts.join('  ·  ');
  }
}

String signed(num v) {
  final n = v is double && v == v.roundToDouble() ? v.toInt() : v;
  return n >= 0 ? '+$n' : '−${-n}';
}

/// Classes com o nível em cada uma, ex.: "Guerreiro 1, Mago 1, Clérigo 2".
String classesLabel(AppStrings s, RulesEngine e, Character c) =>
    [for (final x in e.classEntries(c)) '${s.pick(e.classById(x['classId'])?['name'] ?? x['classId'])} ${x['level']}'].join(', ');

/// Ancestralidade com a herança, ex.: "Anão (Anão das Rochas)".
String ancestryLabel(AppStrings s, RulesEngine e, Character c) {
  final anc = e.ancestries.where((a) => a['id'] == c.ancestryId).firstOrNull;
  if (anc == null) return '';
  final her = ((anc['heritages'] as List?) ?? const []).whereType<Map>().where((h) => h['id'] == c.heritageId).firstOrNull;
  return her == null ? s.pick(anc['name']) : '${s.pick(anc['name'])} (${s.pick(her['name'])})';
}

Future<int?> askNumber(BuildContext context, String title, {int initial = 0}) {
  final controller = TextEditingController(text: initial == 0 ? '' : '$initial');
  return showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(signed: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^-?\d{0,6}'))],
        onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('common.cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(controller.text)), child: Text(ctx.tr('common.confirm'))),
      ],
    ),
  );
}

// ---------------------------------------------------------------- Cabeçalho

class _Header extends StatelessWidget {
  const _Header({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final next = e.xpForNextLevel(c);
    final start = e.xpLevelStart(c);
    final available = e.levelUpAvailable(c);
    final blocked = e.levelUpBlocked(sheet.mode);

    // Classe, ancestralidade e nível não mudam depois da criação (nem pelo
    // mestre): para trocar, cria-se outro personagem.
    Widget fixed(String label, String value) => Tooltip(
      message: s.t('sheet.fixedHint'),
      child: SizedBox(
        width: 220,
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, isDense: true, suffixIcon: const Icon(Icons.lock_outline, size: 16)),
          child: Text(value.isEmpty ? '—' : value, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _CharacterImage(sheet: sheet, portrait: false),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                c.name,
                style: const TextStyle(fontFamily: headingFont, fontSize: 28, fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              tooltip: s.t('sheet.rename'),
              icon: const Icon(Icons.edit, size: 20),
              onPressed: () async {
                final name = await _askText(context, s.t('sheet.name'), c.name);
                if (name != null && name.trim().isNotEmpty) {
                  c.name = name.trim();
                  sheet.onChanged();
                }
              },
            ),
            AcBadge(engine: e, character: c),
            const SizedBox(width: 8),
            SheetLevelBadge(level: c.level, label: s.t('sheet.level', {'n': '${c.level}'})),
            // Mestre: volta ao nível anterior com as escolhas de antes.
            if (sheet.isDm)
              IconButton(
                key: const ValueKey('sheet-reset-level'),
                tooltip: canResetLevel(c) ? s.t('sheet.resetLevel') : s.t('sheet.resetLevelNone'),
                icon: Icon(Icons.history, color: context.palette.danger),
                onPressed: canResetLevel(c) ? () => _confirmReset(context, sheet) : null,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (e.classes.isNotEmpty) fixed(s.t('sheet.class'), classesLabel(s, e, c)),
            if (e.ancestries.isNotEmpty) fixed(s.t('sheet.ancestry'), ancestryLabel(s, e, c)),
            // Dono por ID (jogador que entrou): o nome do perfil, trocado pelo
            // menu "entregar ficha". Nomes antigos e o mestre seguem editáveis.
            if (PlayerDirectory.isId(c.owner))
              fixed(s.t('sheet.owner'), PlayerNames.of(c.owner))
            else
            SizedBox(
              width: 160,
              child: TextFormField(
                key: ValueKey('${c.id}-owner'),
                initialValue: c.owner,
                decoration: InputDecoration(labelText: s.t('sheet.owner'), isDense: true),
                onChanged: (v) {
                  c.owner = v.trim().isEmpty ? 'DM' : v.trim();
                  sheet.onChanged();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (next != null)
          Row(
            children: [
              Text('XP ${c.xp} / $next', style: TextStyle(color: context.palette.inkMuted)),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(minHeight: 8, value: next <= start ? 1 : ((c.xp - start) / (next - start)).clamp(0.0, 1.0)),
                ),
              ),
            ],
          ),
        // Só o mestre dá XP e marcos; o jogador sobe de nível quando liberado.
        if (sheet.isDm)
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              if (next != null)
                TextButton(
                  onPressed: () async {
                    final xp = await askNumber(context, s.t('sheet.xpAmount'));
                    if (xp != null && xp != 0) {
                      c.xp = (c.xp + xp).clamp(0, 99999999);
                      sheet.onChanged();
                      if (e.levelUpAvailable(c)) sheet.onLevelUp();
                    }
                  },
                  child: Text(s.t('sheet.addXp')),
                ),
              if (e.progressionModes.contains('milestone') && c.level < e.maxLevel)
                Tooltip(
                  message: s.t('sheet.milestoneHint'),
                  child: TextButton.icon(
                    icon: const Icon(Icons.flag, size: 18),
                    label: Text(c.pendingMilestones > 0 ? '${s.t('sheet.milestone')} (${c.pendingMilestones})' : s.t('sheet.milestone')),
                    onPressed: () {
                      c.pendingMilestones++;
                      sheet.onChanged();
                      sheet.onLevelUp();
                    },
                  ),
                ),
            ],
          ),
        if (available)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Tooltip(
              message: blocked ? s.t('sheet.levelUpBlocked') : '',
              child: FilledButton.icon(
                onPressed: blocked ? null : sheet.onLevelUp,
                icon: const Icon(Icons.upgrade),
                label: Text('${s.t('sheet.levelUp')} → ${c.level + 1}'),
              ),
            ),
          ),
      ],
    );
  }
}

Future<void> _confirmReset(BuildContext context, CharacterSheet sheet) async {
  final s = context.strings;
  final c = sheet.character;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('sheet.resetLevel')),
      content: Text(s.t('sheet.resetLevelConfirm', {'name': c.name, 'from': '${c.level}', 'to': '${c.level - 1}'})),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
        FilledButton(key: const ValueKey('sheet-reset-level-ok'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('sheet.resetLevel'))),
      ],
    ),
  );
  if (ok != true) return;
  if (resetLevel(sheet.engine, c)) sheet.onChanged();
}

Future<String?> _askText(BuildContext context, String title, String initial) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, maxLength: 40, onSubmitted: (v) => Navigator.pop(ctx, v)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('common.cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(ctx.tr('common.confirm'))),
      ],
    ),
  );
}

// ---------------------------------------------------------------- PV

class _HpCard extends StatelessWidget {
  const _HpCard({required this.sheet, required this.maxHp});
  final CharacterSheet sheet;
  final int maxHp;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = sheet.character;
    final e = sheet.engine;
    final ratio = (c.hp / maxHp).clamp(0.0, 1.0);
    final color = Color.lerp(context.palette.danger, const Color(0xFF4CAF50), ratio)!;

    Future<void> apply(String key, void Function(int) fn) async {
      final v = await askNumber(context, s.t(key));
      if (v != null && v > 0) {
        fn(v);
        sheet.onChanged();
      }
    }

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.palette.surface.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(SheetStyle.of(context).id == 'sf2e' ? Icons.favorite_border : Icons.favorite,
                  color: SheetStyle.of(context).isHub ? color : context.palette.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.t('sheet.hp'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.palette.inkMuted),
                ),
              ),
              if (c.tempHp > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    '+${c.tempHp} ${s.t('sheet.temp')}',
                    style: TextStyle(color: context.palette.accent, fontWeight: FontWeight.w700),
                  ),
                ),
              Text(
                '${c.hp}',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: color),
              ),
              Text(' / $maxHp', style: const TextStyle(fontSize: 18)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: ratio, minHeight: 8, color: color),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: Icon(Icons.remove_circle_outline, color: context.palette.danger),
                label: Text(s.t('sheet.damage')),
                onPressed: () => apply('sheet.damage', (v) => e.damage(c, v)),
              ),
              // Curar à mão: só o mestre (jogador cura com descanso, magia ou item).
              if (sheet.isDm)
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_circle_outline, color: Color(0xFF4CAF50)),
                  label: Text(s.t('sheet.heal')),
                  onPressed: () => apply('sheet.heal', (v) => e.heal(c, v)),
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.shield_outlined),
                label: Text(s.t('sheet.setTemp')),
                onPressed: () async {
                  final v = await askNumber(context, s.t('sheet.setTemp'), initial: c.tempHp);
                  if (v != null && v >= 0) {
                    c.tempHp = v;
                    sheet.onChanged();
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Caído e morte

/// Morrendo (morre em 4 − Condenado), Ferido e Condenado.
class _DeathCard extends StatelessWidget {
  const _DeathCard({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final dead = e.isDead(c);
    final down = c.hp <= 0;
    final color = dead ? Colors.grey : (down ? context.palette.danger : context.palette.accent.withValues(alpha: 0.5));

    void log(String label, int roll, String result) {
      sheet.onLog?.call({'label': '${c.name}: $label', 'expr': '1d20', 'total': roll, 'detail': s.t(result)});
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$label: $roll · ${s.t(result)}')));
    }

    Widget counter(String label, String id, int max) {
      final v = e.conditionValue(c, id);
      return Row(
        children: [
          Expanded(child: Text(label)),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove),
            onPressed: v <= 0
                ? null
                : () {
                    e.setConditionValue(c, id, v - 1);
                    sheet.onChanged();
                  },
          ),
          SizedBox(
            width: 44,
            child: Text(
              id == 'dying' ? '$v/$max' : '$v',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add),
            onPressed: v >= max
                ? null
                : () {
                    e.setConditionValue(c, id, v + 1);
                    sheet.onChanged();
                  },
          ),
        ],
      );
    }

    final status = dead ? s.t('death.isDead') : (down ? s.t('death.isDown') : s.t('death.isUp'));

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.palette.surface.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(dead ? Icons.dangerous : Icons.heart_broken, color: dead ? Colors.grey : context.palette.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.t('death.titleDying'), style: TextStyle(color: context.palette.inkMuted)),
              ),
              Text(
                status,
                style: TextStyle(fontWeight: FontWeight.w800, color: dead ? Colors.grey : (down ? context.palette.danger : null)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...[
            counter(s.t('death.dying'), 'dying', e.dyingLimit(c)),
            Align(alignment: Alignment.centerLeft, child: DyingMarks(value: e.conditionValue(c, 'dying'), max: e.dyingLimit(c))),
            counter(s.t('death.wounded'), 'wounded', 3),
            counter(s.t('death.doomed'), 'doomed', 3),
            if (e.conditionValue(c, 'dying') > 0 && !dead)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.casino_outlined),
                  label: Text(s.t('death.recovery', {'dc': '${e.recoveryDc(c)}'})),
                  onPressed: () {
                    final roll = Random().nextInt(20) + 1;
                    final result = e.recoveryCheck(c, roll);
                    sheet.onChanged();
                    log(s.t('death.recoveryShort'), roll, result);
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Atributos

class _Attributes extends StatelessWidget {
  const _Attributes({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final a in e.system.attributes)
          Builder(
            builder: (context) {
              final id = a['id'] as String;
              final line = e.attributeCheck(c, id);
              final score = c.scores[id] ?? e.scoreDefault;
              void change(int d) {
                c.scores[id] = (score + d).clamp(e.scoreMin, e.scoreMax);
                final lost = e.maxHp(c) - c.hp;
                c.hp = (e.maxHp(c) - lost).clamp(0, e.maxHp(c));
                sheet.onChanged();
              }

              // Atributo-chave da classe (Paizo): brilho e estrela.
              final isKey = id == (c.keyAttribute ?? e.keyAttributes(c.classId).firstOrNull) && e.keyAttributes(c.classId).isNotEmpty;
              return Container(
                width: 104,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: context.palette.surface.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: line.affectedByCondition ? context.palette.danger : (isKey ? context.palette.accent : context.palette.accent.withValues(alpha: 0.3)),
                    width: isKey ? 2 : 1,
                  ),
                  boxShadow: isKey ? [BoxShadow(color: context.palette.accent.withValues(alpha: 0.5), blurRadius: 14)] : null,
                ),
                child: Column(
                  children: [
                    RuleTooltip(
                      title: s.pick(a['name']),
                      explanation: s.pick(a['description']),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isKey) Icon(Icons.star, size: 13, color: context.palette.accent),
                          Text(
                            s.pick(a['abbr']),
                            style: TextStyle(letterSpacing: 2, color: context.palette.accent, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    Tooltip(
                      message: '${s.t('sheet.clickToRoll')}\n${sheet.breakdown(s, line)}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => showAttributeMenu(context,
                            engine: e, character: c, attributeId: id, onRoll: sheet.onRoll, onChanged: sheet.onChanged, locked: sheet.buildLocked),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(signed(line.total), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                    // Atributos só mudam pela subida de nível (jogador).
                    if (!sheet.buildLocked)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _TinyButton(icon: Icons.remove, onTap: () => change(-1)),
                          _TinyButton(icon: Icons.add, onTap: () => change(1)),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

class _TinyButton extends StatelessWidget {
  const _TinyButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Icon(icon, size: 16, color: context.palette.inkMuted),
    ),
  );
}

// ---------------------------------------------------------------- Derivados

class _Derived extends StatelessWidget {
  const _Derived({required this.sheet, required this.values});
  final CharacterSheet sheet;
  final Map<String, num> values;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final d in e.derivedDefs.where((d) => d['id'] != 'hp_max'))
          Builder(
            builder: (context) {
              final line = e.derivedLine(c, d, values);
              final rollable = d['rollable'] == true;
              final unit = d['unit'] as String?;
              final v = line.total;
              final text = d['signed'] == true || rollable
                  ? signed(v)
                  : unit != null
                  ? '${_fmt(values[d['id']] ?? 0)} $unit'
                  : '$v';
              final tile = Container(
                width: 150,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.palette.surface.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: line.affectedByCondition ? context.palette.danger : context.palette.accent.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.pick(d['name']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: context.palette.inkMuted),
                    ),
                    Row(
                      children: [
                        if (d['id'] == 'speed' && SheetStyle.of(context).speedArrow)
                          SpeedArrow(text: text)
                        else
                          Text(text, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                        if (rollable) ...[const Spacer(), Icon(Icons.casino, size: 18, color: context.palette.accent)],
                      ],
                    ),
                  ],
                ),
              );
              final explanation = [s.pick(d['description']), if (line.affectedByCondition) sheet.breakdown(s, line)].where((t) => t.isNotEmpty).join('\n');
              final VoidCallback? tap = rollable
                  ? () => sheet.onRoll(s.pick(d['name']), line)
                  : d['id'] == 'speed'
                  ? () => _showSpeeds(context, (values['speed'] ?? 0).toDouble())
                  : null;
              return RuleTooltip(
                title: s.pick(d['name']),
                explanation: explanation,
                child: tap != null ? InkWell(key: ValueKey('sheet-derived-${d['id']}'), borderRadius: BorderRadius.circular(12), onTap: tap, child: tile) : tile,
              );
            },
          ),
      ],
    );
  }

  static String _fmt(num v) => v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);

  /// Todos os deslocamentos da ficha (andar, voo, natação, escalada,
  /// escavação), com ícone e distância.
  void _showSpeeds(BuildContext context, double walkMeters) {
    final s = context.strings;
    final e = sheet.engine;
    final grid = (e.system.mapOf('movement')['gridSquare'] as num?) ?? 1.5;
    final walkSq = (walkMeters / grid).floor();
    final modes = {'walk': walkMeters, for (final m in characterMoveSquares(e, sheet.character, walkSq).entries) m.key: m.value * grid};
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('sheet-speeds'),
        title: Text(s.t('move.modes')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in modes.entries)
              ListTile(
                key: ValueKey('sheet-speed-${m.key}'),
                dense: true,
                leading: Image.asset('assets/icons/${moveModeIcons[m.key]}.png', width: 28, height: 28,
                    errorBuilder: (_, _, _) => const Icon(Icons.directions_run)),
                title: Text(s.t('nw.move.${m.key}')),
                trailing: Text('${_fmt(m.value)} m', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            if (modes.length == 1)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(s.t('move.onlyWalk'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted))),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
      ),
    );
  }
}

// ---------------------------------------------------------------- Perícias / salvaguardas

class _RankedList extends StatelessWidget {
  const _RankedList({required this.sheet, required this.defs, required this.isSave});
  final CharacterSheet sheet;
  final List<Map<String, dynamic>> defs;
  final bool isSave;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final ranks = e.ranks;
    final sorted = [...defs];
    if (!isSave) sorted.sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));

    return Column(
      children: [
        for (final d in sorted)
          Builder(
            builder: (context) {
              final id = d['id'] as String;
              final line = isSave ? e.save(c, d) : e.skill(c, d);
              final map = isSave ? c.saveRanks : c.skillRanks;
              final rank = map[id] ?? 0;
              final hot = line.affectedByCondition;
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => sheet.onRoll(s.pick(d['name']), line),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                  child: Row(
                    children: [
                      // Seletor de grau: clique alterna, menu escolhe direto.
                      PopupMenuButton<int>(
                        tooltip: ranks.isEmpty ? '' : s.pick(ranks[rank.clamp(0, ranks.length - 1)].name),
                        initialValue: rank,
                        enabled: !sheet.buildLocked,
                        onSelected: (v) {
                          map[id] = v;
                          sheet.onChanged();
                        },
                        itemBuilder: (_) => [for (var i = 0; i < ranks.length; i++) PopupMenuItem(value: i, child: Text(s.pick(ranks[i].name)))],
                        child: SheetStyle.of(context).rankBoxes && ranks.length > 1
                            ? RankBoxes(rank: rank, letters: rankLetters([for (final r in ranks) r.name]))
                            : _RankPips(rank: rank, max: ranks.length - 1),
                      ),
                      const SizedBox(width: 8),
                      if (id == 'perception') ...[
                        Icon(Icons.search, size: 17, color: context.palette.accent),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: RuleTooltip(
                          title: s.pick(d['name']),
                          explanation: s.pick(d['description']),
                          child: Text(s.pick(d['name']), style: TextStyle(color: hot ? context.palette.danger : context.palette.ink)),
                        ),
                      ),
                      Text(sheet.attrAbbr(s, d['attribute'] as String?), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
                      const SizedBox(width: 10),
                      Tooltip(
                        message: sheet.breakdown(s, line),
                        child: SizedBox(
                          width: 52,
                          child: Text(
                            line.autoFail != null ? '✕' : signed(line.total),
                            textAlign: TextAlign.end,
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: hot ? context.palette.danger : context.palette.ink),
                          ),
                        ),
                      ),
                      if (line.mode != RollMode.normal)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Icon(
                            line.mode == RollMode.advantage ? Icons.arrow_upward : Icons.arrow_downward,
                            size: 14,
                            color: line.mode == RollMode.advantage ? context.palette.accent : context.palette.danger,
                          ),
                        )
                      else
                        const SizedBox(width: 18),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _RankPips extends StatelessWidget {
  const _RankPips({required this.rank, required this.max});
  final int rank;
  final int max;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 1; i <= (max < 1 ? 1 : max); i++)
        Container(
          width: 9,
          height: 9,
          margin: const EdgeInsets.only(right: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: i <= rank ? context.palette.accent : Colors.transparent,
            border: Border.all(color: context.palette.accent.withValues(alpha: 0.6)),
          ),
        ),
    ],
  );
}

// ---------------------------------------------------------------- Condições

class _Conditions extends StatelessWidget {
  const _Conditions({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final available = e.system.conditions.where((d) => c.condition(d['id'] as String) == null).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (c.conditions.isEmpty) Text(s.t('sheet.noConditions'), style: TextStyle(color: context.palette.inkMuted)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final active in c.conditions)
              Builder(
                builder: (context) {
                  final def = e.conditionDef(active.id);
                  if (def == null) return const SizedBox.shrink();
                  final valued = e.isValued(def);
                  return RuleTooltip(
                    title: s.pick(def['name']),
                    explanation: s.pick(def['description']),
                    child: InputChip(
                      avatar: def['source'] == 'bg3' ? Icon(Icons.star, size: 16, color: context.palette.danger) : null,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s.pick(def['name'])),
                          if (valued) ...[
                            const SizedBox(width: 6),
                            _TinyButton(
                              icon: Icons.remove,
                              onTap: () {
                                e.setConditionValue(c, active.id, active.value - 1);
                                sheet.onChanged();
                              },
                            ),
                            Text('${active.value}', style: const TextStyle(fontWeight: FontWeight.w800)),
                            _TinyButton(
                              icon: Icons.add,
                              onTap: () {
                                e.setConditionValue(c, active.id, active.value + 1);
                                sheet.onChanged();
                              },
                            ),
                          ],
                        ],
                      ),
                      onDeleted: () {
                        e.setConditionValue(c, active.id, 0);
                        sheet.onChanged();
                      },
                    ),
                  );
                },
              ),
            PopupMenuButton<String>(
              tooltip: s.t('sheet.addCondition'),
              onSelected: (id) {
                e.addCondition(c, id);
                sheet.onChanged();
              },
              itemBuilder: (_) => [
                for (final d in available)
                  PopupMenuItem(
                    value: d['id'] as String,
                    child: Row(
                      children: [
                        if (d['source'] == 'bg3')
                          Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: Icon(Icons.star, size: 14, color: context.palette.danger),
                          ),
                        Text(s.pick(d['name'])),
                      ],
                    ),
                  ),
              ],
              child: Chip(avatar: const Icon(Icons.add, size: 18), label: Text(s.t('sheet.addCondition'))),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Armadura

class _Armor extends StatelessWidget {
  const _Armor({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final cfg = e.armorCfg;
    final armor = e.armorOf(c);
    final shieldBonus = ((cfg['shield'] as Map?)?['bonus'] as num?) ?? 2;
    final vars = e.variables(c);

    String describe(Map a) {
      final traitNames = (cfg['traitNames'] as Map?) ?? const {};
      final speed = (a['speedPenalty'] as num?) ?? 0;
      return [
        s.t('armor.pfBonus', {'n': '${a['acBonus']}'}),
        if (a['dexCap'] != null) s.t('armor.pfCap', {'n': '${a['dexCap']}'}),
        if (a['checkPenalty'] != null) s.t('armor.pfCheck', {'n': signed(a['checkPenalty'] as num)}),
        if (speed > 0) '−${speed.toStringAsFixed(1).replaceAll('.0', '')} m',
        if (a['strength'] != null && a['strength'] != 0) s.t('armor.strength', {'n': signed(a['strength'] as num)}),
        for (final t in ((a['traits'] as List?) ?? const [])) s.pick(traitNames[t] ?? t),
      ].join(' · ');
    }

    final warnings = <String>[
      if (armor != null && !e.proficientIn(c, armor['category'] as String?) || c.shield && !e.proficientIn(c, 'shield')) s.t('armor.warnNonProf'),
      if (e.lacksStrengthFor(c)) s.t('armor.warnPfStrength', {'n': signed(armor!['strength'] as num)}),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AcLine(engine: e, character: c),
        // A armadura e o escudo vêm só do inventário (espaços de armadura e
        // mão secundária); aqui fica só o resumo.
        RuleTooltip(
          title: s.t('armor.title'),
          explanation: s.pick(cfg['rules']),
          child: Row(
            children: [
              Icon(Icons.shield_outlined, size: 18, color: context.palette.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  armor == null
                      ? '${s.t('armor.title')}: ${s.t('armor.none')}'
                      : '${s.t('armor.title')}: ${e.armorItemOf(c)?['name'] ?? s.pick(armor['name'])}  —  ${describe(armor)}',
                  style: TextStyle(color: armor == null || e.proficientIn(c, armor['category'] as String?) ? context.palette.ink : context.palette.danger),
                ),
              ),
            ],
          ),
        ),
        Text(s.t('armor.fromInventory', {'n': '$shieldBonus'}), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
        if ((vars['unarmored.ac'] ?? 0) > (vars['armor.ac'] ?? 0)) Text(s.t('armor.unarmored'), style: TextStyle(color: context.palette.accent, fontSize: 12)),
        for (final w in warnings)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber, size: 16, color: context.palette.danger),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(w, style: TextStyle(color: context.palette.danger, fontSize: 12)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
      ],
    );
  }
}

// ---------------------------------------------------------------- Golpes

/// Armas nas mãos com o bônus de ataque na moldura (corpo a corpo ou à
/// distância) e o dano; clique rola o ataque.
class _Strikes extends StatelessWidget {
  const _Strikes({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final p = context.palette;
    return Column(children: [
      for (final item in e.equippedWeapons(c))
        Builder(builder: (context) {
          final atk = e.attack(c, item);
          final ranged = atk.base['ranged'] == true;
          final name = '${item['name'] ?? s.pick(atk.base['name'])}';
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              key: ValueKey('strike-${item['id']}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => sheet.onRoll(name, atk.line),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: p.surface.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.accent.withValues(alpha: 0.4)),
                ),
                child: Row(children: [
                  Tooltip(message: sheet.breakdown(s, atk.line), child: StrikeFrame(ranged: ranged, text: signed(atk.line.total))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      DamageText('${s.t(ranged ? 'sheet.strikeRanged' : 'sheet.strikeMelee')} · ${atk.damage} ${damageLabel(s, e.system.raw['damageTypes'] as Map?, atk.damageType)}',
                          maxLines: 2, style: TextStyle(fontSize: 12, color: p.inkMuted)),
                    ]),
                  ),
                  Icon(Icons.casino, size: 18, color: p.accent),
                ]),
              ),
            ),
          );
        }),
    ]);
  }
}

// ---------------------------------------------------------------- Ajustes

class _Inputs extends StatelessWidget {
  const _Inputs({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final i in e.inputs)
          SizedBox(
            width: 190,
            child: RuleTooltip(
              title: s.pick(i['name']),
              explanation: s.pick(i['description']),
              child: i['type'] == 'rank'
                  ? DropdownButtonFormField<int>(
                      key: ValueKey('${c.id}-${i['id']}'),
                      initialValue: (c.inputs[i['id']] ?? i['default'] ?? 0).toInt(),
                      isExpanded: true,
                      decoration: InputDecoration(labelText: s.pick(i['name']), isDense: true),
                      items: [for (var r = 0; r < e.ranks.length; r++) DropdownMenuItem(value: r, child: Text(s.pick(e.ranks[r].name)))],
                      onChanged: (v) {
                        c.inputs[i['id'] as String] = v ?? 0;
                        sheet.onChanged();
                      },
                    )
                  : TextFormField(
                      key: ValueKey('${c.id}-${i['id']}'),
                      initialValue: '${c.inputs[i['id']] ?? i['default'] ?? 0}',
                      decoration: InputDecoration(labelText: s.pick(i['name']), isDense: true),
                      keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
                      onChanged: (v) {
                        final n = num.tryParse(v.replaceAll(',', '.'));
                        if (n == null) return;
                        final lost = e.maxHp(c) - c.hp;
                        c.inputs[i['id'] as String] = n;
                        c.hp = (e.maxHp(c) - lost).clamp(0, e.maxHp(c));
                        sheet.onChanged();
                      },
                    ),
            ),
          ),
      ],
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) => TextFormField(
    key: ValueKey('${sheet.character.id}-notes'),
    initialValue: sheet.character.notes,
    minLines: 3,
    maxLines: 8,
    onChanged: (v) {
      sheet.character.notes = v;
      sheet.onChanged();
    },
  );
}

/// Retrato (ou imagem do token) na ficha: clique para ver grande, trocar a imagem.
/// Aba Roleplay: token, imagem por extenso e a história do personagem.
class _RoleplayTab extends StatefulWidget {
  const _RoleplayTab({super.key, required this.sheet});
  final CharacterSheet sheet;

  static const fields = ['motivations', 'family', 'backstory', 'personality', 'flaws', 'appearance'];

  @override
  State<_RoleplayTab> createState() => _RoleplayTabState();
}

class _RoleplayTabState extends State<_RoleplayTab> {
  Timer? _save;

  @override
  void dispose() {
    if (_save?.isActive ?? false) {
      _save!.cancel();
      widget.sheet.onChanged();
    }
    super.dispose();
  }

  void _changed(String key, String value) {
    widget.sheet.character.roleplay[key] = value;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 700), widget.sheet.onChanged);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = widget.sheet.character;
    final wide = MediaQuery.sizeOf(context).width > 700;
    final images = Column(
      children: [
        _CharacterImage(sheet: widget.sheet, portrait: false, size: 96),
        const SizedBox(height: 4),
        Text(s.t('gen.tokenImage'), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
        const SizedBox(height: 12),
        _CharacterImage(sheet: widget.sheet, portrait: true, size: 180),
        const SizedBox(height: 4),
        Text(s.t('gen.portrait'), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
      ],
    );
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Regra de casa "Cicatrizes": escritas aqui sozinhas.
        if (((c.house['scars'] as List?) ?? const []).isNotEmpty) ...[
          SheetTitle(s.t('house.scars.title')),
          ScarList(character: c, isDm: widget.sheet.isDm, onChanged: () => setState(widget.sheet.onChanged), ink: context.palette.ink),
        ],
        for (final k in _RoleplayTab.fields) ...[
          SheetTitle(s.t('rp.$k')),
          TextFormField(
            initialValue: c.roleplay[k] ?? '',
            minLines: k == 'backstory' ? 5 : 2,
            maxLines: null,
            decoration: InputDecoration(hintText: s.t('rp.$k.hint'), isDense: true),
            onChanged: (v) => _changed(k, v),
          ),
        ],
      ],
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              images,
              const SizedBox(width: 20),
              Expanded(child: texts),
            ],
          )
        else ...[
          images,
          texts,
        ],
      ],
    );
  }
}

class _CharacterImage extends StatelessWidget {
  const _CharacterImage({required this.sheet, required this.portrait, this.size});
  final CharacterSheet sheet;
  final bool portrait;

  /// Largura (null = miniatura do cabeçalho).
  final double? size;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = sheet.character;
    final path = portrait ? c.portraitImage : c.tokenImage;
    final file = path != null && File(path).existsSync() ? File(path) : null;
    Future<void> change() async {
      final dest = await ImageStore.pickAndImport('characters');
      if (dest == null) return;
      if (portrait) {
        c.portraitImage = dest;
      } else {
        c.tokenImage = dest;
      }
      sheet.onChanged();
    }

    return Tooltip(
      message: s.t(portrait ? 'gen.portrait' : 'gen.tokenImage'),
      child: InkWell(
        borderRadius: BorderRadius.circular(portrait ? 8 : 40),
        onTap: file == null
            ? change
            : () => showDialog<void>(
                context: context,
                builder: (ctx) => Dialog(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
                        child: Image.file(file, fit: BoxFit.contain),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          change();
                        },
                        icon: const Icon(Icons.image_outlined),
                        label: Text(s.t('gen.changeImage')),
                      ),
                    ],
                  ),
                ),
              ),
        child: Container(
          width: size ?? (portrait ? 48 : 44),
          height: size == null ? (portrait ? 64 : 44) : (portrait ? size! * 4 / 3 : size),
          decoration: BoxDecoration(
            shape: portrait ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: portrait ? BorderRadius.circular(8) : null,
            color: Colors.black26,
            border: Border.all(color: context.palette.accent.withValues(alpha: 0.5)),
            image: file != null ? DecorationImage(image: FileImage(file), fit: BoxFit.cover) : null,
          ),
          child: file == null ? Icon(portrait ? Icons.portrait : Icons.account_circle_outlined, size: 20, color: context.palette.inkMuted) : null,
        ),
      ),
    );
  }
}
