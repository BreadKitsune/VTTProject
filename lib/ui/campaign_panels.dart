part of 'campaign_screen.dart';

// Widgets auxiliares da tela da campanha (lista de fichas, barra de modo,
// painel de dados, diálogo de hospedagem, lista de jogadores), separados
// para a tela principal não concentrar todo o código.

/// Item da lista de fichas: imagem do token (se houver) e nome.
class _SheetListTile extends StatelessWidget {
  const _SheetListTile({
    required this.character,
    required this.selected,
    required this.levelUp,
    required this.onTap,
    required this.onOpen,
    required this.onExport,
    this.onDelete,
    this.onGive,
    this.onExportPdf,
    this.pawn,
  });

  /// Celular, mestre: peão para arrastar o token ao mapa.
  final Widget? pawn;

  final Character character;
  final bool selected;
  final bool levelUp;
  final VoidCallback onTap;
  final VoidCallback onOpen;
  final VoidCallback onExport;

  /// Exportar para o PDF oficial da ficha (só nos sistemas que têm).
  final VoidCallback? onExportPdf;

  /// Só o mestre apaga fichas.
  final VoidCallback? onDelete;

  /// Mestre com sala aberta: entrega a ficha a um jogador.
  final VoidCallback? onGive;

  @override
  Widget build(BuildContext context) {
    final c = character;
    final img = c.tokenImage;
    final hasImg = img != null && File(img).existsSync();
    return Card(
      color: selected ? HubColors.panelLight : HubColors.panel,
      child: GestureDetector(
        onDoubleTap: onOpen,
        child: ListTile(
          dense: true,
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: HubColors.goldDeep,
            backgroundImage: hasImg ? FileImage(File(img)) : null,
            child: hasImg
                ? null
                : Text(c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
          ),
          title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: c.owner == 'DM' ? null : PlayerNameText(c.owner),
          // Celular: "abrir" vai para o menu (sobra espaço para nome e jogador).
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (levelUp) const Icon(Icons.upgrade, size: 18, color: HubColors.gold),
            ?pawn,
            if (!phoneLayout)
            IconButton(
              tooltip: context.tr('sheet.open'),
              icon: const Icon(Icons.open_in_full, size: 18),
              onPressed: onOpen,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 18),
              onSelected: (v) => switch (v) {
                'open' => onOpen(),
                'export' => onExport(),
                'pdf' => onExportPdf?.call(),
                'give' => onGive?.call(),
                _ => onDelete?.call(),
              },
              itemBuilder: (ctx) => [
                if (phoneLayout)
                  PopupMenuItem(
                    value: 'open',
                    child: ListTile(dense: true, leading: const Icon(Icons.open_in_full), title: Text(ctx.tr('sheet.open'))),
                  ),
                if (onGive != null)
                  PopupMenuItem(
                    value: 'give',
                    child: ListTile(dense: true, leading: const Icon(Icons.person_pin), title: Text(ctx.tr('sheet.giveTo'))),
                  ),
                PopupMenuItem(
                  value: 'export',
                  child: ListTile(dense: true, leading: const Icon(Icons.save_alt), title: Text(ctx.tr('sheet.export'))),
                ),
                if (onExportPdf != null)
                  PopupMenuItem(
                    value: 'pdf',
                    child: ListTile(dense: true, leading: const Icon(Icons.picture_as_pdf_outlined), title: Text(ctx.tr('sheet.exportPdf'))),
                  ),
                if (onDelete != null)
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.delete_outline, color: HubColors.ember),
                      title: Text(ctx.tr('sheet.delete'), style: const TextStyle(color: HubColors.ember)),
                    ),
                  ),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

class _ModeBar extends StatelessWidget {
  const _ModeBar({required this.mode, required this.onChanged});
  final TableMode mode;
  final ValueChanged<TableMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    IconData icon(TableMode m) => switch (m) {
          TableMode.exploration => Icons.explore,
          TableMode.turns => Icons.hourglass_bottom,
          TableMode.combat => Icons.sports_kabaddi,
        };
    return Row(children: [
      Text(s.t('mode.title'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(width: 12),
      Flexible(
        // Em telas estreitas encolhe em vez de estourar.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SegmentedButton<TableMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in TableMode.values)
                ButtonSegment(value: m, icon: Icon(icon(m)), label: Text(s.t('mode.${m.name}'))),
            ],
            selected: {mode},
            onSelectionChanged: (v) => onChanged(v.first),
          ),
        ),
      ),
    ]);
  }
}

class _DicePanel extends StatelessWidget {
  const _DicePanel({
    required this.system,
    required this.controller,
    required this.log,
    required this.onRoll,
    required this.engine,
    required this.onApplyEffect,
    this.isDm = false,
    this.hiddenRolls = false,
    this.onHiddenRolls,
  });

  /// Mestre: as próximas rolagens ficam ocultas (só ele vê no histórico).
  final bool hiddenRolls;
  final ValueChanged<bool>? onHiddenRolls;

  final GameSystem system;
  final TextEditingController controller;
  final List<dynamic> log;
  final ValueChanged<String> onRoll;
  final RulesEngine engine;
  final ValueChanged<Map> onApplyEffect;

  /// O mestre pode arrastar os valores rolados para os tokens (dano/cura).
  final bool isDm;

  Widget _dragValue(Object? raw, Widget child) {
    final v = raw is num ? raw.toInt() : int.tryParse('$raw');
    if (!isDm || v == null || v <= 0) return child;
    return Draggable<DiceValueDrag>(
      data: DiceValueDrag(v),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Transform.translate(
          offset: const Offset(-22, -22),
          child: CircleAvatar(
            radius: 22,
            backgroundColor: HubColors.gold,
            child: Text('$v', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
          ),
        ),
      ),
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final types = ((system.dice['types'] as List?) ??
            const ['d4', 'd6', 'd8', 'd10', 'd12', 'd20', 'd100'])
        .map((e) => e.toString())
        .toList();
    return Card(
      margin: const EdgeInsets.only(top: 8),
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
                  decoration: InputDecoration(isDense: true, hintText: s.t('campaign.rollHint')),
                  onSubmitted: onRoll,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => onRoll(controller.text), child: Text(s.t('campaign.roll'))),
            ]),
            if (isDm && onHiddenRolls != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Tooltip(
                    message: s.t('dice.hiddenHint'),
                    child: FilterChip(
                      key: const ValueKey('dice-hidden'),
                      avatar: Icon(hiddenRolls ? Icons.visibility_off : Icons.visibility_outlined, size: 16),
                      label: Text(s.t('dice.hidden')),
                      selected: hiddenRolls,
                      onSelected: onHiddenRolls,
                    ),
                  ),
                ),
              ),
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
                  return Opacity(
                    opacity: max(0.4, 1 - i * 0.07),
                    child: ListTile(
                      dense: true,
                      leading: _dragValue(
                        e['total'],
                        SizedBox(
                          width: 44,
                          child: Text('${e['total']}',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
                        ),
                      ),
                      title: Row(children: [
                        if (e['hidden'] == true)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Tooltip(
                              message: s.t('dice.hiddenTag'),
                              child: const Icon(Icons.visibility_off, size: 15, color: HubColors.textMuted),
                            ),
                          ),
                        Flexible(child: Text(e['label'] as String? ?? '${e['expr']}')),
                        // Quem rolou, na cor da pessoa (só em partida multiplayer).
                        if (PlayerNames.multiplayer && e['player'] is String) ...[
                          const SizedBox(width: 6),
                          e['player'] == 'DM'
                              ? Text(s.t('dice.byDm'), style: const TextStyle(fontSize: 11, color: HubColors.gold, fontWeight: FontWeight.w600))
                              : Flexible(child: PlayerNameText('${e['player']}', showOffline: false)),
                        ],
                      ]),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        DamageText([
                          if (e['label'] != null) '${e['expr']}',
                          if ('${e['detail']}'.isNotEmpty) '${e['detail']}',
                        ].join('  ')),
                        if (e['damage'] != null)
                          _dragValue(
                            e['damage'],
                            DamageText(
                              '${s.t('atk.damage')}: ${e['damage']}${crit == 'nat20' ? ' (${s.t('atk.crit')})' : ''}  ·  ${e['damageDetail']}',
                              style: const TextStyle(color: HubColors.ember, fontWeight: FontWeight.w600),
                            ),
                          ),
                        for (final h in ((e['onHit'] as List?) ?? const []).whereType<Map>())
                          Builder(builder: (context) {
                            final cond = engine.conditionDef('${h['condition']}');
                            final save = h['save'] as Map?;
                            final saveDef = engine.saves.where((sv) => sv['id'] == save?['attribute']).firstOrNull;
                            final name = s.pick(cond?['name'] ?? h['condition']);
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: ActionChip(
                                avatar: const Icon(Icons.flash_on, size: 16, color: HubColors.ember),
                                label: Text([
                                  s.t(h['remove'] == true ? 'atk.removeCond' : 'atk.apply', {'cond': '$name${(h['value'] ?? 1) != 1 ? ' ${h['value']}' : ''}'}) +
                                      (h['who'] == 'self' ? ' (${s.t('iw.fx.self')})' : ''),
                                  if (save != null)
                                    s.t('atk.saveDc', {'save': s.pick(saveDef?['name'] ?? save['attribute']), 'dc': '${save['dc'] ?? '?'}'}),
                                ].join(' · ')),
                                onPressed: () => onApplyEffect(h),
                              ),
                            );
                          }),
                      ]),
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
  const _HostDialog({required this.code, required this.session, required this.onStart, required this.onStop});
  final String code;
  final HostSession? session;
  final Future<HostSession> Function(String password) onStart;
  final Future<void> Function() onStop;

  @override
  State<_HostDialog> createState() => _HostDialogState();
}

class _HostDialogState extends State<_HostDialog> {
  final _password = TextEditingController();
  late HostSession? _session = widget.session;
  List<String> _ips = const [];
  List<String> _ipv6 = const [];
  bool _busy = false;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _password.text = widget.session?.password ?? '';
    HostSession.localAddresses().then((v) {
      if (mounted) setState(() => _ips = v);
    });
    HostSession.globalIPv6().then((v) {
      if (mounted) setState(() => _ipv6 = v);
    });
  }

  Widget _internet(AppStrings s) => ValueListenableBuilder<String>(
        valueListenable: _session!.routerStatus,
        builder: (context, status, _) => ValueListenableBuilder<String?>(
          valueListenable: _session!.publicIp,
          builder: (context, ip, _) {
            final addr = ip == null ? null : '$ip:${_session!.port}';
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (addr != null && status == 'ok')
                Row(children: [
                  SelectableText(addr, style: const TextStyle(fontFamily: 'monospace', color: HubColors.gold)),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () => Clipboard.setData(ClipboardData(text: addr)),
                  ),
                ]),
              ValueListenableBuilder<String>(
                valueListenable: _session!.p2pStatus,
                builder: (context, p2p, _) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(children: [
                    Icon(
                      p2p == 'ready' ? Icons.check_circle : (p2p == 'starting' ? Icons.hourglass_top : Icons.error_outline),
                      size: 16,
                      color: p2p == 'ready' ? const Color(0xFF4CAF50) : (p2p == 'starting' ? HubColors.textMuted : HubColors.ember),
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text(s.t('net.p2p.$p2p'), style: const TextStyle(fontSize: 12))),
                  ]),
                ),
              ),
              ValueListenableBuilder<String>(
                valueListenable: _session!.relayStatus,
                builder: (context, relay, _) => relay == 'off'
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(children: [
                          Icon(
                            relay == 'ready' ? Icons.cloud_done_outlined : (relay == 'starting' ? Icons.cloud_sync_outlined : Icons.cloud_off_outlined),
                            size: 16,
                            color: relay == 'ready' ? const Color(0xFF4CAF50) : (relay == 'starting' ? HubColors.textMuted : HubColors.ember),
                          ),
                          const SizedBox(width: 6),
                          Expanded(child: Text(s.t('net.relay.$relay'), style: const TextStyle(fontSize: 12))),
                        ]),
                      ),
              ),
              if (_ipv6.isNotEmpty) ...[
                Text(s.t('net.ipv6'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                SelectableText(
                  _ipv6.map((a) => '[$a]:${_session!.port}').join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ],
              Text(
                s.t('net.router.$status', {'port': '${_session!.port}'}),
                style: TextStyle(
                  fontSize: 12,
                  color: status == 'ok' ? const Color(0xFF4CAF50) : (status == 'trying' ? HubColors.textMuted : HubColors.ember),
                ),
              ),
            ]);
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final running = _session?.running ?? false;
    return AlertDialog(
      title: Text(s.t('host.title')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            // ---------- Quem está na sala: o mestre primeiro, depois os jogadores
            if (running) ...[
              Text(s.t('net.roster'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
              const SizedBox(height: 4),
              ValueListenableBuilder<List<String>>(
                valueListenable: _session!.players,
                builder: (context, players, _) => ValueListenableBuilder<Map<String, int>>(
                  valueListenable: _session!.pings,
                  builder: (context, pings, _) => RosterList(
                    entries: [
                      (id: 'DM', name: s.t('net.dmYou'), ping: null, dm: true),
                      for (final pl in players) (id: pl, name: _session!.nameOf(pl) ?? PlayerNames.of(pl), ping: pings[pl], dm: false),
                    ],
                    onKick: (name) => _session!.kick(name),
                  ),
                ),
              ),
              const Divider(height: 24),
            ],
            // ---------- Configurações da sala
            Text(s.t('net.settings'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
            const SizedBox(height: 6),
            Text(s.t('host.code'), style: const TextStyle(color: HubColors.textMuted)),
            Row(children: [
              SelectableText(widget.code,
                  style: const TextStyle(fontFamily: headingFont, fontSize: 34, letterSpacing: 6, color: HubColors.gold)),
              IconButton(
                icon: const Icon(Icons.copy),
                onPressed: () => Clipboard.setData(ClipboardData(text: widget.code)),
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              obscureText: !_showPassword,
              readOnly: running,
              decoration: InputDecoration(
                labelText: s.t('host.password'),
                suffixIcon: IconButton(
                  icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (running) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: !_session!.locked,
                title: Text(s.t(_session!.locked ? 'net.roomClosed' : 'net.roomOpen')),
                subtitle: Text(s.t('net.roomHint'), style: const TextStyle(fontSize: 11)),
                onChanged: (v) => setState(() => _session!.locked = !v),
              ),
              Text(s.t('net.addresses'), style: const TextStyle(color: HubColors.textMuted)),
              SelectableText(
                [for (final ip in _ips) '$ip:${_session!.port}', '127.0.0.1:${_session!.port}'].join('\n'),
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 8),
              Text(s.t('net.internet'), style: const TextStyle(color: HubColors.textMuted)),
              _internet(s),
            ],
            const SizedBox(height: 12),
            Text(s.t('net.hostNote'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.close'))),
        if (running)
          TextButton(
            onPressed: () async {
              await widget.onStop();
              if (mounted) setState(() => _session = null);
            },
            child: Text(s.t('net.stop'), style: const TextStyle(color: HubColors.ember)),
          )
        else
          FilledButton(
            onPressed: _password.text.length >= 4 && !_busy
                ? () async {
                    setState(() => _busy = true);
                    try {
                      final session = await widget.onStart(_password.text);
                      if (mounted) setState(() => _session = session);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                      }
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  }
                : null,
            child: Text(s.t('host.start')),
          ),
      ],
    );
  }
}

/// Lista da sala: mestre primeiro, jogadores abaixo, com o ping de cada um.
class RosterList extends StatelessWidget {
  const RosterList({super.key, required this.entries, this.onKick});
  final List<({String id, String name, int? ping, bool dm})> entries;

  /// Remove o jogador (pelo ID).
  final void Function(String id)? onKick;

  static Color pingColor(int? ms) => ms == null
      ? HubColors.textMuted
      : ms < 80
          ? const Color(0xFF4CAF50)
          : ms < 200
              ? const Color(0xFFFFC107)
              : HubColors.ember;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return Column(children: [
      for (final e in entries)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: e.dm
              ? const Icon(Icons.shield_moon, color: HubColors.gold)
              : PlayerAvatar(
                  avatar: PlayerDirectory.avatarOf(PlayerNames.campaign ?? const {}, e.id),
                  name: e.name,
                  color: PlayerNames.colorOf(e.id)),
          title: Text(e.name,
              style: TextStyle(
                  fontWeight: e.dm ? FontWeight.w700 : FontWeight.w500,
                  color: e.dm || PlayerNames.colorOf(e.id) == null ? null : Color(PlayerNames.colorOf(e.id)!))),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.network_cell, size: 16, color: pingColor(e.ping)),
            const SizedBox(width: 4),
            Text(e.ping == null ? (e.dm ? s.t('net.host') : '…') : s.t('net.ping', {'n': '${e.ping}'}),
                style: TextStyle(fontSize: 12, color: pingColor(e.ping))),
            if (!e.dm && onKick != null)
              IconButton(
                tooltip: s.t('net.kick'),
                icon: const Icon(Icons.person_remove, size: 18),
                onPressed: () => onKick!(e.id),
              ),
          ]),
        ),
      if (entries.length == 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(s.t('net.noPlayers'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        ),
    ]);
  }
}


/// Peão da barra lateral (arrastar = token em branco no mapa).
class _PawnButton extends StatelessWidget {
  const _PawnButton();
  @override
  Widget build(BuildContext context) => const SizedBox(
        key: ValueKey('side-pawn'),
        width: 40,
        height: 40,
        child: Center(child: PawnIcon(size: 26, color: Color(0xFFE8A0FF))),
      );
}
