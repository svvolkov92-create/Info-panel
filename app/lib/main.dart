import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/model.dart';
import 'core/storage.dart';
import 'smoke.dart';
import 'ui/app.dart';
import 'ui/desktop.dart';
import 'ui/blocks_proc.dart';
import 'ui/system.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = Storage();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    storage.logError('${details.exceptionAsString()}\n${details.stack}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    storage.logError('$error\n$stack');
    return true;
  };
  // окно откреплённого блока — тот же exe с ключом --block, отдельным процессом
  if (await runBlockProcessIfAny(args, (m, desk) => PanelApp(m: m, desk: desk))) return;
  final m = PanelModel(storage: storage);
  if (!m.storage.acquireSingleInstance(wait: args.contains('--restart'))) {
    // панель уже работает: показываем её и выходим; если это прежняя версия — объясняем
    if (!m.storage.activateExisting()) runApp(const AlreadyRunningApp());
    return;
  }
  m.load(demo: kIsWeb ? demoData(DateTime.now()) : null);
  DesktopWindow? desk;
  BlockWindows? multi;
  final smoke = args.where((a) => a.startsWith('--smoke=')).firstOrNull;
  if (isDesktop) {
    desk = DesktopWindow(m);
    await desk.init();
    multi = BlockWindows(m)
      ..trace = smoke != null
      ..smokeChild = smoke != null;
    desk.onQuit = multi.killAll;
    multi.start();
  }
  final sys = SystemIntegration(m, desk);
  await sys.init();
  m.start();
  runApp(PanelApp(m: m, desk: desk, sys: sys, multi: multi));
  if (smoke != null && desk != null && multi != null) {
    await runSmoke(smoke.substring(8), m, desk, multi, sys);
  }
}

/// Запущена прежняя (Python) версия панели — работать с одними данными вдвоём нельзя.
class AlreadyRunningApp extends StatelessWidget {
  const AlreadyRunningApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF1E1F24),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Панель уже запущена',
                  style: TextStyle(color: Color(0xFFE8E8EC), fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              const Text(
                'Скорее всего, работает прежняя версия панели. Закройте её: правый щелчок по значку в трее, «Выход». '
                'Затем запустите панель снова.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF8B8D98), fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextButton(onPressed: () => SystemNavigator.pop(), child: const Text('Понятно')),
            ]),
          ),
        ),
      ),
    );
  }
}
