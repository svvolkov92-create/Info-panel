import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../core/core.dart';
import '../core/model.dart';
import '../core/storage.dart';
import 'backdrop.dart';
import 'theme.dart';

/// Панель на ПК: окно без рамки (виджет) или обычное окно. В браузере (демо) — ничего этого нет.
final bool isDesktop = !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

class DesktopWindow with WindowListener {
  DesktopWindow(this.m, {this.blockKey});
  final PanelModel m;

  /// Окно откреплённого блока (календарь, заметки…) — не сама панель.
  final String? blockKey;
  bool get isBlock => blockKey != null;

  bool get widgetMode => isBlock || m.s['ui_mode'] != 'window';

  /// Вид панели (uiModes); у окна блока — 'block'.
  String get mode => isBlock ? 'block' : (uiModes.containsKey(m.s['ui_mode']) ? '${m.s['ui_mode']}' : 'widget');

  /// Компактные виды: лента, островки, неделя, стикер, обои — у каждого свой размер окна.
  bool get compact => const {'ribbon', 'islands', 'week', 'sticker', 'wallpaper'}.contains(mode);

  String get _boundsKey => switch (mode) { 'window' => 'ui_bounds_window', 'widget' || 'block' => 'ui_bounds', final x => 'ui_bounds_$x' };

  static const _compactSize = {
    'ribbon': Size(150, 760), 'islands': Size(240, 110), 'week': Size(330, 430), 'sticker': Size(270, 330), 'wallpaper': Size(460, 340),
  };

  List? get _storedBounds {
    final d = isBlock ? m.detached[blockKey] : null;
    final v = isBlock ? (d is Map ? d['b'] : null) : m.s[_boundsKey];
    return v is List ? v : null;
  }

  /// Слой окна: под ярлыки откреплённые блоки не встраиваем — для них это «под окнами».
  String get _layer {
    final l = '${m.s['ui_layer'] ?? 'normal'}';
    return isBlock && l == 'desktop' ? 'bottom' : l;
  }

  bool hasTray = false;
  Timer? _ctPoll;
  bool _ctIgnoring = false;

  Rect? _restore; // размер до временного расширения под большое окно
  int _room = 0;
  Timer? _boundsTimer;

  Future<void> init() async {
    await windowManager.ensureInitialized();
    await initBackdrop();
    final widget = widgetMode;
    final options = WindowOptions(
      size: isBlock ? const Size(320, 380) : (_compactSize[mode] ?? (widget ? const Size(340, 860) : const Size(980, 760))),
      minimumSize: isBlock ? const Size(30, 30) : (compact ? const Size(140, 80) : const Size(240, 240)),
      skipTaskbar: widget,
      titleBarStyle: widget ? TitleBarStyle.hidden : TitleBarStyle.normal,
      backgroundColor: backdropActive ? Colors.transparent : C.bg,
      title: Storage.windowTitle,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      if (widget) await windowManager.setAsFrameless();
      await _applyBounds();
      await applyLayer();
      await windowManager.show();
      await applyBackdrop();
      if (!widget) await windowManager.focus();
    });
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    if (mode == 'islands' && !islandKeys.keys.any(m.isDetached)) {
      // островков нет (вид включили впервые или убрали все) — поставить столбиком под часами
      // столбиком под часами; места окна ещё может не быть — тогда у правого края экрана
      final b = await windowManager.getBounds();
      final screen = await _screenOf(b.center);
      final stored = _storedBounds != null;
      m.setIslands(true, left: stored ? b.left : screen.right - 256, top: (stored ? b.bottom : screen.top + 126) + 10);
    }
    if (mode == 'wallpaper') {
      await _passThrough(true); // на обоях щелчки идут на рабочий стол; с Ctrl — в панель
    } else if (m.s['click_through'] == true && !isBlock) {
      await setClickThrough(true);
    }
    if (isBlock && _det?['capsule'] == true) {
      capsule.value = true;
      await windowManager.setResizable(false);
      await _placeCapsule();
    }
  }

  /// Окно блока снова нужно: место берём из сохранённого, показываем.
  Future<void> showBlock() async {
    await _applyBounds();
    await applyLayer();
    await windowManager.show();
  }

  Future<void> showPanel() async {
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> hidePanel() => windowManager.hide();

  Future<void> toggleVisible() async {
    if (await windowManager.isVisible()) {
      await hidePanel();
    } else {
      await showPanel();
    }
  }

  Future<void> quit() async {
    if (isBlock) {
      // окно блока — отдельный процесс: записали данные и завершились
      _boundsTimer?.cancel();
      await _saveBounds();
      m.flushSave();
      m.storage.terminate();
    }
    onQuit?.call();
    _boundsTimer?.cancel();
    _ctPoll?.cancel();
    await _saveBounds();
    m.flushSave();
    // Обычное закрытие (destroy → PostQuitMessage) роняло flutter_windows.dll при разборе движка
    // (видно в самопроверке на Windows). Данные записаны — убираем значок из трея и завершаемся сразу.
    await beforeExit?.call();
    m.storage.terminate();
  }

  /// Главная панель закрывается — закрыть и окна откреплённых блоков.
  void Function()? onQuit;

  /// Что сделать перед завершением процесса (убрать значок из трея).
  Future<void> Function()? beforeExit;

  /// Сквозные клики: щелчки проходят сквозь панель на рабочий стол; с зажатым Ctrl панель снова кликабельна.
  Future<void> setClickThrough(bool on) async {
    m.setSetting('click_through', on);
    await _passThrough(on);
  }

  Future<void> _passThrough(bool on) async {
    _ctPoll?.cancel();
    if (!on) {
      _ctIgnoring = false;
      await windowManager.setIgnoreMouseEvents(false);
      return;
    }
    _ctPoll = Timer.periodic(const Duration(milliseconds: 120), (_) async {
      final ignore = !m.storage.ctrlPressed() && _room == 0; // открыто окно (настройки, карточка) — щелчки нужны ему
      if (ignore != _ctIgnoring) {
        _ctIgnoring = ignore;
        await windowManager.setIgnoreMouseEvents(ignore);
      }
    });
  }

  Future<void> _applyBounds() async {
    final b = _storedBounds;
    if (b is List && b.length == 4 && b.every((x) => x is num)) {
      final r = Rect.fromLTWH((b[0] as num).toDouble(), (b[1] as num).toDouble(), (b[2] as num).toDouble(), (b[3] as num).toDouble());
      // окно, ушедшее за пределы экранов (отключили монитор), возвращаем на место
      final min = compact || isBlock ? 60.0 : 200.0;
      if (r.left > -10000 && r.top > -10000 && r.left < 20000 && r.top < 20000 && r.width >= min && r.height >= min) {
        await windowManager.setBounds(r);
        return;
      }
    }
    if (mode == 'ribbon') {
      // лента впервые: во всю высоту у правого края экрана
      final screen = await _screenOf((await windowManager.getBounds()).center);
      await windowManager.setBounds(Rect.fromLTWH(screen.right - 156, screen.top + 6, 150, screen.height - 12));
      return;
    }
    await windowManager.setAlignment(widgetMode ? Alignment.topRight : Alignment.center);
  }

  bool embedded = false;

  Future<void> applyLayer() async {
    final layer = _layer;
    if (layer == 'desktop') {
      if (embedded) return;
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setAlwaysOnBottom(false);
      await windowManager.setOpacity(1); // под ярлыками полупрозрачность невозможна
      await setBackdrop('none', tint: C.bg, dark: true);
      embedded = m.storage.embedInDesktop();
      if (!embedded) {
        m.s['ui_layer'] = 'bottom';
        m.save();
        m.notice(Notice('Не получилось', 'Не нашёл слой рабочего стола под ярлыками в этой версии Windows. '
            'Панель оставлена «под окнами». Подробности в журнале ошибок.', kind: 'danger', seconds: 15));
        await windowManager.setAlwaysOnBottom(true);
      } else if (m.s['desk_confirmed'] != true) {
        _askDeskConfirm();
      }
      return;
    }
    if (embedded) {
      m.storage.releaseFromDesktop();
      embedded = false;
    }
    await windowManager.setAlwaysOnTop(layer == 'top');
    await windowManager.setAlwaysOnBottom(layer == 'bottom');
    if (isBlock) {
      // окну блока лишние перестройки окна (слоистость, фон DWM) не нужны, если эффектов нет
      if (backdropActive) await applyBackdrop();
      return;
    }
    await windowManager.setOpacity(backdropActive || mode == 'wallpaper' ? 1 : ((m.s['alpha'] as num?) ?? 1).toDouble().clamp(0.3, 1.0));
    await applyBackdrop();
  }

  /// Какие эффекты фона есть в этой Windows: акрил — с Windows 10 1803, слюда — с Windows 11.
  static final int build = windowsBuild();
  static bool get acrylicSupported => build >= 17134;
  static bool get micaSupported => build >= 22000;

  /// Акрил или слюда включены и работают (под ярлыками эффект невозможен).
  bool get backdropActive {
    final kind = m.s['ui_backdrop'];
    if (embedded || _layer == 'desktop') return false;
    return (kind == 'acrylic' && acrylicSupported) || (kind == 'mica' && micaSupported);
  }

  Future<void> applyBackdrop() async {
    try {
      if (mode == 'wallpaper') {
        // на обоях фона нет совсем: виден только текст
        await windowManager.setBackgroundColor(Colors.transparent);
        await setBackdrop('transparent', tint: Colors.transparent, dark: true);
        if (!embedded) m.storage.setCaptionButtons(false);
        return;
      }
      final on = backdropActive;
      await windowManager.setBackgroundColor(on ? Colors.transparent : C.bg);
      await setBackdrop(on ? '${m.s['ui_backdrop']}' : 'none', tint: C.bg.withValues(alpha: 0.15), dark: true);
      // у виджета нет рамки, а эффект её растягивает — системные кнопки окна вылезают поверх шапки
      if (widgetMode && !embedded) m.storage.setCaptionButtons(!on);
    } catch (e, st) {
      m.storage.logError('Фон окна (акрил/слюда) не включился:\n$e\n$st');
    }
  }

  Future<void> setBackdropKind(String kind) async {
    m.setSetting('ui_backdrop', kind);
    if (backdropActive) await windowManager.setOpacity(1);
    await applyLayer();
  }

  /// Не видно панель под ярлыками — сама вернётся через 15 секунд.
  void _askDeskConfirm() {
    var answered = false;
    m.notice(Notice('Панель видна под ярлыками?', 'Если нет — ничего не нажимайте: через 15 секунд она вернётся сама.',
        seconds: 15,
        actions: [
          ('Да, видна', () {
            answered = true;
            m.setSetting('desk_confirmed', true);
          }),
          ('Нет, вернуть', () {
            answered = true;
            setLayer('bottom');
          }),
        ]));
    Timer(const Duration(milliseconds: 15500), () {
      if (!answered && embedded) {
        setLayer('bottom');
        m.notice(Notice('Вернул панель', 'Под ярлыками её не было видно, поэтому режим выключен. '
            'Пришлите, пожалуйста, журнал ошибок — там сведения о рабочем столе.', kind: 'warn', seconds: 30));
      }
    });
  }

  Future<void> setOpacity(double v) async {
    m.setSetting('alpha', v);
    if (!embedded && !backdropActive) await windowManager.setOpacity(v);
  }

  Future<void> setLayer(String layer) async {
    m.setSetting('ui_layer', layer);
    await applyLayer();
  }

  /// Переключение «виджет / окно» меняет рамку окна, поэтому панель перезапускается.
  Future<void> setMode(String mode) async {
    if (m.s['ui_mode'] == mode) return;
    await _saveBounds();
    final b = await windowManager.getBounds();
    if (this.mode == 'islands') m.setIslands(false);
    if (mode == 'islands') {
      // островки встают столбиком у того же края, где была панель
      final screen = await _screenOf(b.center);
      final left = (b.center.dx > screen.center.dx ? screen.right - 256 : screen.left + 16).roundToDouble();
      m.s['ui_bounds_islands'] ??= [left, screen.top + 16, 240.0, 110.0];
      final ib = m.s['ui_bounds_islands'] as List;
      m.setIslands(true, left: (ib[0] as num).toDouble(), top: (ib[1] as num).toDouble() + (ib[3] as num).toDouble() + 10);
    }
    m.setSetting('ui_mode', mode);
    await restart();
  }

  // ===================== лента у края: раскрывается в обычную панель =====================
  final ribbonOpen = ValueNotifier<bool>(false);
  Rect? _ribbonRect;
  Timer? _ribbonTimer;

  /// Раскрыть ленту в панель (влево от неё) или свернуть обратно.
  Future<void> openRibbon(bool open) async {
    _ribbonTimer?.cancel();
    if (open == ribbonOpen.value || mode != 'ribbon') return;
    if (open) {
      final r = _ribbonRect = await windowManager.getBounds();
      ribbonOpen.value = true;
      final screen = await _screenOf(r.center);
      final w = 360.0;
      final left = r.right - w < screen.left ? r.left : r.right - w;
      await windowManager.setBounds(Rect.fromLTWH(left, r.top, w, r.height));
    } else {
      ribbonOpen.value = false;
      final r = _ribbonRect;
      if (r != null) await windowManager.setBounds(r);
    }
  }

  /// Мышь ушла из раскрытой ленты — свернуть через мгновение (если не печатают и не открыто окно).
  void leaveRibbon() {
    _ribbonTimer?.cancel();
    if (!ribbonOpen.value) return;
    _ribbonTimer = Timer(const Duration(milliseconds: 900), () {
      final typing = FocusManager.instance.primaryFocus?.context?.widget is EditableText;
      if (_room == 0 && !typing) openRibbon(false);
    });
  }

  void enterRibbon() => _ribbonTimer?.cancel();

  Future<void> restart() async {
    m.flushSave();
    onQuit?.call();
    await beforeExit?.call();
    await m.storage.relaunch();
  }

  Future<void> _saveBounds() async {
    if (_room > 0 || capsule.value || ribbonOpen.value) return;
    final r = await windowManager.getBounds();
    final b = [r.left.roundToDouble(), r.top.roundToDouble(), r.width.roundToDouble(), r.height.roundToDouble()];
    if (isBlock) {
      final d = m.detached[blockKey];
      if (d is! Map) return; // блок уже вернули в панель
      d['b'] = b;
    } else {
      m.s[_boundsKey] = b;
    }
    m.save();
  }

  @override
  void onWindowMoved() => capsule.value ? _capsuleMoved() : _scheduleBounds();

  @override
  void onWindowResized() {
    if (!capsule.value) _scheduleBounds();
  }

  void _scheduleBounds() {
    _boundsTimer?.cancel();
    _boundsTimer = Timer(const Duration(milliseconds: 400), _saveBounds);
  }

  /// Крестик окна: при значке в трее панель прячется, выход — из меню трея.
  @override
  void onWindowClose() async {
    if (isBlock) {
      // Alt+F4 у блока — вернуть его в панель; главное окно закроет это окно само
      m.attachBlock(blockKey!);
      await quit();
      return;
    }
    if (hasTray) {
      await _saveBounds();
      m.flushSave();
      await hidePanel();
      return;
    }
    await quit();
  }

  void startDrag() {
    if (!embedded) windowManager.startDragging(); // под ярлыками окно дочернее — двигать нельзя
  }

  void startResize(ResizeEdge edge) => windowManager.startResizing(edge);

  Future<void> close() async => hasTray ? hidePanel() : quit();

  Future<void> minimize() => windowManager.minimize();

  /// Виджет узкий: на время большого окна (карточка, неделя) раздвигаем его влево, потом возвращаем.
  Future<T?> withRoom<T>(Size need, Future<T?> Function() open) async {
    if (!widgetMode) return open();
    final scale = ((m.s['ui_scale'] as num?) ?? 1).toDouble();
    final w = need.width * scale + 24, h = need.height * scale + 24;
    final b = await windowManager.getBounds();
    final bottomLayer = _layer == 'bottom';
    if (embedded) return open(); // встроенное в рабочий стол окно не раздвигаем
    if (b.width >= w && b.height >= h && !bottomLayer) return open();
    if (_room == 0) _restore = b;
    _room++;
    try {
      if (b.width < w || b.height < h) {
        await windowManager.setBounds(await _roomRect(b, w, h));
      }
      if (bottomLayer) await windowManager.setAlwaysOnBottom(false);
      await windowManager.focus();
      return await open();
    } finally {
      _room--;
      if (_room == 0) {
        final r = _restore;
        if (r != null) await windowManager.setBounds(r);
        await applyLayer();
      }
    }
  }

  /// Куда раздвинуть виджет: в сторону, где есть место, и не дальше краёв экрана.
  // ===================== капсула у края экрана (окно откреплённого блока) =====================
  /// Блок свёрнут в капсулу: маленькая плашка у края экрана, при наведении раскрывается.
  final capsule = ValueNotifier<bool>(false);

  /// Капсула сейчас раскрыта наведением.
  final capsuleOpen = ValueNotifier<bool>(false);
  String _edge = 'right';
  Timer? _closeTimer;
  bool _snapping = false;

  Map? get _det => isBlock ? m.detached[blockKey] as Map? : null;

  static const capsuleLong = 150.0, capsuleShort = 38.0;

  Future<Rect> _screenOf(Offset p) async {
    var screen = const Rect.fromLTWH(0, 0, 1920, 1040);
    try {
      final displays = await screenRetriever.getAllDisplays();
      for (final d in displays) {
        final r = (d.visiblePosition ?? Offset.zero) & (d.visibleSize ?? d.size);
        if (d == displays.first) screen = r;
        if (r.contains(p)) return r;
      }
    } catch (e) {
      m.storage.logError('Не удалось узнать размер экрана: $e');
    }
    return screen;
  }

  /// Ближайший к точке край экрана.
  static String nearestEdge(Rect screen, Offset p) {
    final d = {'left': p.dx - screen.left, 'right': screen.right - p.dx, 'top': p.dy - screen.top, 'bottom': screen.bottom - p.dy};
    return d.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
  }

  /// Прямоугольник капсулы у края: по краю ставим так, чтобы центр совпал с точкой p.
  static Rect capsuleRect(Rect screen, String edge, Offset p) {
    // всегда плашкой поперёк: Windows не даёт сделать окно уже ~136 px (самопроверка), вертикальная не выйдет
    const w = capsuleLong, h = capsuleShort;
    final x = switch (edge) {
      'left' => screen.left,
      'right' => screen.right - w,
      _ => (p.dx - w / 2).clamp(screen.left, screen.right - w).toDouble(),
    };
    final y = switch (edge) {
      'top' => screen.top,
      'bottom' => screen.bottom - h,
      _ => (p.dy - h / 2).clamp(screen.top, screen.bottom - h).toDouble(),
    };
    return Rect.fromLTWH(x, y, w, h);
  }

  /// Раскрытая капсула: полный размер блока, прижатый к тому же краю.
  static Rect openRect(Rect screen, String edge, Rect cap, Size full) {
    final w = math.min(full.width, screen.width), h = math.min(full.height, screen.height);
    final x = switch (edge) {
      'left' => screen.left,
      'right' => screen.right - w,
      _ => (cap.center.dx - w / 2).clamp(screen.left, screen.right - w).toDouble(),
    };
    final y = switch (edge) {
      'top' => screen.top,
      'bottom' => screen.bottom - h,
      _ => (cap.center.dy - h / 2).clamp(screen.top, screen.bottom - h).toDouble(),
    };
    return Rect.fromLTWH(x, y, w, h);
  }

  Size get _fullSize {
    final b = _storedBounds;
    return b != null && b.length == 4 ? Size((b[2] as num).toDouble(), (b[3] as num).toDouble()) : const Size(320, 380);
  }

  Future<void> _placeCapsule({Offset? at}) async {
    final cur = await windowManager.getBounds();
    final c = _det?['cap'];
    final p = at ?? (c is List && c.length == 2 ? Offset((c[0] as num).toDouble(), (c[1] as num).toDouble()) : cur.center);
    final screen = await _screenOf(p);
    _edge = nearestEdge(screen, p);
    final r = capsuleRect(screen, _edge, p);
    _snapping = true;
    await windowManager.setBounds(r);
    _snapping = false;
    final d = _det;
    if (d != null) {
      d['cap'] = [r.center.dx.roundToDouble(), r.center.dy.roundToDouble()];
      m.save();
    }
  }

  /// Свернуть блок в капсулу у ближайшего края (или развернуть обратно).
  Future<void> setCapsule(bool on) async {
    final d = _det;
    if (d == null) return;
    if (on) {
      await _saveBounds(); // полный размер запоминаем до сворачивания
      d['capsule'] = true;
      capsuleOpen.value = false;
      capsule.value = true;
      await windowManager.setResizable(false);
      await _placeCapsule(at: (await windowManager.getBounds()).center);
    } else {
      d.remove('capsule');
      capsule.value = false;
      capsuleOpen.value = false;
      await windowManager.setResizable(true);
      final cap = await windowManager.getBounds();
      final screen = await _screenOf(cap.center);
      _snapping = true;
      await windowManager.setBounds(openRect(screen, _edge, cap, _fullSize));
      _snapping = false;
      await _saveBounds();
    }
    m.save();
  }

  /// Мышь над капсулой — раскрыть; ушла — свернуть через мгновение (если не печатают и не открыто окно).
  Future<void> hoverCapsule(bool inside) async {
    if (!capsule.value) return;
    _closeTimer?.cancel();
    if (inside) {
      if (capsuleOpen.value) return;
      capsuleOpen.value = true;
      final cap = await windowManager.getBounds();
      final screen = await _screenOf(cap.center);
      _snapping = true;
      await windowManager.setBounds(openRect(screen, _edge, cap, _fullSize));
      _snapping = false;
    } else {
      _closeTimer = Timer(const Duration(milliseconds: 700), () async {
        final typing = FocusManager.instance.primaryFocus?.context?.widget is EditableText;
        if (!capsule.value || !capsuleOpen.value || _room > 0 || typing) return;
        capsuleOpen.value = false;
        await _placeCapsule();
      });
    }
  }

  /// После перетаскивания свёрнутой капсулы — прилипнуть к ближайшему краю.
  void _capsuleMoved() {
    if (_snapping || !capsule.value || capsuleOpen.value) return;
    _boundsTimer?.cancel();
    _boundsTimer = Timer(const Duration(milliseconds: 350), () async {
      await _placeCapsule(at: (await windowManager.getBounds()).center);
    });
  }

  Future<Rect> _roomRect(Rect b, double w, double h) async {
    var screen = Rect.fromLTWH(0, 0, 1920, 1040);
    try {
      final displays = await screenRetriever.getAllDisplays();
      for (final d in displays) {
        final pos = d.visiblePosition ?? Offset.zero;
        final size = d.visibleSize ?? d.size;
        final r = pos & size;
        if (r.contains(b.center)) {
          screen = r;
          break;
        }
        if (d == displays.first) screen = r;
      }
    } catch (e) {
      m.storage.logError('Не удалось узнать размер экрана: $e');
    }
    final nw = math.min(math.max(b.width, w), screen.width);
    final nh = math.min(math.max(b.height, h), screen.height);
    // по умолчанию растём влево (виджет обычно справа), но не за левый край экрана
    final left = (b.right - nw).clamp(screen.left, screen.right - nw);
    final top = b.top.clamp(screen.top, screen.bottom - nh);
    return Rect.fromLTWH(left.toDouble(), top.toDouble(), nw, nh);
  }
}
