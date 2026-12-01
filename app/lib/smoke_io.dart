import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'core/model.dart';
import 'core/notes.dart';
import 'ui/desktop.dart';
import 'ui/multi.dart';

/// Самопроверка собранной программы на настоящей Windows (запускается в CI с ключом --smoke=файл):
/// акрил и слюда включаются без падения, блок открепляется в отдельное окно,
/// правки доходят из главного окна в окно блока и обратно, окно закрывается при возврате блока.
Future<void> runSmoke(String out, PanelModel m, DesktopWindow desk, MultiWindows multi) async {
  final r = <String, Object?>{'multi_ready': multi.ready};
  multi.trace = true;
  void step(String s) => m.storage.logError('проверка: $s');
  Future<T?> waitFor<T>(Future<T?> Function() f, {int seconds = 20}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (DateTime.now().isBefore(end)) {
      final v = await f();
      if (v != null && v != false) return v;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  try {
    await Future<void>.delayed(const Duration(seconds: 2));
    for (final kind in ['acrylic', 'mica', 'none']) {
      step('фон: $kind');
      await desk.setBackdropKind(kind);
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    r['backdrop'] = 'ok';
    step('фон проверен');
    r['windows_before'] = await multi.windowCount();

    step('открепляю блок');
    m.detachBlock('notes', [60, 60, 320, 380]);
    step('блок откреплён, жду окно');
    final first = await waitFor(() => multi.query('notes', 'state'));
    r['block_state'] = first;
    r['windows_detached'] = await multi.windowCount();
    step('окно ответило: $first');

    // главное окно → окно блока
    step('добавляю задачу');
    m.addTask('проверка связи');
    step('сохраняю');
    m.flushSave();
    step('сохранено, жду окно блока');
    final want = m.tasks.length;
    r['main_to_block'] = await waitFor(() async {
      final st = await multi.query('notes', 'state');
      return st != null && (jsonDecode(st) as Map)['tasks'] == want ? true : null;
    }, seconds: 10);

    // окно блока → главное окно
    step('главное → блок: ${r['main_to_block']}');
    final notesBefore = m.allNotes.length;
    await multi.query('notes', 'smoke_add');
    r['block_to_main'] = await waitFor(() async => m.allNotes.length == notesBefore + 1 ? true : null, seconds: 10);

    step('блок → главное: ${r['block_to_main']}');
    // как человек: блок повисел на столе несколько секунд, потом его вернули
    await Future<void>.delayed(const Duration(seconds: 4));
    m.attachBlock('notes');
    step('блок возвращён');
    r['hidden_after_attach'] = await waitFor(() async => await multi.queryHidden('notes', 'visible') == 'false' ? true : null, seconds: 10);
    step('окно спрятано: ${r['hidden_after_attach']}');
    await Future<void>.delayed(const Duration(seconds: 2));
    m.detachBlock('notes', [80, 80, 320, 380]);
    r['shown_again'] = await waitFor(() async => await multi.query('notes', 'visible') == 'true' ? true : null, seconds: 10);
    step('окно показано снова: ${r['shown_again']}');
    await Future<void>.delayed(const Duration(seconds: 4));
    m.attachBlock('notes');
    step('второй возврат');
    await Future<void>.delayed(const Duration(seconds: 2));
    step('пауза прошла');
    r['windows_after'] = await multi.windowCount();
    step('окон: ${r['windows_after']}');
  } catch (e, st) {
    r['error'] = '$e\n$st';
  }
  r['last_error'] = multi.lastError;
  step('пишу результат');
  File(out).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(r));
  // выходим так же, как из меню трея «Выход»
  await desk.quit();
}
