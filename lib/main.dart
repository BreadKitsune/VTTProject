import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/l10n.dart';
import 'core/menu_music.dart';
import 'core/platform.dart';
import 'core/settings.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await AppSettings.load();

  if (isMobile) {
    // A mesa foi pensada para celular deitado (paisagem).
    await SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }

  runApp(HubApp(settings: settings, music: MenuMusic(settings)));

  // Diagnóstico de tela (Linux): imprime tamanho e escala que o Flutter recebe.
  if (safeWindow || Platform.environment['HUB_DEBUG_METRICS'] == '1') {
    void report() {
      for (final v in WidgetsBinding.instance.platformDispatcher.views) {
        debugPrint('HUB metrics: physical=${v.physicalSize.width.round()}x${v.physicalSize.height.round()} dpr=${v.devicePixelRatio} uiScale=${settings.uiScale}');
      }
    }
    WidgetsBinding.instance.platformDispatcher.onMetricsChanged = () {
      report();
      WidgetsBinding.instance.handleMetricsChanged();
    };
    WidgetsBinding.instance.endOfFrame.then((_) => report());
  }

  if (canManageWindow) {
    // Tamanho/tela cheia só depois do primeiro quadro: no Linux, redimensionar
    // antes do runApp deixava o desenho preso no tamanho inicial (num canto da
    // janela, com o resto preto).
    await WidgetsBinding.instance.endOfFrame;
    final window = WindowManager.instance.getCurrent();
    if (window != null) {
      window.title = AppStrings.appTitle;
      window.minimumSize = const Size(960, 600).toNative();
      await settings.applyWindow();
      window.show();
      window.focus();
    }
  }
}

class HubApp extends StatelessWidget {
  const HubApp({super.key, required this.settings, required this.music});

  final AppSettings settings;
  final MenuMusic music;

  @override
  Widget build(BuildContext context) {
    return AppSettingsScope(
      settings: settings,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => MaterialApp(
          title: AppStrings.appTitle,
          debugShowCheckedModeBanner: false,
          theme: buildHubTheme(),
          locale: Locale(settings.language.name),
          supportedLocales: const [Locale('pt'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: HomeScreen(music: music),
          // Escala da interface: aumenta/diminui tudo sem perder o toque certo.
          builder: (context, child) {
            final scale = settings.uiScale;
            if (scale == 1.0 || child == null) return child ?? const SizedBox.shrink();
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(size: mq.size / scale, devicePixelRatio: mq.devicePixelRatio * scale),
              child: FittedBox(
                fit: BoxFit.fill,
                alignment: Alignment.topLeft,
                child: SizedBox(width: mq.size.width / scale, height: mq.size.height / scale, child: child),
              ),
            );
          },
        ),
      ),
    );
  }
}
