import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/identity.dart';
import '../core/l10n.dart';
import '../core/settings.dart';
import 'theme.dart';
import 'widgets/campaign_thumb.dart';
import 'widgets/player_name.dart';

/// Cores para escolher a favorita (régua, alertas e o nome nas rolagens).
const profileColors = [
  0xFFFFD54F, 0xFFFF8A65, 0xFFE57373, 0xFFF06292, 0xFFBA68C8, 0xFF9575CD,
  0xFF7986CB, 0xFF64B5F6, 0xFF4DD0E1, 0xFF4DB6AC, 0xFF81C784, 0xFFDCE775,
];

/// Perfil do jogador: foto, nome e cor. Devolve true se salvou.
Future<bool> showProfileDialog(BuildContext context, {bool firstTime = false}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: !firstTime,
    builder: (_) => _ProfileDialog(firstTime: firstTime),
  );
  return saved == true;
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({required this.firstTime});
  final bool firstTime;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  final _u = UserProfile.instance;
  late final _name = TextEditingController(text: _u.name);
  late int _color = _u.color;
  late String? _avatar = _u.avatar;
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final png = await pickImagePng(max: 128);
    if (png != null && mounted) setState(() => _avatar = base64Encode(png));
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final settings = AppSettingsScope.maybeOf(context);
    await _u.update(name: _name.text, color: _color, avatar: _avatar, clearAvatar: _avatar == null);
    settings?.pingColor = _color; // a régua e os alertas usam a cor favorita
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return AlertDialog(
      title: Text(s.t(widget.firstTime ? 'profile.firstTitle' : 'profile.title')),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.firstTime) ...[
              Text(s.t('profile.firstText'), style: const TextStyle(color: HubColors.textMuted)),
              const SizedBox(height: 12),
            ],
            Row(children: [
              InkWell(
                key: const ValueKey('profile-avatar'),
                customBorder: const CircleBorder(),
                onTap: _pick,
                child: ValueListenableBuilder(
                  valueListenable: _name,
                  builder: (_, v, _) => PlayerAvatar(avatar: _avatar, name: v.text, color: _color, radius: 36),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.image_outlined, size: 18), label: Text(s.t('profile.photo'))),
                  if (_avatar != null)
                    TextButton(onPressed: () => setState(() => _avatar = null), child: Text(s.t('profile.photoRemove'))),
                ]),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('profile-name'),
              controller: _name,
              maxLength: 24,
              autofocus: widget.firstTime,
              decoration: InputDecoration(labelText: s.t('profile.name'), prefixIcon: const Icon(Icons.person)),
              validator: (v) {
                final n = (v ?? '').trim();
                if (n.isEmpty) return s.t('join.err.name');
                if (n.toUpperCase() == 'DM') return s.t('join.err.nameDm');
                return null;
              },
              onFieldSubmitted: (_) => _save(),
            ),
            Text(s.t('profile.color')),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in profileColors)
                InkWell(
                  onTap: () => setState(() => _color = c),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: _color == c ? Colors.white : Colors.white24, width: _color == c ? 3 : 1),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            Text(s.t('profile.colorHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.t('common.cancel'))),
        FilledButton(key: const ValueKey('profile-save'), onPressed: _save, child: Text(s.t('common.save'))),
      ],
    );
  }
}

/// Campanhas em que o jogador já entrou (nome e imagem).
Future<void> showVisitedCampaigns(BuildContext context) => showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: UserProfile.instance,
        builder: (ctx, _) {
          final s = ctx.strings;
          final list = UserProfile.instance.visited;
          return AlertDialog(
            title: Text(s.t('profile.visited')),
            content: SizedBox(
              width: 440,
              child: list.isEmpty
                  ? Text(s.t('profile.visitedNone'), style: const TextStyle(color: HubColors.textMuted))
                  : ListView(shrinkWrap: true, children: [
                      for (final v in list)
                        ListTile(
                          leading: CampaignThumb(
                            systemId: '${v['system'] ?? ''}',
                            bytes: _thumb(v['thumb']),
                            size: 44,
                          ),
                          title: Text('${v['name'] ?? '?'}'),
                          subtitle: Text(s.t('profile.visitedAt', {'date': _date(v['at'])})),
                          trailing: IconButton(
                            tooltip: s.t('profile.visitedForget'),
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => UserProfile.instance.forget('${v['id']}'),
                          ),
                        ),
                    ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
          );
        },
      ),
    );

Uint8List? _thumb(Object? b64) {
  if (b64 is! String || b64.isEmpty) return null;
  try {
    return base64Decode(b64);
  } catch (_) {
    return null;
  }
}

String _date(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '?';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Cartão do perfil (configurações e tela de entrar na partida).
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, this.showVisited = true});
  final bool showVisited;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: UserProfile.instance,
        builder: (context, _) {
          final s = context.strings;
          final u = UserProfile.instance;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  PlayerAvatar(avatar: u.avatar, name: u.name, color: u.color, radius: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(u.name.isEmpty ? s.t('profile.noName') : u.name,
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: Color(u.color))),
                      Text(s.t('profile.idHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                    ]),
                  ),
                  TextButton.icon(
                    key: const ValueKey('profile-edit'),
                    onPressed: () => showProfileDialog(context),
                    icon: const Icon(Icons.edit, size: 18),
                    label: Text(s.t('profile.edit')),
                  ),
                ]),
                if (showVisited)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('profile-visited'),
                      onPressed: () => showVisitedCampaigns(context),
                      icon: const Icon(Icons.history, size: 18),
                      label: Text('${s.t('profile.visited')} (${u.visited.length})'),
                    ),
                  ),
              ]),
            ),
          );
        },
      );
}
