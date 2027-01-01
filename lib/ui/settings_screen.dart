import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/temp_cleaner.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import 'credits_screen.dart';
import 'profile_dialog.dart';
import 'theme.dart';
import 'update_dialog.dart';
import 'widgets/hub_widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.of(context);
    return HubScaffold(
      title: context.tr('settings.title'),
      maxWidth: 640,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          SectionTitle(context.tr('profile.section')),
          const ProfileCard(),
          SectionTitle(context.tr('settings.uiScale')),
          Builder(builder: (context) {
            final st = AppSettingsScope.of(context);
            return Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(children: [
                  const Icon(Icons.zoom_in, color: HubColors.gold),
                  Expanded(
                    child: Slider(
                      value: st.uiScale,
                      min: 0.75,
                      max: 2.0,
                      divisions: 25,
                      label: '${(st.uiScale * 100).round()}%',
                      onChanged: (v) => st.uiScale = (v * 20).round() / 20,
                    ),
                  ),
                  SizedBox(width: 52, child: Text('${(st.uiScale * 100).round()}%', textAlign: TextAlign.end)),
                ]),
              ),
            );
          }),
          // Celular: giro da tela (José, 30/12).
          if (isMobile) ...[
            SectionTitle(context.tr('settings.rotation')),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SegmentedButton<ScreenRotation>(
                    key: const ValueKey('settings-rotation'),
                    showSelectedIcon: false,
                    segments: [
                      for (final (r, icon) in const [
                        (ScreenRotation.landscape, Icons.stay_current_landscape),
                        (ScreenRotation.auto, Icons.screen_rotation),
                        (ScreenRotation.free, Icons.screen_rotation_alt),
                      ])
                        ButtonSegment(value: r, icon: Icon(icon, size: 18), label: Text(context.tr('settings.rotation.${r.name}'))),
                    ],
                    selected: {s.rotation},
                    onSelectionChanged: (v) => s.rotation = v.first,
                  ),
                  const SizedBox(height: 8),
                  Text(context.tr('settings.rotation.${s.rotation.name}Hint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                ]),
              ),
            ),
          ],
          if (isDesktop) ...[
            SectionTitle(context.tr('settings.display')),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.tr('settings.windowMode')),
                    const SizedBox(height: 8),
                    SegmentedButton<WindowMode>(
                      showSelectedIcon: false,
                      segments: [
                        for (final m in WindowMode.values)
                          ButtonSegment(
                            value: m,
                            label: Text(context.tr('settings.mode.${m.name}')),
                          ),
                      ],
                      selected: {s.windowMode},
                      onSelectionChanged: (v) => s.setWindowMode(v.first),
                    ),
                    if (s.windowMode == WindowMode.windowed) ...[
                      const SizedBox(height: 16),
                      Text(context.tr('settings.resolution')),
                      const SizedBox(height: 8),
                      DropdownButton<int>(
                        value: s.windowSizeIndex,
                        isExpanded: true,
                        items: [
                          for (var i = 0; i < windowSizes.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text(
                                  '${windowSizes[i].width.toInt()} × ${windowSizes[i].height.toInt()}'),
                            ),
                        ],
                        onChanged: (i) {
                          if (i != null) s.setWindowSizeIndex(i);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          SectionTitle(context.tr('settings.performance')),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('settings.fpsCap')),
                  const SizedBox(height: 8),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 0, label: Text(context.tr('settings.fpsVsync'))),
                      const ButtonSegment(value: 60, label: Text('60')),
                      const ButtonSegment(value: 30, label: Text('30')),
                    ],
                    selected: {s.fpsCap},
                    onSelectionChanged: (v) => s.fpsCap = v.first,
                  ),
                  const SizedBox(height: 6),
                  Text(context.tr('settings.fpsHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                  SwitchListTile(
                    key: const ValueKey('settings-show-fps'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.tr('settings.showFps')),
                    value: s.showFps,
                    onChanged: (v) => s.showFps = v,
                  ),
                ],
              ),
            ),
          ),
          SectionTitle(context.tr('settings.audio')),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  _VolumeSlider(
                    icon: Icons.volume_up,
                    label: context.tr('settings.masterVolume'),
                    value: s.masterVolume,
                    onChanged: (v) => s.masterVolume = v,
                  ),
                  _VolumeSlider(
                    icon: Icons.music_note,
                    label: context.tr('settings.menuVolume'),
                    value: s.menuVolume,
                    onChanged: (v) => s.menuVolume = v,
                  ),
                  _VolumeSlider(
                    icon: Icons.graphic_eq,
                    label: context.tr('settings.sfxVolume'),
                    value: s.sfxVolume,
                    onChanged: (v) => s.sfxVolume = v,
                  ),
                ],
              ),
            ),
          ),
          SectionTitle(context.tr('settings.language')),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SegmentedButton<AppLanguage>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: AppLanguage.pt, label: Text('Português')),
                  ButtonSegment(value: AppLanguage.en, label: Text('English')),
                ],
                selected: {s.language},
                onSelectionChanged: (v) => s.language = v.first,
              ),
            ),
          ),
          const SizedBox(height: 24),
          SectionTitle(context.tr('settings.storage')),
          const _TempCard(),
          const UpdateCheckTile(),
          const SizedBox(height: 24),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 18),
            ),
            onPressed: () =>
                Navigator.push(context, fadeRoute(const CreditsScreen())),
            icon: const Icon(Icons.auto_awesome),
            label: Text(
              context.tr('settings.credits'),
              style: const TextStyle(fontFamily: headingFont, fontSize: 18),
            ),
          ),
        ],
      ),
    );
  }
}

class _VolumeSlider extends StatelessWidget {
  const _VolumeSlider({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: HubColors.gold),
        const SizedBox(width: 12),
        SizedBox(width: 130, child: Text(label)),
        Expanded(
          child: Slider(
            value: value,
            onChanged: onChanged,
            divisions: 20,
            label: '${(value * 100).round()}%',
          ),
        ),
        SizedBox(
          width: 44,
          child: Text('${(value * 100).round()}%', textAlign: TextAlign.end),
        ),
      ],
    );
  }
}

/// Limpeza dos arquivos temporários (partidas remotas, imagens recebidas).
class _TempCard extends StatefulWidget {
  const _TempCard();

  @override
  State<_TempCard> createState() => _TempCardState();
}

class _TempCardState extends State<_TempCard> {
  int? _size;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    TempCleaner.size().then((v) {
      if (mounted) setState(() => _size = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.cleaning_services_outlined, color: HubColors.gold),
        title: Text(s.t('settings.cleanTemp')),
        subtitle: Text(
          '${s.t('settings.cleanTempHint')}\n${s.t('settings.tempSize', {'size': _size == null ? '…' : TempCleaner.format(_size!)})}',
        ),
        isThreeLine: true,
        trailing: FilledButton(
          onPressed: _busy || (_size ?? 0) == 0
              ? null
              : () async {
                  setState(() => _busy = true);
                  final messenger = ScaffoldMessenger.of(context);
                  final freed = await TempCleaner.clean();
                  final left = await TempCleaner.size();
                  if (!mounted) return;
                  setState(() {
                    _busy = false;
                    _size = left;
                  });
                  messenger.showSnackBar(SnackBar(
                      content: Text(s.t('settings.tempCleaned', {'size': TempCleaner.format(freed)}))));
                },
          child: Text(s.t('settings.clean')),
        ),
      ),
    );
  }
}
