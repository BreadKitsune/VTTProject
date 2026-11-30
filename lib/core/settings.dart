import 'dart:ui' show PlatformDispatcher, Size;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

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
  late WindowMode _windowMode;
  late int _windowSizeIndex;

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final s = AppSettings._(prefs);
    final systemLang = PlatformDispatcher.instance.locale.languageCode;
    s._language = AppLanguage.values.firstWhere(
      (l) => l.name == (prefs.getString('language') ?? systemLang),
      orElse: () => AppLanguage.pt,
    );
    s._masterVolume = prefs.getDouble('masterVolume') ?? 0.8;
    s._menuVolume = prefs.getDouble('menuVolume') ?? 0.7;
    s._windowMode = WindowMode.values.firstWhere(
      (m) => m.name == prefs.getString('windowMode'),
      orElse: () => WindowMode.windowed,
    );
    s._windowSizeIndex =
        (prefs.getInt('windowSize') ?? 0).clamp(0, windowSizes.length - 1);
    return s;
  }

  AppLanguage get language => _language;
  double get masterVolume => _masterVolume;
  double get menuVolume => _menuVolume;
  WindowMode get windowMode => _windowMode;
  int get windowSizeIndex => _windowSizeIndex;
  Size get windowSize => windowSizes[_windowSizeIndex];

  /// Volume efetivo da música do menu (geral × menu).
  double get effectiveMenuVolume => _masterVolume * _menuVolume;

  set language(AppLanguage value) {
    _language = value;
    _prefs.setString('language', value.name);
    notifyListeners();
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
    if (!isDesktop) return;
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
}
