import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:window_manager/window_manager.dart';


import 'core/core.dart';
import 'core/model.dart';
import 'core/notes.dart';
import 'ui/blocks_proc.dart';
import 'ui/app.dart' show closeDialogs, openDialogs;
import 'ui/desktop.dart';
import 'ui/panel.dart' show headerSettings;
import 'ui/system.dart';

/// Самопроверка собранной программы на настоящей Windows (запускается в CI с ключом --smoke=файл):
/// акрил и слюда включаются без падения, блок открепляется в отдельное окно (свой процесс),
/// правки доходят из панели в окно блока и обратно, окно закрывается при возврате блока,
/// панель выходит чисто.
Future<void> runSmoke(String out, PanelModel m, DesktopWindow desk, BlockWindows multi, SystemIntegration sys) async {
  final r = <String, Object?>{'multi_ready': multi.ready};
  void step(String s) => m.storage.logError('проверка: $s');
  Future<T?> waitFor<T>(FutureOr<T?> Function() f, {int seconds = 20}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (DateTime.now().isBefore(end)) {
      final v = await f();
      if (v != null && v != false) return v;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  String log() {
    try {
      return File(m.storage.logPath).readAsStringSync();
    } catch (_) {
      return '';
    }
  }

  final title = 'Информационная панель — ${blockNames['notes']}';
  try {
    await Future<void>.delayed(const Duration(seconds: 2));
    for (final kind in ['acrylic', 'mica', 'none']) {
      step('фон: $kind');
      await desk.setBackdropKind(kind);
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    r['backdrop'] = 'ok';

    // значок в трее с числом: картинка рисуется и Windows её принимает
    r['tray'] = await sys.updateTray(force: 7);
    await sys.updateTray(force: 0);
    step('трей: ${r['tray']}');

    // заметка стикером: своё окно с заголовком заметки, закрывается при «убрать»
    final sticker = stickerKey(m.addNote('Стикер проверки'));
    m.detachBlock(sticker, [400, 60, 280, 300]);
    r['sticker'] = await waitFor(() => m.storage.windowExists('Информационная панель — Стикер проверки') ? true : null);
    m.attachBlock(sticker);
    r['sticker_gone'] = await waitFor(() => !m.storage.windowExists('Информационная панель — Стикер проверки') ? true : null, seconds: 10);
    step('стикер: ${r['sticker']}, закрылся: ${r['sticker_gone']}');

    for (var round = 1; round <= 2; round++) {
      step('круг $round: открепляю блок');
      final notesBefore = m.allNotes.length;
      m.detachBlock('notes', [60.0 + 20 * round, 60, 320, 380]);
      r['window_$round'] = await waitFor(() => m.storage.windowExists(title) ? true : null);
      step('окно блока есть: ${r['window_$round']}');
      // окно блока само добавляет заметку через 3 с — должна появиться здесь
      r['block_to_main_$round'] = await waitFor(() => m.allNotes.length > notesBefore ? true : null, seconds: 15);
      step('блок → панель: ${r['block_to_main_$round']}');
      final marker = 'проверка связи $round';
      m.addTask(marker);
      m.flushSave();
      final want = m.tasks.length;
      r['main_to_block_$round'] = await waitFor(() => log().contains('окно блока notes: перечитал: задач $want') ? true : null, seconds: 10);
      step('панель → блок: ${r['main_to_block_$round']}');
      r['capsule_$round'] = await waitFor(() {
        final x = RegExp(r'окно блока notes: капсула (\d+)x(\d+)').allMatches(log()).lastOrNull;
        if (x == null) return null;
        final w = int.parse(x[1]!), h = int.parse(x[2]!);
        return (w - 150).abs() <= 3 && (h - 38).abs() <= 3 ? true : '${w}x$h';
      }, seconds: 10);
      r['capsule_back_$round'] = await waitFor(() => log().contains('окно блока notes: развёрнута 320x380') ? true : null, seconds: 10);
      step('капсула: ${r['capsule_$round']}, обратно: ${r['capsule_back_$round']}');
      await Future<void>.delayed(const Duration(seconds: 2));
      m.attachBlock('notes');
      final code = await multi.exits['notes']?.timeout(const Duration(seconds: 10), onTimeout: () => -1);
      r['block_exit_$round'] = code;
      r['window_gone_$round'] = await waitFor(() => !m.storage.windowExists(title) ? true : null, seconds: 5);
      step('окно блока закрылось с кодом $code');
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    // настройки из виджета: окно должно открыться и остаться открытым — при разных масштабах и слоях
    final logFile = File(m.storage.logPath);
    for (final (name, scale, layer) in const [('s85', 0.85, 'normal'), ('s100', 1.0, 'normal'), ('s100b', 1.0, 'bottom'), ('s120', 1.2, 'top')]) {
      m.setSetting('ui_scale', scale);
      await desk.setLayer(layer);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final logBefore = logFile.existsSync() ? logFile.readAsStringSync().length : 0;
      final before = await windowManager.getBounds();
      headerSettings?.call(); // как кнопка в шапке: её контекст пропадает, когда виджет раздвигается
      await Future<void>.delayed(const Duration(seconds: 3));
      final open1 = openDialogs.value;
      final width = (await windowManager.getBounds()).width.round();
      await Future<void>.delayed(const Duration(seconds: 2));
      final open2 = openDialogs.value;
      final logNow = logFile.existsSync() ? logFile.readAsStringSync() : '';
      r['settings_$name'] = {'open': open1, 'still': open2, 'width': '${before.width.round()} -> $width',
        'log': logNow.length > logBefore ? logNow.substring(logBefore) : ''};
      step('настройки $name: ${r['settings_$name']}');
      closeDialogs?.call();
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    r['settings_ok'] = ['s85', 's100', 's100b', 's120'].every((k) => (r['settings_$k'] as Map)['open'] == 1 && (r['settings_$k'] as Map)['still'] == 1);
  } catch (e, st) {
    r['error'] = '$e\n$st';
  }
  step('пишу результат');
  File(out).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(r));
  // выходим так же, как из меню трея «Выход»
  await desk.quit();
}
