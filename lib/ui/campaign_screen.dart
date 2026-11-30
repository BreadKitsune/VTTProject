import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dice.dart';
import '../core/l10n.dart';
import '../core/platform.dart';
import '../games/game_system.dart';
import '../saves/save_repository.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Tela da campanha. Nesta etapa mostra as regras carregadas do JSON,
/// um rolador de dados e o autosave de 5 em 5 minutos. A mesa virtual
/// (mapa, tokens, fichas, combate) entra na próxima etapa.
class CampaignScreen extends StatefulWidget {
  const CampaignScreen({
    super.key,
    required this.save,
    required this.system,
    required this.saves,
  });

  final SaveGame save;
  final GameSystem system;
  final SaveRepository saves;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  late final Autosave _autosave = Autosave(() => _save(silent: true));
  final _roller = DiceRoller();
  final _diceController = TextEditingController(text: '1d20');
  DateTime? _lastSaved;

  List<dynamic> get _rollLog =>
      (widget.save.campaign['rollLog'] as List?) ??
      (widget.save.campaign['rollLog'] = <dynamic>[]);

  @override
  void initState() {
    super.initState();
    _lastSaved = widget.save.updatedAt;
    _autosave.start();
  }

  @override
  void dispose() {
    _autosave.stop();
    _save(silent: true);
    _diceController.dispose();
    super.dispose();
  }

  Future<void> _save({bool silent = false}) async {
    await widget.saves.save(widget.save);
    _lastSaved = widget.save.updatedAt;
    if (!mounted) return;
    setState(() {});
    if (!silent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('campaign.saved'))));
    }
  }

  void _roll(String expr) {
    try {
      final r = _roller.roll(expr);
      setState(() {
        _rollLog.insert(0, {
          'expr': expr,
          'total': r.total,
          'detail': r.breakdown,
          'crit': r.isNatural20 ? 'nat20' : (r.isNatural1 ? 'nat1' : null),
          'at': DateTime.now().toIso8601String(),
        });
        if (_rollLog.length > 100) _rollLog.removeRange(100, _rollLog.length);
      });
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _host() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _HostDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final sys = widget.system;
    final wide = MediaQuery.sizeOf(context).width > 900;
    final t = _lastSaved;
    final savedLabel = t == null
        ? ''
        : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

    final rules = _RulesView(system: sys);
    final dice = _DicePanel(
      system: sys,
      controller: _diceController,
      log: _rollLog,
      onRoll: _roll,
    );

    return DefaultTabController(
      length: 2,
      child: HubScaffold(
        title: '${widget.save.campaignName} · ${sys.shortName}',
        maxWidth: 1300,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Tooltip(
              message: s.t('campaign.autosave'),
              child: Row(children: [
                const Icon(Icons.autorenew, size: 18, color: HubColors.textMuted),
                const SizedBox(width: 4),
                Text(savedLabel, style: const TextStyle(color: HubColors.textMuted)),
              ]),
            ),
          ),
          IconButton(
            tooltip: s.t('common.save'),
            onPressed: _save,
            icon: const Icon(Icons.save),
          ),
          IconButton(
            tooltip: s.t('campaign.host'),
            onPressed: _host,
            icon: const Icon(Icons.wifi_tethering),
          ),
          const SizedBox(width: 8),
        ],
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    const Icon(Icons.map_outlined, color: HubColors.gold),
                    const SizedBox(width: 12),
                    Expanded(child: Text(s.t('campaign.tablePreview'))),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 3, child: rules),
                          const SizedBox(width: 12),
                          SizedBox(width: 360, child: dice),
                        ],
                      )
                    : Column(children: [
                        TabBar(tabs: [
                          Tab(text: s.t('campaign.rules')),
                          Tab(text: s.t('campaign.dice')),
                        ]),
                        Expanded(child: TabBarView(children: [rules, dice])),
                      ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Um termo de regra com explicação: no desktop aparece ao passar o mouse
/// (após ~1 s); no celular aparece ao tocar.
class RuleTerm extends StatelessWidget {
  const RuleTerm({super.key, required this.label, required this.explanation, this.leading});

  final String label;
  final String explanation;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final chip = Chip(
      avatar: leading,
      label: Text(label),
      side: BorderSide(
        color: explanation.isEmpty
            ? Colors.transparent
            : HubColors.gold.withValues(alpha: 0.4),
      ),
    );
    if (explanation.isEmpty) return chip;
    return Tooltip(
      triggerMode: isMobile ? TooltipTriggerMode.tap : null,
      showDuration: isMobile ? const Duration(seconds: 6) : null,
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.all(12),
      richMessage: TextSpan(children: [
        TextSpan(
          text: '$label\n',
          style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold),
        ),
        TextSpan(text: explanation),
      ]),
      child: chip,
    );
  }
}

class _RulesView extends StatelessWidget {
  const _RulesView({required this.system});

  final GameSystem system;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final prog = system.progression;
    final combat = system.combat;
    final prof = system.proficiency;
    final ranks = (prof['ranks'] as List?)?.whereType<Map>().toList() ?? const [];
    final actions = (combat['actions'] as List?)?.whereType<Map>().toList() ?? const [];
    final skillsByAttr = <String, List<Map<String, dynamic>>>{};
    for (final sk in system.skills) {
      skillsByAttr.putIfAbsent(sk['attribute']?.toString() ?? '-', () => []).add(sk);
    }

    return Card(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        children: [
          SectionTitle(s.t('campaign.attributes')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in system.attributes)
              RuleTerm(
                leading: CircleAvatar(
                  backgroundColor: HubColors.goldDeep,
                  child: Text(s.pick(a['abbr']),
                      style: const TextStyle(fontSize: 9, color: Colors.black)),
                ),
                label: s.pick(a['name']),
                explanation: s.pick(a['description']),
              ),
          ]),
          if (system.skills.isNotEmpty) ...[
            SectionTitle(s.t('campaign.skills')),
            for (final entry in skillsByAttr.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final sk in entry.value)
                    RuleTerm(
                      label: '${s.pick(sk['name'])} (${_abbr(s, entry.key)})',
                      explanation: s.pick(sk['description']),
                    ),
                ]),
              ),
          ],
          if (ranks.isNotEmpty) ...[
            SectionTitle(s.t('campaign.ranks')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final r in ranks)
                RuleTerm(
                  label: '${s.pick(r['name'])} (+${r['bonus']}${r['addLevel'] == true ? ' + nv' : ''})',
                  explanation: s.pick(r['description']),
                ),
            ]),
          ],
          if (actions.isNotEmpty || combat['initiative'] != null) ...[
            SectionTitle(s.t('campaign.actions')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (combat['initiative'] is Map)
                RuleTerm(
                  leading: const Icon(Icons.bolt, size: 18),
                  label: '${s.t('campaign.initiative')}: ${(combat['initiative'] as Map)['roll']}',
                  explanation: s.pick((combat['initiative'] as Map)['description']),
                ),
              for (final a in actions)
                RuleTerm(
                  label: '${s.pick(a['name'])}${a['perTurn'] != null ? ' ×${a['perTurn']}' : ''}',
                  explanation: s.pick(a['description']),
                ),
            ]),
          ],
          if (prog.isNotEmpty) ...[
            SectionTitle(s.t('campaign.progression')),
            Text(
              '${s.t('campaign.maxLevel')}: ${prog['maxLevel'] ?? '-'} · '
              '${((prog['modes'] as List?) ?? const []).map((m) => m == 'xp' ? 'XP' : (s.language == AppLanguage.pt ? 'Marcos' : 'Milestones')).join(' / ')}',
            ),
          ],
          if (system.conditions.isNotEmpty) ...[
            SectionTitle(s.t('campaign.conditions')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in system.conditions)
                RuleTerm(
                  leading: c['source'] == 'bg3'
                      ? const Icon(Icons.star, size: 16, color: HubColors.ember)
                      : null,
                  label: s.pick(c['name']),
                  explanation: s.pick(c['description']),
                ),
            ]),
          ],
          if (system.license != null)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text(system.license!,
                  style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            ),
        ],
      ),
    );
  }

  String _abbr(AppStrings s, String attrId) {
    final a = system.attributes.where((a) => a['id'] == attrId).firstOrNull;
    return a == null ? attrId : s.pick(a['abbr']);
  }
}

class _DicePanel extends StatelessWidget {
  const _DicePanel({
    required this.system,
    required this.controller,
    required this.log,
    required this.onRoll,
  });

  final GameSystem system;
  final TextEditingController controller;
  final List<dynamic> log;
  final ValueChanged<String> onRoll;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final types = ((system.dice['types'] as List?) ?? const ['d4', 'd6', 'd8', 'd10', 'd12', 'd20', 'd100'])
        .map((e) => e.toString())
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(s.t('campaign.dice')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final d in types)
                ActionChip(
                  avatar: const Icon(Icons.casino, size: 16),
                  label: Text(d),
                  onPressed: () => onRoll('1$d'),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9dDkKhHlL+\-% ]')),
                  ],
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: s.t('campaign.rollHint'),
                  ),
                  onSubmitted: onRoll,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => onRoll(controller.text),
                child: Text(s.t('campaign.roll')),
              ),
            ]),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: log.length,
                itemBuilder: (_, i) {
                  final e = log[i] as Map;
                  final crit = e['crit'];
                  final color = crit == 'nat20'
                      ? HubColors.gold
                      : crit == 'nat1'
                          ? HubColors.ember
                          : HubColors.text;
                  return AnimatedOpacity(
                    opacity: max(0.35, 1 - i * 0.08),
                    duration: const Duration(milliseconds: 200),
                    child: ListTile(
                      dense: true,
                      leading: Text('${e['total']}',
                          style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: color)),
                      title: Text('${e['expr']}'),
                      subtitle: Text('${e['detail']}'),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HostDialog extends StatefulWidget {
  const _HostDialog();

  @override
  State<_HostDialog> createState() => _HostDialogState();
}

class _HostDialogState extends State<_HostDialog> {
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  late final String _code = List.generate(
      8, (_) => _alphabet[Random.secure().nextInt(_alphabet.length)]).join();
  final _password = TextEditingController();
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final valid = _password.text.length >= 4;
    return AlertDialog(
      title: Text(context.tr('host.title')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.tr('host.code'),
                style: const TextStyle(color: HubColors.textMuted)),
            Row(children: [
              SelectableText(_code,
                  style: const TextStyle(
                      fontFamily: headingFont,
                      fontSize: 34,
                      letterSpacing: 6,
                      color: HubColors.gold)),
              IconButton(
                icon: const Icon(Icons.copy),
                onPressed: () => Clipboard.setData(ClipboardData(text: _code)),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              enabled: !_opened,
              decoration: InputDecoration(labelText: context.tr('host.password')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text(context.tr('host.note'),
                style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('common.close'))),
        FilledButton(
          onPressed: valid && !_opened ? () => setState(() => _opened = true) : null,
          child: Text(_opened ? 'DM ✓' : context.tr('host.start')),
        ),
      ],
    );
  }
}
