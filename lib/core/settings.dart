import '../games/translations.dart';
import 'dart:ui' show PlatformDispatcher, Size;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../rules/spell_heightening.dart' as heightening show askSpellRank;
import 'frame_stats.dart';
import 'l10n.dart';
import 'platform.dart';

enum WindowMode { windowed, borderless, fullscreen }

/// Tamanhos de janela oferecidos no modo "Janela".
const windowSizes = <Size>[
  Size(1280, 720),
  Size(1366, 768),
  Size(1600, 900),
  Size(1920, 1080),
];

/// Configurações gerais do app, salvas entre sessões.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  final SharedPreferences _prefs;

  late AppLanguage _language;
  late double _masterVolume;
  late double _menuVolume;
  late double _uiScale;
  late WindowMode _windowMode;
  late int _windowSizeIndex;

  // Configurações dentro do jogo (por jogador, neste aparelho).
  late bool _dice3d;
  late bool _darkSheets;
  late bool _askSpellRank;
  late bool _clearOnPaste;
  late bool _askFall;
  late int _diceFill;
  late int _diceEdge;
  late double _diceEdgeWidth;
  late bool _diceRgb;
  late String _distanceUnit;
  late String _rulerMode;
  late int _pingColor;
  late double _musicVolume;
  late double _sfxVolume;
  String? _sfxDice;
  String? _sfxCrit;
  late bool _showFps;
  late int _fpsCap;
  late ScreenRotation _rotation;

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final s = AppSettings._(prefs);
    final systemLang = PlatformDispatcher.instance.locale.languageCode;
    s._languageAuto = prefs.getString('language') == null;
    s._language = AppLanguage.values.firstWhere(
      (l) => l.name == (prefs.getString('language') ?? systemLang),
      orElse: () => AppLanguage.en,
    );
    GameTranslations.language = s.effectiveTranslation;
    s._masterVolume = prefs.getDouble('masterVolume') ?? 0.8;
    s._menuVolume = prefs.getDouble('menuVolume') ?? 0.7;
    // Celular: começa um pouco menor (cabe mais na tela; ajustável).
    s._uiScale = prefs.getDouble('uiScale') ?? (isMobile ? 0.85 : 1.0);
    s._rotation = ScreenRotation.values.firstWhere((r) => r.name == prefs.getString('screenRotation'), orElse: () => ScreenRotation.landscape);
    s._windowMode = WindowMode.values.firstWhere(
      (m) => m.name == prefs.getString('windowMode'),
      orElse: () => WindowMode.windowed,
    );
    s._windowSizeIndex =
        (prefs.getInt('windowSize') ?? 0).clamp(0, windowSizes.length - 1);
    s._dice3d = prefs.getBool('dice3d') ?? true;
    s._darkSheets = prefs.getBool('darkSheets') ?? false;
    s._askSpellRank = heightening.askSpellRank = prefs.getBool('askSpellRank') ?? false;
    s._clearOnPaste = prefs.getBool('clearOnPaste') ?? false;
    s._askFall = prefs.getBool('askFall') ?? true;
    s._diceFill = prefs.getInt('diceFill') ?? 0xFF6A3FD0;
    s._diceEdge = prefs.getInt('diceEdge') ?? 0xFFE8C26A;
    s._diceEdgeWidth = prefs.getDouble('diceEdgeWidth') ?? 2;
    s._diceRgb = prefs.getBool('diceRgb') ?? false;
    s._distanceUnit = prefs.getString('distanceUnit') ?? 'm';
    s._rulerMode = prefs.getString('rulerMode') ?? 'hotkey';
    s._pingColor = prefs.getInt('pingColor') ?? 0xFFFFD54F;
    s._musicVolume = prefs.getDouble('musicVolume') ?? 0.8;
    s._sfxVolume = prefs.getDouble('sfxVolume') ?? 0.8;
    s._sfxDice = prefs.getString('sfxDice');
    s._sfxCrit = prefs.getString('sfxCrit');
    s._showFps = prefs.getBool('showFps') ?? false;
    // Desktop sem limite (taxa do monitor); celular em 30 para poupar bateria.
    s._fpsCap = prefs.getInt('fpsCap') ?? (isMobile ? 30 : 0);
    FrameCap.fps = s._fpsCap;
    return s;
  }

  /// Giro da tela no celular (José, 30/12).
  ScreenRotation get rotation => _rotation;
  set rotation(ScreenRotation v) {
    _rotation = v;
    _prefs.setString('screenRotation', v.name);
    applyRotation();
    notifyListeners();
  }

  /// Orientação do app fora dos painéis: deitado (paisagem e automático) ou
  /// solto (manual, acompanha o celular).
  void applyRotation({bool portrait = false}) {
    if (!isMobile) return;
    SystemChrome.setPreferredOrientations(switch (_rotation) {
      ScreenRotation.free => DeviceOrientation.values,
      ScreenRotation.auto when portrait => [DeviceOrientation.portraitUp],
      _ => [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    });
  }

  /// Contador de FPS no canto da tela.
  bool get showFps => _showFps;
  set showFps(bool v) {
    _showFps = v;
    _prefs.setBool('showFps', v);
    notifyListeners();
  }

  /// Limite das animações: 0 = taxa do monitor (VSync), 30 ou 60.
  int get fpsCap => _fpsCap;
  set fpsCap(int v) {
    _fpsCap = v;
    FrameCap.fps = v;
    _prefs.setInt('fpsCap', v);
    notifyListeners();
  }

  AppLanguage get language => _language;
  double get masterVolume => _masterVolume;
  double get menuVolume => _menuVolume;

  /// Escala da interface (0,75 a 2,0). Útil em telas grandes ou com escala
  /// do sistema que o app não recebe (ex.: Linux).
  double get uiScale => _uiScale;
  set uiScale(double v) {
    _uiScale = v.clamp(0.75, 2.0);
    _prefs.setDouble('uiScale', _uiScale);
    notifyListeners();
  }
  WindowMode get windowMode => _windowMode;
  int get windowSizeIndex => _windowSizeIndex;
  Size get windowSize => windowSizes[_windowSizeIndex];

  bool get dice3d => _dice3d;

  /// Fichas do Pathfinder/Starfinder no modo escuro (só neste aparelho; não
  /// vai para a mesa nem para os outros jogadores).
  /// Magia que melhora por grau (José, 30/12): perguntar o grau ao conjurar
  /// (true) ou usar o menor possível (false, padrão).
  bool get askSpellRank => _askSpellRank;
  set askSpellRank(bool v) {
    _askSpellRank = heightening.askSpellRank = v;
    _prefs.setBool('askSpellRank', v);
    notifyListeners();
  }

  bool get darkSheets => _darkSheets;
  set darkSheets(bool v) {
    _darkSheets = v;
    _prefs.setBool('darkSheets', v);
    notifyListeners();
  }

  /// Mestre: ao colar um token (Ctrl+V), tira a seleção e esvazia a cópia,
  /// obrigando um novo Ctrl+C para cada colagem.
  bool get clearOnPaste => _clearOnPaste;
  set clearOnPaste(bool v) {
    _clearOnPaste = v;
    _prefs.setBool('clearOnPaste', v);
    notifyListeners();
  }

  /// Mestre: perguntar o dano de queda quando a trapaça de mover derruba um
  /// token 4 níveis ou mais (desligado = dano manual).
  bool get askFall => _askFall;
  set askFall(bool v) {
    _askFall = v;
    _prefs.setBool('askFall', v);
    notifyListeners();
  }
  int get diceFill => _diceFill;
  int get diceEdge => _diceEdge;
  double get diceEdgeWidth => _diceEdgeWidth;

  /// Dado RGB (José, 31/12): interior e aresta trocam de cor sem parar.
  bool get diceRgb => _diceRgb;

  /// Volume das músicas da mesa (playlists), só neste aparelho.
  double get musicVolume => _musicVolume;

  /// Volume dos efeitos sonoros (dados e outros sons curtos).
  double get sfxVolume => _sfxVolume;
  set sfxVolume(double v) {
    _sfxVolume = v;
    _prefs.setDouble('sfxVolume', v);
    notifyListeners();
  }

  /// Arquivo do som de rolagem (null = sem som).
  String? get sfxDice => _sfxDice;
  set sfxDice(String? v) {
    _sfxDice = v;
    v == null ? _prefs.remove('sfxDice') : _prefs.setString('sfxDice', v);
    notifyListeners();
  }

  /// Arquivo do som do 20 natural (null = sem som).
  String? get sfxCrit => _sfxCrit;
  set sfxCrit(String? v) {
    _sfxCrit = v;
    v == null ? _prefs.remove('sfxCrit') : _prefs.setString('sfxCrit', v);
    notifyListeners();
  }

  /// Volume final dos efeitos (geral × efeitos).
  double get effectiveSfxVolume => _masterVolume * _sfxVolume;

  set musicVolume(double v) {
    _musicVolume = v;
    _prefs.setDouble('musicVolume', v);
    notifyListeners();
  }

  /// Unidade da régua da mesa: "m" ou "ft".
  String get distanceUnit => _distanceUnit;

  /// Régua no computador (José, 31/12): 'hotkey' (só segurando Alt, sem
  /// botão na barra; padrão), 'off' (desligada) ou 'on' (botão + Alt). No
  /// celular não há Alt: vale sempre 'on'.
  String get rulerMode => isDesktop ? _rulerMode : 'on';
  set rulerMode(String v) {
    _rulerMode = v;
    _prefs.setString('rulerMode', v);
    notifyListeners();
  }

  /// Cor do alerta (ping) da régua deste usuário.
  int get pingColor => _pingColor;

  set dice3d(bool v) {
    _dice3d = v;
    _prefs.setBool('dice3d', v);
    notifyListeners();
  }

  set diceFill(int v) {
    _diceFill = v;
    _prefs.setInt('diceFill', v);
    notifyListeners();
  }

  set diceEdge(int v) {
    _diceEdge = v;
    _prefs.setInt('diceEdge', v);
    notifyListeners();
  }

  set diceEdgeWidth(double v) {
    _diceEdgeWidth = v;
    _prefs.setDouble('diceEdgeWidth', v);
    notifyListeners();
  }

  set diceRgb(bool v) {
    _diceRgb = v;
    _prefs.setBool('diceRgb', v);
    notifyListeners();
  }

  set pingColor(int v) {
    _pingColor = v;
    _prefs.setInt('pingColor', v);
    notifyListeners();
  }

  set distanceUnit(String v) {
    _distanceUnit = v;
    _prefs.setString('distanceUnit', v);
    notifyListeners();
  }

  /// Volume efetivo da música do menu (geral × menu).
  double get effectiveMenuVolume => _masterVolume * _menuVolume;

  set language(AppLanguage value) {
    _language = value;
    _languageAuto = false;
    _prefs.setString('language', value.name);
    _syncTranslation();
    notifyListeners();
  }

  /// Idioma da interface segue o do computador.
  bool _languageAuto = true;
  bool get languageAuto => _languageAuto;
  void setLanguageAuto() {
    _languageAuto = true;
    _prefs.remove('language');
    final code = PlatformDispatcher.instance.locale.languageCode;
    _language = AppLanguage.values.firstWhere((l) => l.name == code, orElse: () => AppLanguage.en);
    _syncTranslation();
    notifyListeners();
  }

  /// Tradução dos sistemas de jogo: segue o idioma do app (inglês = original).
  String? get effectiveTranslation => _language == AppLanguage.en ? null : _language.name;
  void _syncTranslation() {
    final next = effectiveTranslation;
    if (next != GameTranslations.language) {
      final data = GameTranslations.dataLanguage;
      GameTranslations.language = next;
      // Só recarrega quando a tradução carregada nos dados muda.
      if (GameTranslations.dataLanguage != data) GameTranslations.clearCache();
    }
  }

  set masterVolume(double value) {
    _masterVolume = value;
    _prefs.setDouble('masterVolume', value);
    notifyListeners();
  }

  set menuVolume(double value) {
    _menuVolume = value;
    _prefs.setDouble('menuVolume', value);
    notifyListeners();
  }

  Future<void> setWindowMode(WindowMode mode) async {
    _windowMode = mode;
    await _prefs.setString('windowMode', mode.name);
    notifyListeners();
    await applyWindow();
  }

  Future<void> setWindowSizeIndex(int index) async {
    _windowSizeIndex = index;
    await _prefs.setInt('windowSize', index);
    notifyListeners();
    await applyWindow();
  }

  /// Aplica o modo de janela atual (só no desktop).
  Future<void> applyWindow() async {
    if (!canManageWindow) return;
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    switch (_windowMode) {
      case WindowMode.windowed:
        if (window.isFullScreen) window.isFullScreen = false;
        window.titleBarStyle = TitleBarStyle.normal;
        if (window.isMaximized) window.unmaximize();
        window.setSize(windowSize.toNative(), false);
        window.center();
      case WindowMode.borderless:
        if (window.isFullScreen) window.isFullScreen = false;
        window.titleBarStyle = TitleBarStyle.hidden;
        window.maximize();
      case WindowMode.fullscreen:
        window.isFullScreen = true;
    }
  }
}

/// Disponibiliza [AppSettings] na árvore de widgets e reconstrói
/// quem depende dele quando algo muda.
class AppSettingsScope extends InheritedNotifier<AppSettings> {
  const AppSettingsScope({
    super.key,
    required AppSettings settings,
    required super.child,
  }) : super(notifier: settings);

  static AppSettings of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AppSettingsScope>()!
      .notifier!;

  /// Sem escopo (testes de um widget só): null.
  static AppSettings? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppSettingsScope>()?.notifier;
}

/// Giro da tela no celular: sempre deitado; automático (mesa deitada,
/// fichas e listas em pé); manual (todo o VTT acompanha o celular).
enum ScreenRotation { landscape, auto, free }
