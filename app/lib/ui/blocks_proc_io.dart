import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

import '../core/core.dart';
import '../core/model.dart';
import '../core/notes.dart';
import '../core/storage.dart';
import 'desktop.dart';
import 'panel.dart' show blockTitle;

/// Слежение за data.json: файл записало другое окно (панель или откреплённый блок) — перечитываем.
class DataSync {
  DataSync(this.m, {this.onReload});
  final PanelModel m;
  final void Function()? onReload;
  StreamSubscription<void>? _sub;
  Timer? _debounce;

  void start() {
    _sub = m.storage.dataChanges().listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 120), check);
    }, onError: (Object e) => m.storage.logError('Слежение за data.json: $e'));
  }

  void check() {
    final text = m.storage.readText();
    if (text == null || text == m.storage.lastSynced) return; // своя же запись или уже прочитано
    if (m.hasPendingSave) {
      m.flushSave(); // есть несохранённое — запись сольёт обе версии
      onReload?.call(); // чужие правки теперь и у нас
      return;
    }
    try {
      final d = jsonDecode(text);
      if (d is Map<String, dynamic>) {
        m.storage.lastSynced = text;
        m.reloadFromDisk(d);
        onReload?.call();
      }
    } catch (_) {
      // файл дописывается — придёт следующее событие
    }
  }

  void stop() => _sub?.cancel();
}

/// Главная панель: для каждого откреплённого блока запускает отдельный процесс с его окном.
/// Окна блоков — это та же программа с ключом --block; у каждого свой движок Flutter в своём
/// процессе (несколько движков в одном процессе падали на Windows). Данные общие — data.json.
class BlockWindows {
  BlockWindows(this.m);
  final PanelModel m;
  final _procs = <String, Process>{};
  final _starting = <String>{};
  final Map<String, Future<int>> exits = {};
  bool trace = false;
  bool smokeChild = false;
  late final DataSync sync = DataSync(m);

  bool get ready => Platform.isWindows;

  void start() {
    sync.start();
    m.addListener(_reconcile);
    _reconcile();
  }

  void _reconcile() {
    final islands = m.s['ui_mode'] == 'islands';
    final want = {
      for (final k in m.detached.keys)
        if (blockOrder.contains(k) || _liveSticker(k) || (islands && islandKeys.containsKey(k))) k,
    };
    for (final k in want) {
      if (!_procs.containsKey(k) && !_starting.contains(k)) _launch(k);
    }
    // вернутые в панель блоки закрываются сами, когда видят это в data.json
    m.saveDelay = want.isEmpty ? const Duration(seconds: 1) : const Duration(milliseconds: 150);
  }

  bool _liveSticker(String key) {
    final n = m.findNote(stickerNote(key));
    return n != null && n['trashed'] == null;
  }

  Future<void> _launch(String key) async {
    _starting.add(key);
    try {
      final p = await Process.start(Platform.resolvedExecutable, [
        '--block=$key',
        '--parent=$pid',
        if (trace) '--trace',
        if (smokeChild) '--smoke-child',
      ]);
      unawaited(p.stdout.drain<void>());
      unawaited(p.stderr.drain<void>());
      _procs[key] = p;
      exits[key] = p.exitCode;
      unawaited(p.exitCode.then((code) {
        if (_procs[key] == p) _procs.remove(key);
        if (code != 0) {
          m.storage.logError('Окно блока $key закрылось с кодом $code');
          if (m.isDetached(key)) {
            m.attachBlock(key);
            m.flash('Окно блока закрылось — блок вернулся в панель', 'warn');
          }
        }
      }));
    } catch (e, st) {
      m.storage.logError('Не удалось открыть окно блока $key:\n$e\n$st');
      m.attachBlock(key);
      m.flash('Не получилось открепить блок', 'danger');
    } finally {
      _starting.remove(key);
    }
  }

  void killAll() {
    for (final p in _procs.values) {
      p.kill();
    }
  }
}

/// Если программа запущена окном откреплённого блока (--block=…) — запускает его и возвращает true.
Future<bool> runBlockProcessIfAny(List<String> args, Widget Function(PanelModel m, DesktopWindow desk) app) async {
  String? arg(String name) => args.where((a) => a.startsWith('--$name=')).map((a) => a.substring(name.length + 3)).firstOrNull;
  final key = arg('block');
  if (key == null || !isDesktop) return false;
  final parent = int.tryParse(arg('parent') ?? '');
  final trace = args.contains('--trace');
  final m = PanelModel()
    ..replica = true
    ..saveDelay = const Duration(milliseconds: 150);
  final noteId = stickerNote(key);
  bool gone() => noteId != null && (m.findNote(noteId) == null || m.findNote(noteId)!['trashed'] != null);
  void step(String s) {
    if (trace) m.storage.logError('окно блока $key: $s');
  }

  m.load();
  Storage.windowTitle = 'Информационная панель — ${blockTitle(m, key)}';
  step('данные прочитаны');
  Never leave() {
    if (m.hasPendingSave) m.flushSave();
    step('закрываюсь');
    m.storage.terminate();
  }

  if (!m.isDetached(key)) leave(); // блок уже вернули в панель
  if (gone()) {
    m.attachBlock(key); // заметку удалили — стикер больше не нужен
    leave();
  }
  final desk = DesktopWindow(m, blockKey: key);
  final sync = DataSync(m, onReload: () => step('перечитал: задач ${m.tasks.length}'));
  // своя запись тоже могла слить чужие правки (окно писало одновременно с панелью)
  m.onSaved = () => step('перечитал: задач ${m.tasks.length}');
  m.addListener(() {
    if (!m.isDetached(key)) leave(); // вернули — здесь или в панели
    if (gone()) {
      m.attachBlock(key);
      leave();
    }
  });
  sync.start();
  if (parent != null) {
    // главная панель закрылась (или упала) — окну блока тоже пора
    Timer.periodic(const Duration(seconds: 2), (_) {
      if (!m.storage.processAlive(parent)) leave();
    });
  }
  await desk.init();
  step('окно готово');
  m.start();
  runApp(app(m, desk));
  WidgetsBinding.instance.addPostFrameCallback((_) => step('первый кадр нарисован'));
  if (args.contains('--smoke-child')) {
    Timer(const Duration(seconds: 3), () async {
      m.addNote('Из окна блока');
      m.flushSave();
      step('заметка добавлена');
      await desk.setCapsule(true);
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final c = await windowManager.getBounds();
      step('капсула ${c.width.round()}x${c.height.round()}');
      await desk.setCapsule(false);
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final f = await windowManager.getBounds();
      step('развёрнута ${f.width.round()}x${f.height.round()}');
    });
  }
  return true;
}
