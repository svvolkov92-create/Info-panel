import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:local_notifier/local_notifier.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../core/core.dart';
import '../core/model.dart';
import 'desktop.dart';

/// Значок в трее и уведомления Windows.
class SystemIntegration with TrayListener {
  SystemIntegration(this.m, this.desk);
  final PanelModel m;
  final DesktopWindow? desk;
  void Function(String id)? onOpenTask;
  void Function()? onSettings;
  void Function()? onNewTask;
  bool _tray = false;
  int? _badge; // число на значке сейчас
  String _tip = '';
  Timer? _trayTimer;
  bool _notifier = false;

  Future<void> init() async {
    if (desk == null || !Platform.isWindows) return;
    try {
      await trayManager.setIcon('assets/tray.ico');
      await trayManager.setToolTip('Информационная панель');
      await _menu();
      trayManager.addListener(this);
      _tray = true;
      m.addListener(_scheduleTray);
      m.clock.addListener(_scheduleTray);
      unawaited(updateTray());
      desk!.hasTray = true;
      desk!.beforeExit = () async {
        _tray = false;
        await trayManager.destroy();
      };
    } catch (e) {
      m.storage.logError('Трей не запустился: $e');
    }
    try {
      await localNotifier.setup(appName: 'Информационная панель', shortcutPolicy: ShortcutPolicy.requireCreate);
      _notifier = true;
    } catch (e) {
      m.storage.logError('Уведомления Windows недоступны: $e');
    }
  }

  void _scheduleTray() {
    _trayTimer?.cancel();
    _trayTimer = Timer(const Duration(seconds: 1), updateTray);
  }

  /// Число несделанных на сегодня — на значке, ближайшее — в подсказке. Возвращает 'ok' или текст ошибки.
  Future<String> updateTray({int? force}) async {
    if (!_tray) return 'нет трея';
    try {
      final today = m.tasksFor(m.today).where((t) => t['done'] != true).length;
      final n = force ?? today;
      final now = m.clockNow();
      final next = m.nextUp(now);
      final tip = short(
          [
            'Информационная панель',
            today == 0 ? 'На сегодня всё сделано' : 'Сегодня осталось: $today',
            if (next != null) '${two(next.$1.hour)}:${two(next.$1.minute)} ${next.$2}',
          ].join('\n'),
          120);
      if (tip != _tip) {
        _tip = tip;
        await trayManager.setToolTip(tip);
      }
      if (n != _badge) {
        _badge = n;
        if (n == 0) {
          await trayManager.setIcon('assets/tray.ico');
        } else {
          final file = File('${File(m.storage.logPath).parent.path}${Platform.pathSeparator}tray_badge_$n.ico');
          if (!file.existsSync()) file.writeAsBytesSync(icoFromPng(await _badgePng(n), 32));
          await trayManager.setIcon(file.path);
        }
      }
      return 'ok';
    } catch (e) {
      m.storage.logError('Значок в трее не обновился: $e');
      return '$e';
    }
  }

  /// Значок панели 32×32 с красным кружком и числом в правом нижнем углу.
  Future<List<int>> _badgePng(int n) async {
    final data = await rootBundle.load('assets/tray32.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final base = (await codec.getNextFrame()).image;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawImage(base, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    final label = n > 99 ? '99' : '$n';
    final tp = TextPainter(
      text: TextSpan(text: label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFFFFFFFF), height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    final w = (tp.width + 7).clamp(17.0, 32.0);
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(32 - w, 32 - 17, w, 17), const Radius.circular(8.5));
    c.drawRRect(r.inflate(1), Paint()..color = const Color(0xFFFFFFFF));
    c.drawRRect(r, Paint()..color = const Color(0xFFD93025));
    tp.paint(c, Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2));
    final img = await rec.endRecording().toImage(32, 32);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  }

  Future<void> _menu() => trayManager.setContextMenu(Menu(items: [
        MenuItem(key: 'new', label: 'Новая задача…'),
        MenuItem.separator(),
        MenuItem(key: 'show', label: 'Показать панель'),
        MenuItem(key: 'hide', label: 'Скрыть панель'),
        MenuItem.separator(),
        MenuItem(key: 'settings', label: 'Настройки…'),
        MenuItem(key: 'clickthrough', label: m.s['click_through'] == true ? 'Выключить сквозные клики' : 'Включить сквозные клики'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Выход'),
      ]));

  @override
  void onTrayIconMouseDown() => desk?.toggleVisible();

  @override
  void onTrayIconRightMouseDown() async {
    await _menu();
    await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem item) async {
    switch (item.key) {
      case 'new':
        await desk?.showPanel();
        onNewTask?.call();
      case 'show':
        await desk?.showPanel();
      case 'hide':
        await desk?.hidePanel();
      case 'settings':
        await desk?.showPanel();
        onSettings?.call();
      case 'clickthrough':
        await desk?.setClickThrough(m.s['click_through'] != true);
      case 'quit':
        await desk?.quit();
    }
  }

  /// Уведомление Windows — когда панель не на виду (свёрнута, под окнами или неактивна).
  Future<void> notify(Notice n) async {
    var sound = 'default';
    final sounds = m.s['sounds'];
    if (n.sound != null && sounds is Map) {
      final cfg = sounds[n.sound];
      if (cfg is Map && cfg['file'] is String) sound = cfg['file'] as String;
    }
    m.storage.playSound(sound);
    if (!_notifier) return;
    try {
      final focused = await windowManager.isFocused() && await windowManager.isVisible();
      if (focused) return;
    } catch (_) {
      // не узнали состояние окна — уведомление лишним не будет
    }
    final id = n.taskId;
    final note = LocalNotification(
      title: n.title,
      body: short(n.text, 120),
      silent: true,
      actions: id == null
          ? null
          : [
              LocalNotificationAction(text: 'Через 10 мин'),
              LocalNotificationAction(text: 'Через час'),
              LocalNotificationAction(text: 'Открыть'),
            ],
    );
    note.onClick = () async {
      await desk?.showPanel();
      if (id != null) onOpenTask?.call(id);
    };
    note.onClickAction = (i) async {
      if (id == null) return;
      if (i == 0) m.snooze(id, 10);
      if (i == 1) m.snooze(id, 60);
      if (i == 2) {
        await desk?.showPanel();
        onOpenTask?.call(id);
      }
    };
    await note.show();
  }

  void dispose() {
    _trayTimer?.cancel();
    if (_tray) {
      trayManager.removeListener(this);
      trayManager.destroy();
    }
  }
}
