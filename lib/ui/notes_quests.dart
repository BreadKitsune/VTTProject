import 'package:material_ui/material_ui.dart';

import '../core/json_util.dart';
import '../core/l10n.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';
import '../core/identity.dart';
import 'widgets/player_name.dart';

/// Anotações da campanha (`campaign['notebook']` e `campaign['dmNotebook']`).
///
/// - Cada jogador tem as próprias (`notebook.players[nome]`), salvas no save
///   do mestre: voltam nas próximas sessões. O mestre lê as de todos.
/// - Gerais (`notebook.general`): o mestre escreve, todos leem.
/// - Escondidas (`dmNotebook`): só o mestre; nunca saem pela rede.
///
/// Cada anotação: `{id, title, text, at}`.
class NotebookPanel extends StatelessWidget {
  const NotebookPanel({
    super.key,
    required this.notebook,
    required this.hidden,
    required this.isDm,
    required this.player,
    required this.onChanged,
  });

  final Map<String, dynamic> notebook;
  final List<Map<String, dynamic>> hidden;
  final bool isDm;
  final String player;
  final VoidCallback onChanged;

  /// Mapa editável em `parent[key]` (cópia aberta se vier de tipo fechado).
  static Map<String, dynamic> mapIn(Map<String, dynamic> parent, String key) {
    final raw = parent[key];
    if (raw is Map<String, dynamic> && raw is! Map<String, Object>) return raw;
    return parent[key] = mutableMap(raw);
  }

  static List<Map<String, dynamic>> notesIn(Map<String, dynamic> parent, String key) {
    final raw = parent[key];
    if (raw is List<Map<String, dynamic>> && raw.every(isOpenJson)) return raw;
    final list = [for (final n in raw is List ? raw : const []) if (n is Map) mutableMap(n)];
    parent[key] = list;
    return list;
  }

  Map<String, dynamic> get _players => mapIn(notebook, 'players');

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final general = notesIn(notebook, 'general');
    final players = _players;
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (!isDm) ...[
        _NoteSection(
          key: const ValueKey('notes-mine'),
          title: s.t('notes.mine'),
          hint: s.t('notes.mineHint'),
          notes: notesIn(players, player),
          editable: true,
          onChanged: onChanged,
        ),
        if (general.isNotEmpty) _NoteSection(title: s.t('notes.general'), notes: general),
      ] else ...[
        _NoteSection(
          key: const ValueKey('notes-general'),
          title: s.t('notes.general'),
          hint: s.t('notes.generalHint'),
          notes: general,
          editable: true,
          onChanged: onChanged,
        ),
        _NoteSection(
          key: const ValueKey('notes-hidden'),
          title: s.t('notes.hidden'),
          hint: s.t('notes.hiddenHint'),
          icon: Icons.visibility_off_outlined,
          notes: hidden,
          editable: true,
          onChanged: onChanged,
        ),
        SectionTitle(s.t('notes.players')),
        if (!players.values.any((v) => v is List && v.isNotEmpty))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(s.t('notes.noPlayers'), style: const TextStyle(color: HubColors.textMuted)),
          ),
        for (final name in players.keys.toList()..sort((a, b) => PlayerNames.of(a).compareTo(PlayerNames.of(b))))
          if (notesIn(players, name).isNotEmpty)
            Card(
              child: ExpansionTile(
                key: ValueKey('notes-player-$name'),
                leading: const Icon(Icons.person_outline, color: HubColors.gold),
                title: PlayerNameText(name),
                subtitle: Text('${notesIn(players, name).length}', style: const TextStyle(fontSize: 11)),
                childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                children: [for (final n in notesIn(players, name)) _NoteCard(note: n)],
              ),
            ),
      ],
    ]);
  }
}

class _NoteSection extends StatelessWidget {
  const _NoteSection({super.key, required this.title, required this.notes, this.hint, this.icon, this.editable = false, this.onChanged});
  final String title;
  final String? hint;
  final IconData? icon;
  final List<Map<String, dynamic>> notes;
  final bool editable;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (icon != null) ...[Icon(icon, size: 16, color: HubColors.textMuted), const SizedBox(width: 6)],
        Expanded(child: SectionTitle(title)),
        if (editable)
          IconButton(
            key: ValueKey('notes-add-${key is ValueKey ? (key! as ValueKey).value : title}'),
            tooltip: s.t('notes.new'),
            icon: const Icon(Icons.note_add_outlined, color: HubColors.gold),
            onPressed: () async {
              final n = await editNote(context, null);
              if (n == null) return;
              notes.insert(0, n);
              onChanged?.call();
            },
          ),
      ]),
      if (hint != null) Text(hint!, style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      if (notes.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(s.t('notes.empty'), style: const TextStyle(color: HubColors.textMuted)),
        ),
      for (final n in notes)
        _NoteCard(
          note: n,
          onEdit: !editable
              ? null
              : () async {
                  final e = await editNote(context, n);
                  if (e == null) return;
                  n
                    ..clear()
                    ..addAll(e);
                  onChanged?.call();
                },
          onDelete: !editable
              ? null
              : () async {
                  final ok = await _confirm(context, s.t('notes.deleteConfirm', {'title': '${n['title'] ?? ''}'}));
                  if (!ok) return;
                  notes.remove(n);
                  onChanged?.call();
                },
        ),
      const SizedBox(height: 12),
    ]);
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note, this.onEdit, this.onDelete});
  final Map<String, dynamic> note;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final title = '${note['title'] ?? ''}'.trim();
    final text = '${note['text'] ?? ''}'.trim();
    return Card(
      key: ValueKey('note-${note['id']}'),
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (title.isNotEmpty) Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                if (text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: const TextStyle(height: 1.35))),
              ]),
            ),
            if (onDelete != null)
              IconButton(
                tooltip: s.t('notes.delete'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: onDelete,
              ),
          ]),
        ),
      ),
    );
  }
}

Future<bool> _confirm(BuildContext context, String text) async {
  final s = context.strings;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.confirm'))),
      ],
    ),
  );
  return ok == true;
}

String _newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

/// Editor de uma anotação (título e texto). Null = cancelada ou vazia.
Future<Map<String, dynamic>?> editNote(BuildContext context, Map<String, dynamic>? note) async {
  final s = context.strings;
  final title = TextEditingController(text: '${note?['title'] ?? ''}');
  final text = TextEditingController(text: '${note?['text'] ?? ''}');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(scrollable: true,
      title: Text(s.t(note == null ? 'notes.new' : 'notes.edit')),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: const ValueKey('note-title'), controller: title, autofocus: true, decoration: InputDecoration(labelText: s.t('notes.title'))),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('note-text'),
            controller: text,
            minLines: 4,
            maxLines: 14,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(labelText: s.t('notes.text'), alignLabelWithHint: true),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
        FilledButton(key: const ValueKey('note-save'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
      ],
    ),
  );
  if (ok != true || (title.text.trim().isEmpty && text.text.trim().isEmpty)) return null;
  return {
    'id': note?['id'] ?? _newId(),
    'title': title.text.trim(),
    'text': text.text.trim(),
    'at': DateTime.now().toIso8601String(),
  };
}

// ------------------------------------------------------------------ objetivos

/// Objetivos da campanha (`campaign['quests']`): `{items: [...], shown, shownAt}`.
/// Cada objetivo: `{id, title, description, rewards, done, secret}`.
/// Recompensas são só texto: o mestre entrega à mão (nada é dado sozinho).
class QuestsPanel extends StatelessWidget {
  const QuestsPanel({
    super.key,
    required this.quests,
    required this.isDm,
    required this.onChanged,
    this.dismissed = false,
    this.onReopen,
  });

  final Map<String, dynamic> quests;
  final bool isDm;
  final VoidCallback onChanged;

  /// O objetivo atual foi fechado nesta tela (botão para mostrar de novo).
  final bool dismissed;
  final VoidCallback? onReopen;

  static List<Map<String, dynamic>> itemsOf(Map<String, dynamic> quests) => NotebookPanel.notesIn(quests, 'items');

  void _show(Map<String, dynamic>? q) {
    quests['shown'] = q?['id'];
    quests['shownAt'] = q == null ? null : DateTime.now().toIso8601String();
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final items = itemsOf(quests);
    final done = items.where((q) => q['done'] == true).length;
    final shown = quests['shown'];
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        Expanded(
          child: Text(items.isEmpty ? s.t('quests.empty') : s.t('quests.progress', {'done': '$done', 'total': '${items.length}'}),
              style: const TextStyle(color: HubColors.textMuted)),
        ),
        if (isDm)
          FilledButton.icon(
            key: const ValueKey('quest-new'),
            icon: const Icon(Icons.add_task),
            label: Text(s.t('quests.new')),
            onPressed: () async {
              final q = await editQuest(context, null);
              if (q == null) return;
              items.add(q);
              onChanged();
            },
          ),
      ]),
      if (dismissed && onReopen != null && items.any((q) => q['id'] == shown))
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('quest-reopen'),
            onPressed: onReopen,
            icon: const Icon(Icons.flag_outlined),
            label: Text(s.t('quests.reopen')),
          ),
        ),
      const SizedBox(height: 8),
      for (final q in items)
        Card(
          key: ValueKey('quest-${q['id']}'),
          shape: shown == q['id']
              ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: HubColors.gold, width: 1.5))
              : null,
          child: ExpansionTile(
            leading: Checkbox(
              key: ValueKey('quest-done-${q['id']}'),
              value: q['done'] == true,
              onChanged: !isDm
                  ? null
                  : (v) {
                      q['done'] = v == true;
                      onChanged();
                    },
            ),
            title: Text(
              '${q['title'] ?? ''}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                decoration: q['done'] == true ? TextDecoration.lineThrough : null,
                color: q['done'] == true ? HubColors.textMuted : HubColors.text,
              ),
            ),
            subtitle: (shown == q['id'] || q['secret'] == true)
                ? Text(
                    [
                      if (shown == q['id']) s.t('quests.current'),
                      if (q['secret'] == true) s.t('quests.secretTag'),
                    ].join(' · '),
                    style: const TextStyle(fontSize: 11, color: HubColors.gold),
                  )
                : null,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              QuestDetails(quest: q),
              if (isDm)
                Wrap(spacing: 4, children: [
                  TextButton.icon(
                    key: ValueKey('quest-show-${q['id']}'),
                    onPressed: q['secret'] == true ? null : () => _show(shown == q['id'] ? null : q),
                    icon: Icon(shown == q['id'] ? Icons.desktop_access_disabled_outlined : Icons.cast_outlined, size: 18),
                    label: Text(s.t(shown == q['id'] ? 'quests.hideAll' : 'quests.show')),
                  ),
                  TextButton.icon(
                    key: ValueKey('quest-edit-${q['id']}'),
                    onPressed: () async {
                      final e = await editQuest(context, q);
                      if (e == null) return;
                      q
                        ..clear()
                        ..addAll(e);
                      if (q['secret'] == true && shown == q['id']) quests['shown'] = null;
                      onChanged();
                    },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(s.t('quests.edit')),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      if (!await _confirm(context, '${s.t('quests.delete')}: ${q['title'] ?? ''}?')) return;
                      items.remove(q);
                      if (shown == q['id']) quests['shown'] = null;
                      onChanged();
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(s.t('quests.delete')),
                  ),
                ]),
            ],
          ),
        ),
    ]);
  }
}

/// Descrição e recompensas de um objetivo.
class QuestDetails extends StatelessWidget {
  const QuestDetails({super.key, required this.quest});
  final Map<String, dynamic> quest;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final desc = '${quest['description'] ?? ''}'.trim();
    final rewards = '${quest['rewards'] ?? ''}'.trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (desc.isNotEmpty) Text(desc, style: const TextStyle(height: 1.35)),
      if (rewards.isNotEmpty) ...[
        const SizedBox(height: 8),
        Row(children: [
          const Icon(Icons.card_giftcard, size: 16, color: HubColors.gold),
          const SizedBox(width: 6),
          Text(s.t('quests.rewards'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
        ]),
        Padding(padding: const EdgeInsets.only(top: 2), child: Text(rewards, style: const TextStyle(height: 1.35))),
        Text(s.t('quests.rewardsNote'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      ],
    ]);
  }
}

/// Editor de objetivo (mestre). Null = cancelado.
Future<Map<String, dynamic>?> editQuest(BuildContext context, Map<String, dynamic>? quest) async {
  final s = context.strings;
  final title = TextEditingController(text: '${quest?['title'] ?? ''}');
  final desc = TextEditingController(text: '${quest?['description'] ?? ''}');
  final rewards = TextEditingController(text: '${quest?['rewards'] ?? ''}');
  var secret = quest?['secret'] == true;
  var done = quest?['done'] == true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(s.t(quest == null ? 'quests.new' : 'quests.edit')),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(key: const ValueKey('quest-title'), controller: title, autofocus: true, decoration: InputDecoration(labelText: s.t('quests.title'))),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('quest-description'),
                controller: desc,
                minLines: 3,
                maxLines: 10,
                decoration: InputDecoration(labelText: s.t('quests.description'), alignLabelWithHint: true),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('quest-rewards'),
                controller: rewards,
                minLines: 2,
                maxLines: 8,
                decoration: InputDecoration(labelText: s.t('quests.rewards'), helperText: s.t('quests.rewardsNote'), alignLabelWithHint: true),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: done,
                title: Text(s.t('quests.done')),
                onChanged: (v) => setD(() => done = v == true),
              ),
              CheckboxListTile(
                key: const ValueKey('quest-secret'),
                contentPadding: EdgeInsets.zero,
                value: secret,
                title: Text(s.t('quests.secret')),
                onChanged: (v) => setD(() => secret = v == true),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
          FilledButton(key: const ValueKey('quest-save'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
        ],
      ),
    ),
  );
  if (ok != true || title.text.trim().isEmpty) return null;
  return {
    'id': quest?['id'] ?? _newId(),
    'title': title.text.trim(),
    'description': desc.text.trim(),
    'rewards': rewards.text.trim(),
    'done': done,
    'secret': secret,
  };
}

/// Objetivo atual na tela de todos. O X (canto superior esquerdo) fecha só
/// nesta tela.
class QuestBanner extends StatelessWidget {
  const QuestBanner({super.key, required this.quest, required this.onClose});
  final Map<String, dynamic> quest;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final done = quest['done'] == true;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Material(
        color: HubColors.panel.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(12),
        elevation: 6,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: HubColors.gold.withValues(alpha: 0.7)),
          ),
          padding: const EdgeInsets.fromLTRB(4, 4, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              IconButton(
                key: const ValueKey('quest-banner-close'),
                tooltip: s.t('quests.closeLocal'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: onClose,
              ),
              Icon(done ? Icons.task_alt : Icons.flag_outlined, size: 18, color: HubColors.gold),
              const SizedBox(width: 6),
              Text(s.t('quests.current'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            ]),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  '${quest['title'] ?? ''}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: HubColors.gold,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(child: QuestDetails(quest: quest)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
