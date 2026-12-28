import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/error_log.dart';
import 'core/frame_stats.dart';
import 'core/identity.dart';
import 'core/l10n.dart';
import 'core/last_server.dart';
import 'core/menu_music.dart';
import 'core/platform.dart';
import 'core/screen_diag.dart';
import 'core/settings.dart';
import 'ui/home_screen.dart';
import 'ui/startup_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/confirm.dart';
import 'ui/widgets/error_indicator.dart';
import 'ui/widgets/safe_build.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Registro em memória para o aviso de erro (triângulo vermelho).
  ErrorLog.instance.install();
  // Parte da tela que falhar ao montar vira um aviso (não um quadro cinza).
  installBrokenPartWidget();
  final settings = await AppSettings.load();

  // Perfil do aparelho (ID secreto gerado na primeira abertura).
  final profile = await UserProfile.load();
  if (profile.configured) settings.pingColor = profile.color;
  // Login do último servidor só vale enquanto o app está aberto.
  LastServer.clear();
  AppLifecycleListener(
    // X da janela: confirma antes de fechar (e a mesa do mestre salva).
    onExitRequested: () async {
      if (!await AppExitGuard.confirm(HubApp.navigatorKey.currentContext)) return AppExitResponse.cancel;
      LastServer.clear();
      return AppExitResponse.exit;
    },
    onDetach: LastServer.clear,
  );

  if (isMobile) {
    // A mesa foi pensada para celular deitado (paisagem).
    await SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }

  // Diagnóstico de desempenho: HUB_FPS_LOG=<arquivo> grava o FPS por segundo.
  final fpsLog = Platform.environment['HUB_FPS_LOG'];
  if (fpsLog != null && fpsLog.isNotEmpty) FrameStats.instance.logTo(fpsLog);

  runApp(HubApp(settings: settings, music: MenuMusic(settings)));

  // Diagnóstico de tela (Linux): HUB_DEBUG_METRICS=1.
  if (safeWindow || Platform.environment['HUB_DEBUG_METRICS'] == '1') ScreenDiag.start(settings.uiScale);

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

  /// O aviso de erro fica acima do Navigator e abre os diálogos por aqui.
  static final navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return AppSettingsScope(
      settings: settings,
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => MaterialApp(
          title: AppStrings.appTitle,
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,
          theme: buildHubTheme(),
          locale: Locale(settings.language.name),
          supportedLocales: const [Locale('pt'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // Aviso, verificação dos sistemas e carga antes do menu.
          home: StartupGate(child: HomeScreen(music: music)),
          // Escala da interface: aumenta/diminui tudo sem perder o toque certo.
          builder: (context, child) => Stack(children: [
            Positioned.fill(child: _scaled(context, child)),
            // Aviso de erro em qualquer tela, no canto inferior esquerdo.
            ErrorIndicator(navigatorKey: navigatorKey),
            if (settings.showFps) const Positioned(top: 0, left: 0, child: SafeArea(child: FpsCounter())),
          ]),
        ),
      ),
    );
  }

  Widget _scaled(BuildContext context, Widget? child) {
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
  }
}
