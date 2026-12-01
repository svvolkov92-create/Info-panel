import 'dart:async';
import 'dart:convert';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

import '../core/core.dart';
import '../core/model.dart';
import '../core/notes.dart';
import '../core/storage.dart';
import 'desktop.dart';

/// Откреплённые блоки: каждый — отдельное окно со своей копией данных.
///
/// Данные одни — data.json. Окно, записавшее файл, сообщает об этом главному окну,
/// главное перечитывает файл и рассылает «перечитай» остальным. Перенос задач, напоминания
/// и прочее «по времени» делает только главное окно.
class MultiWindows {
  MultiWindows(this.m);
  final PanelModel m;
  WindowController? _self;
  final _open = <String, WindowController>{};
  final _hidden = <String, WindowController>{}; // окна вернутых в панель блоков: спрятаны, не закрыты
  final _starting = <String>{};

  /// Последняя ошибка — для проверки и журнала.
  String? lastError;

  /// Самопроверка: окна блоков пишут в журнал каждый шаг запуска.
  bool trace = false;

  bool get ready => _self != null;
  Set<String> get openBlocks => _open.keys.toSet();

  Future<bool> init() async {
    try {
      _self = await WindowController.fromCurrentEngine();
      await _self!.setWindowMethodHandler(_handle);
    } catch (e, st) {
      _self = null;
      lastError = '$e';
      m.storage.logError('Откреплённые блоки недоступны:\n$e\n$st');
      return false;
    }
    m.onSaved = _broadcast;
    m.addListener(_reconcile);
    _reconcile();
    return true;
  }

  /// Вызвать метод в окне блока (для самопроверки).
  Future<String?> query(String key, String method) async {
    final c = _open[key];
    if (c == null) return null;
    try {
      return await c.invokeMethod<String>(method);
    } catch (e) {
      lastError = '$e';
      return null;
    }
  }

  Future<int> windowCount() async => (await WindowController.getAll()).length;

  Future<String?> queryHidden(String key, String method) async {
    try {
      return await _hidden[key]?.invokeMethod<String>(method);
    } catch (e) {
      return null;
    }
  }

  Future<dynamic> _handle(MethodCall call) async {
    switch (call.method) {
      case 'saved':
        m.reloadFromDisk();
        _broadcast(except: call.arguments as String?);
        return true;
      case 'ping':
        return 'main';
    }
    return null;
  }

  void _broadcast({String? except}) {
    for (final c in _open.values) {
      if (c.windowId == except) continue;
      c.invokeMethod('reload').catchError((Object e) {
        lastError = '$e'; // окно ещё не готово — данные оно и так прочтёт при запуске
        return null;
      });
    }
  }

  /// Открыть окна для откреплённых блоков и закрыть окна блоков, которые вернули в панель.
  void _reconcile() {
    final want = {for (final k in m.detached.keys) if (blockOrder.contains(k)) k};
    for (final k in want) {
      if (_open.containsKey(k) || _starting.contains(k)) continue;
      final hidden = _hidden.remove(k);
      if (hidden != null) {
        _open[k] = hidden;
        hidden.invokeMethod('show').catchError((Object e) {
          m.storage.logError('Окно блока $k не показалось: $e');
          return null;
        });
      } else {
        _create(k);
      }
    }
    for (final k in _open.keys.toList()) {
      if (!want.contains(k)) {
        final c = _open.remove(k)!;
        _hidden[k] = c;
        c.invokeMethod('hide').catchError((Object e) {
          m.storage.logError('Окно блока $k не спряталось: $e');
          return null;
        });
      }
    }
    m.saveDelay = want.isEmpty ? const Duration(seconds: 1) : const Duration(milliseconds: 150);
  }

  Future<void> _create(String key) async {
    _starting.add(key);
    try {
      final c = await WindowController.create(WindowConfiguration(
        hiddenAtLaunch: true,
        arguments: jsonEncode({'type': 'block', 'key': key, 'main': _self!.windowId, 'trace': trace}),
      ));
      _open[key] = c;
      DesktopWindow.hasBlockWindows = true;
      if (!m.isDetached(key)) _reconcile(); // пока открывали, блок успели вернуть
    } catch (e, st) {
      lastError = '$e';
      m.storage.logError('Не удалось открыть окно блока $key:\n$e\n$st');
      m.attachBlock(key);
      m.flash('Не получилось открепить блок', 'danger');
    } finally {
      _starting.remove(key);
    }
  }
}

/// Если это окно откреплённого блока — запускает его и возвращает true.
Future<bool> runBlockWindowIfAny(Widget Function(PanelModel m, DesktopWindow desk) app) async {
  if (!isDesktop) return false;
  final WindowController self;
  try {
    self = await WindowController.fromCurrentEngine();
  } catch (_) {
    return false;
  }
  if (self.arguments.isEmpty) return false;
  final Map args;
  try {
    args = jsonDecode(self.arguments) as Map;
  } catch (_) {
    return false;
  }
  if (args['type'] != 'block') return false;
  final key = '${args['key']}';
  final trace = Storage();
  final debug = args['trace'] == true;
  void step(String s) {
    if (debug) trace.logError('окно блока $key: $s');
  }

  step('старт');
  Storage.windowTitle = 'Информационная панель — ${blockNames[key] ?? key}';
  final m = PanelModel()
    ..replica = true
    ..saveDelay = const Duration(milliseconds: 150);
  m.load();
  step('данные прочитаны');
  final main = WindowController.fromWindowId('${args['main']}');
  m.onSaved = () {
    main.invokeMethod('saved', self.windowId).catchError((Object e) {
      m.storage.logError('Главное окно не ответило: $e');
      return null;
    });
  };
  final desk = DesktopWindow(m, blockKey: key);
  // Убирать окно сразу после того, как оно нарисовалось, нельзя: движок Flutter падает
  // (самопроверка на Windows). Ждём, пока окно «устоится», — пара секунд после показа.
  var settleUntil = DateTime.now().add(const Duration(days: 1)); // до первого кадра
  Future<void> settle() async {
    final wait = settleUntil.difference(DateTime.now());
    if (wait > Duration.zero) await Future<void>.delayed(wait > const Duration(seconds: 10) ? const Duration(seconds: 10) : wait);
  }

  await self.setWindowMethodHandler((call) async {
    switch (call.method) {
      case 'reload':
        step('перечитываю');
        m.reloadFromDisk();
        step('перечитал');
        return true;
      case 'hide':
        step('прячу');
        await settle();
        await desk.quit();
        step('спрятано');
        return true;
      case 'show':
        step('показываю');
        m.reloadFromDisk();
        await desk.showBlock();
        settleUntil = DateTime.now().add(const Duration(seconds: 4));
        step('показано');
        return true;
      case 'visible':
        return '${!desk.parked && await windowManager.isVisible()}';
      case 'state':
        return jsonEncode({'key': key, 'tasks': m.tasks.length, 'notes': m.allNotes.length});
      case 'smoke_add':
        m.addNote('Из окна блока');
        m.flushSave();
        return 'ok';
    }
    return null;
  });
  step('обработчик установлен');
  await desk.init();
  step('окно готово');
  m.start();
  runApp(app(m, desk));
  step('интерфейс запущен');
  WidgetsBinding.instance.addPostFrameCallback((_) {
    settleUntil = DateTime.now().add(const Duration(seconds: 4));
    step('первый кадр нарисован');
  });
  Timer(const Duration(seconds: 2), () => step('живо через 2 с'));
  return true;
}
