import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import 'dice/dice3d.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Configurações dentro do jogo (mestre e jogadores, salvas neste aparelho):
/// som, visual dos dados 3D, mesa e interface. Novas opções entram aqui.
class GameSettingsPanel extends StatelessWidget {
  const GameSettingsPanel({super.key, this.isDm = false});

  /// Mostra as opções só do mestre (ex.: colar tokens).
  final bool isDm;

  static const fills = [0xFF6A3FD0, 0xFF1E1E24, 0xFFB3261E, 0xFF1F6F8B, 0xFF2E7D32, 0xFFEDE6D6, 0xFFB0812F, 0xFF8E24AA];
  static const edges = [0xFFE8C26A, 0xFF00E5FF, 0xFFFF2BD6, 0xFF76FF03, 0xFFFFFFFF, 0xFF000000, 0xFFFF6D00, 0xFFFFEA00];

  /// Estilos prontos: (nome, preenchimento, aresta, espessura).
  static const presets = [
    ('preset.classic', 0xFF6A3FD0, 0xFFE8C26A, 2.0),
    ('preset.neon', 0xFF101014, 0xFF00E5FF, 5.0),
    ('preset.infernal', 0xFF3A0A0A, 0xFFFF6D00, 4.0),
    ('preset.ivory', 0xFFEDE6D6, 0xFF3B2617, 2.0),
    ('preset.toxic', 0xFF14251A, 0xFF76FF03, 5.0),
  ];

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final st = AppSettingsScope.of(context);
    final style = DiceStyle(fill: Color(st.diceFill), edge: Color(st.diceEdge), edgeWidth: st.diceEdgeWidth);

    Widget swatches(List<int> colors, int selected, ValueChanged<int> on) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in colors)
            InkWell(
              onTap: () => on(c),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(color: selected == c ? HubColors.gold : Colors.white24, width: selected == c ? 3 : 1),
                ),
              ),
            ),
        ]);

    return ListView(padding: const EdgeInsets.all(14), children: [
      if (isDm) ...[
        SectionTitle(s.t('gs.dmOptions')),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('gs.clearOnPaste')),
          subtitle: Text(s.t('gs.clearOnPasteHint'), style: const TextStyle(fontSize: 12)),
          value: st.clearOnPaste,
          onChanged: (v) => st.clearOnPaste = v,
        ),
      ],
      SectionTitle(s.t('settings.audio')),
      _slider(s.t('settings.masterVolume'), st.masterVolume, (v) => st.masterVolume = v),
      _slider(s.t('settings.menuVolume'), st.menuVolume, (v) => st.menuVolume = v),
      _slider(s.t('gs.musicVolume'), st.musicVolume, (v) => st.musicVolume = v),
      _slider(s.t('settings.sfxVolume'), st.sfxVolume, (v) => st.sfxVolume = v),
      SectionTitle(s.t('gs.dice')),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(s.t('gs.dice3d')),
        subtitle: Text(s.t('gs.dice3dHint'), style: const TextStyle(fontSize: 12)),
        value: st.dice3d,
        onChanged: (v) => st.dice3d = v,
      ),
      Center(child: Dice3D(key: ValueKey(style.hashCode ^ st.diceFill ^ st.diceEdge), sides: 20, result: 20, style: style, size: 130, idleSpin: true)),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (key, fill, edge, w) in presets)
          ActionChip(
            avatar: CircleAvatar(backgroundColor: Color(edge), radius: 8),
            label: Text(s.t('gs.$key')),
            onPressed: () {
              st.diceFill = fill;
              st.diceEdge = edge;
              st.diceEdgeWidth = w;
            },
          ),
      ]),
      const SizedBox(height: 10),
      Text(s.t('gs.fill'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 4),
      swatches(fills, st.diceFill, (c) => st.diceFill = c),
      const SizedBox(height: 10),
      Text(s.t('gs.edge'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 4),
      swatches(edges, st.diceEdge, (c) => st.diceEdge = c),
      Row(children: [
        Text(s.t('gs.edgeWidth')),
        Expanded(
          child: Slider(
            value: st.diceEdgeWidth,
            min: 1,
            max: 7,
            divisions: 12,
            label: st.diceEdgeWidth.toStringAsFixed(1),
            onChanged: (v) => st.diceEdgeWidth = v,
          ),
        ),
      ]),
      SectionTitle(s.t('gs.table')),
      Text(s.t('gs.unit'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 6),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: 'm', label: Text(s.t('table.meters'))),
          ButtonSegment(value: 'ft', label: Text(s.t('table.feet'))),
        ],
        selected: {st.distanceUnit},
        onSelectionChanged: (v) => st.distanceUnit = v.first,
      ),
      SectionTitle(s.t('gs.interface')),
      SegmentedButton<AppLanguage>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: AppLanguage.pt, label: Text('Português')),
          ButtonSegment(value: AppLanguage.en, label: Text('English')),
        ],
        selected: {st.language},
        onSelectionChanged: (v) => st.language = v.first,
      ),
      if (isDesktop) ...[
        const SizedBox(height: 10),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SegmentedButton<WindowMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in WindowMode.values) ButtonSegment(value: m, label: Text(s.t('settings.mode.${m.name}'))),
            ],
            selected: {st.windowMode},
            onSelectionChanged: (v) => st.setWindowMode(v.first),
          ),
        ),
      ],
    ]);
  }

  Widget _slider(String label, double value, ValueChanged<double> on) => Row(children: [
        SizedBox(width: 120, child: Text(label)),
        Expanded(child: Slider(value: value, divisions: 20, onChanged: on)),
        SizedBox(width: 40, child: Text('${(value * 100).round()}%', textAlign: TextAlign.end)),
      ]);
}
