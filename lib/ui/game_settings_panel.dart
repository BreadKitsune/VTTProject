import '../games/translations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../audio/sfx.dart';
import '../core/image_store.dart';
import '../core/l10n.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import 'dice/dice3d.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Configurações dentro do jogo (mestre e jogadores, salvas neste aparelho):
/// som, visual dos dados 3D, mesa e interface. Novas opções entram aqui.
class GameSettingsPanel extends StatelessWidget {
  const GameSettingsPanel({super.key, this.isDm = false, this.systemId, this.players});

  /// Mestre: jogadores que já entraram na campanha (remover os dados).
  final Widget? players;

  /// Sistema aberto (para listar as traduções disponíveis).
  final String? systemId;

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
        SwitchListTile(
          key: const ValueKey('gs-askFall'),
          contentPadding: EdgeInsets.zero,
          title: Text(s.t('gs.askFall')),
          subtitle: Text(s.t('gs.askFallHint'), style: const TextStyle(fontSize: 12)),
          value: st.askFall,
          onChanged: (v) => st.askFall = v,
        ),
        if (players != null) ...[SectionTitle(s.t('gs.players')), players!],
      ],
      SectionTitle(s.t('settings.audio')),
      _slider(s.t('settings.masterVolume'), st.masterVolume, (v) => st.masterVolume = v),
      _slider(s.t('settings.menuVolume'), st.menuVolume, (v) => st.menuVolume = v),
      _slider(s.t('gs.musicVolume'), st.musicVolume, (v) => st.musicVolume = v),
      _slider(s.t('settings.sfxVolume'), st.sfxVolume, (v) => st.sfxVolume = v),
      _SfxPicker(
        label: s.t('sfx.dice'),
        path: st.sfxDice,
        onChanged: (v) => st.sfxDice = v,
        onTest: () => Sfx.diceRoll(st.sfxDice, st.effectiveSfxVolume),
      ),
      _SfxPicker(
        label: s.t('sfx.crit'),
        path: st.sfxCrit,
        onChanged: (v) => st.sfxCrit = v,
        onTest: () => Sfx.criticalHit(st.sfxCrit, st.effectiveSfxVolume),
      ),
      Text(s.t('sfx.hint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      SectionTitle(s.t('gs.sheets')),
      SwitchListTile(
        key: const ValueKey('gs-darkSheets'),
        contentPadding: EdgeInsets.zero,
        title: Text(s.t('gs.darkSheets')),
        subtitle: Text(s.t('gs.darkSheetsHint'), style: const TextStyle(fontSize: 12)),
        value: st.darkSheets,
        onChanged: (v) => st.darkSheets = v,
      ),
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
      LanguagePicker(settings: st),
      if (systemId != null) ...[
        SectionTitle(s.t('tr.title')),
        TranslationPicker(settings: st, systemId: systemId!),
      ],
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


/// Escolha de um arquivo de som do usuário (ou nenhum).
class _SfxPicker extends StatelessWidget {
  const _SfxPicker({required this.label, required this.path, required this.onChanged, required this.onTest});
  final String label;
  final String? path;
  final ValueChanged<String?> onChanged;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label),
            Text(path == null ? s.t('sfx.none') : p.basename(path!),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          ]),
        ),
        if (path != null)
          IconButton(tooltip: s.t('sfx.test'), icon: const Icon(Icons.play_arrow), onPressed: onTest),
        IconButton(
          tooltip: s.t('sfx.choose'),
          icon: const Icon(Icons.audio_file_outlined, color: HubColors.gold),
          onPressed: () async {
            final files = await FilePicker.pickFiles(type: FileType.audio);
            final src = files.firstOrNull?.path;
            if (src == null) return;
            onChanged(await ImageStore.import(src, 'sfx'));
          },
        ),
        if (path != null)
          IconButton(tooltip: s.t('sfx.clear'), icon: const Icon(Icons.volume_off_outlined), onPressed: () => onChanged(null)),
      ]),
    );
  }
}


/// Idioma da interface: automático (o do computador), português ou inglês.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({super.key, required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final value = settings.languageAuto ? 'auto' : settings.language.name;
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: 'auto', label: Text(s.t('lang.auto'))),
        const ButtonSegment(value: 'pt', label: Text('Português')),
        const ButtonSegment(value: 'en', label: Text('English')),
      ],
      selected: {value},
      onSelectionChanged: (v) {
        if (v.first == 'auto') {
          settings.setLanguageAuto();
        } else {
          settings.language = AppLanguage.values.byName(v.first);
        }
      },
    );
  }
}

/// Traduções disponíveis do sistema; a escolha vale para todos os sistemas.
class TranslationPicker extends StatelessWidget {
  const TranslationPicker({super.key, required this.settings, required this.systemId});
  final AppSettings settings;
  final String systemId;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return FutureBuilder<List<({String code, String name})>>(
      future: GameTranslations.available(systemId),
      builder: (context, snap) {
        final list = snap.data ?? const [];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RadioGroup<String>(
            groupValue: settings.translation,
            onChanged: (v) {
              if (v != null) settings.translation = v;
            },
            child: Column(children: [
              RadioListTile<String>(dense: true, value: 'auto', title: Text(s.t('tr.auto'))),
              RadioListTile<String>(dense: true, value: 'original', title: Text(s.t('tr.original'))),
              for (final t in list) RadioListTile<String>(dense: true, value: t.code, title: Text(t.name)),
            ]),
          ),
          Text(s.t('tr.hint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ]);
      },
    );
  }
}
