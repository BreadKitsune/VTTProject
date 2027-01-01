import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../audio/music_engine.dart';
import '../core/image_store.dart';
import '../core/l10n.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Playlist da mesa (mestre): categorias, play por faixa, play automático e
/// volume geral das músicas para todos.
class MusicPanel extends StatelessWidget {
  const MusicPanel({
    super.key,
    required this.music,
    required this.onPlay,
    required this.onStop,
    required this.onChanged,
  });

  /// `campaign['music']`.
  final Map<String, dynamic> music;
  final void Function(Map<String, dynamic> track) onPlay;
  final VoidCallback onStop;
  final VoidCallback onChanged;

  List<Map<String, dynamic>> get tracks {
    final raw = music['tracks'];
    if (raw is List<Map<String, dynamic>>) return raw;
    final l = ((raw as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    music['tracks'] = l;
    return l;
  }

  static IconData icon(String cat) => switch (cat) {
        'calm' => Icons.spa_outlined,
        'exploration' => Icons.explore_outlined,
        'combat_normal' => Icons.sports_kabaddi,
        'combat_advantage' => Icons.trending_up,
        'combat_disadvantage' => Icons.trending_down,
        _ => Icons.library_music_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final now = music['now'] as Map?;
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
        child: ListTile(
          leading: Icon(now == null ? Icons.music_off : Icons.graphic_eq, color: HubColors.gold),
          title: Text(now == null ? s.t('music.silence') : '${now['title']}'),
          subtitle: now == null ? null : Text(s.t('music.cat.${now['category']}')),
          trailing: now == null ? null : IconButton(icon: const Icon(Icons.stop), onPressed: onStop),
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.auto_mode, color: HubColors.gold),
        title: Text(s.t('music.auto')),
        subtitle: Text(s.t('music.autoHint'), style: const TextStyle(fontSize: 12)),
        value: music['auto'] == true,
        onChanged: (v) {
          music['auto'] = v;
          onChanged();
        },
      ),
      Row(children: [
        const Icon(Icons.volume_down, color: HubColors.textMuted),
        Expanded(
          child: Slider(
            value: ((music['volume'] as num?) ?? 0.8).toDouble(),
            divisions: 20,
            label: '${(((music['volume'] as num?) ?? 0.8) * 100).round()}%',
            onChanged: (v) {
              music['volume'] = v;
              onChanged();
            },
          ),
        ),
        Tooltip(message: s.t('music.dmVolumeHint'), child: const Icon(Icons.info_outline, size: 18, color: HubColors.textMuted)),
      ]),
      for (final cat in musicCategories) ...[
        Row(children: [
          Icon(icon(cat), size: 18, color: HubColors.gold),
          const SizedBox(width: 6),
          Expanded(child: SectionTitle(s.t('music.cat.$cat'))),
          IconButton(
            tooltip: s.t('music.addFile'),
            icon: const Icon(Icons.audio_file_outlined, size: 20),
            onPressed: () => _addFile(context, cat),
          ),
          IconButton(
            tooltip: s.t('music.addLink'),
            icon: const Icon(Icons.link, size: 20),
            onPressed: () => _addLink(context, cat),
          ),
        ]),
        for (final t in tracks.where((t) => t['category'] == cat))
          Row(children: [
            IconButton(
              tooltip: s.t('music.play'),
              icon: Icon(now?['trackId'] == t['id'] ? Icons.equalizer : Icons.play_arrow,
                  color: now?['trackId'] == t['id'] ? HubColors.gold : null),
              onPressed: () => onPlay(t),
            ),
            Icon(t['kind'] == 'file' ? Icons.audiotrack : Icons.public, size: 14, color: HubColors.textMuted),
            const SizedBox(width: 4),
            Expanded(
              child: Tooltip(
                message: t['kind'] == 'url' && !isDirectAudioUrl('${t['source']}') ? s.t('music.externalHint') : '${t['source']}',
                child: Text('${t['title']}', overflow: TextOverflow.ellipsis),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 16),
              onPressed: () {
                tracks.remove(t);
                onChanged();
              },
            ),
          ]),
        if (!tracks.any((t) => t['category'] == cat))
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 4),
            child: Text(s.t('music.empty'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ),
      ],
      const SizedBox(height: 8),
      Text(s.t('music.linksNote'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
    ]);
  }

  Future<void> _addFile(BuildContext context, String cat) async {
    final files = await FilePicker.pickFiles(type: FileType.audio);
    final path = files.firstOrNull?.path;
    if (path == null) return;
    final dest = await ImageStore.import(path, 'music');
    tracks.add({
      'id': DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      'title': p.basenameWithoutExtension(path),
      'category': cat,
      'kind': 'file',
      'source': dest,
    });
    onChanged();
  }

  Future<void> _addLink(BuildContext context, String cat) async {
    final s = context.strings;
    final url = TextEditingController();
    final title = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true,
        title: Text(s.t('music.addLink')),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: url, autofocus: true, decoration: const InputDecoration(labelText: 'URL')),
            TextField(controller: title, decoration: InputDecoration(labelText: s.t('music.title'))),
            const SizedBox(height: 8),
            Text(s.t('music.linksNote'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
        ],
      ),
    );
    if (ok != true || url.text.trim().isEmpty) return;
    if (!isDirectAudioUrl(url.text.trim())) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('music.onlyDirect'))));
      }
      return;
    }
    tracks.add({
      'id': DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      'title': title.text.trim().isEmpty ? url.text.trim() : title.text.trim(),
      'category': cat,
      'kind': 'url',
      'source': url.text.trim(),
    });
    onChanged();
  }
}
