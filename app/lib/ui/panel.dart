import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart' show ResizeEdge;

import '../core/core.dart';
import '../core/model.dart';
import '../core/notes.dart';
import 'blocks.dart';
import 'desktop.dart';
import 'gtd.dart';
import 'modes.dart';
import 'notes.dart';
import 'scope.dart';
import 'tasks_block.dart';
import 'theme.dart';
import 'widgets.dart';
import 'windows.dart';

/// Вся панель: шапка с часами и блоки. В окне шириной от 720 — две колонки.
class PanelView extends StatelessWidget {
  const PanelView({super.key, this.desk});
  final DesktopWindow? desk;

  static const rightColumn = {'tasks', 'future', 'week'};

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final gap = m.s['ui_compact'] == false ? 10.0 : 6.0;
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 720 && (desk == null || !desk!.widgetMode || c.maxWidth >= 900);
      final keys = m.visibleBlocks;
      if (m.focusActive) {
        return ListView(padding: EdgeInsets.all(gap + 2), children: [Header(desk: desk), SizedBox(height: gap), const FocusView()]);
      }
      if (!wide) {
        return Scrollbar(
          child: ListView(padding: EdgeInsets.fromLTRB(gap + 2, gap + 2, gap + 2, gap + 12), children: [
            Header(desk: desk),
            SizedBox(height: gap),
            WhatsNewCard(gap: gap),
            for (final k in keys) BlockCard(blockKey: k, gap: gap),
          ]),
        );
      }
      final left = keys.where((k) => !rightColumn.contains(k)).toList();
      final right = keys.where(rightColumn.contains).toList();
      // широкое окно: слева разделы (панель, заметки, GTD)
      final gtd = c.maxWidth >= 860;
      final view = m.s['gtd'] == false && m.gtdView != 'notes' ? 'panel' : m.gtdView;
      final panel = gtd && view == 'notes'
          ? Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 12, 12),
              child: NotesManager(key: ValueKey(m.noteOpenSeq), initial: m.noteOpen),
            )
          : gtd && view != 'panel'
          ? Scrollbar(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(4, 2, 12, 16),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: GtdView(view: view, onGo: m.setGtdView),
                  ),
                ),
              ),
            )
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 340,
                child: Scrollbar(child: ListView(children: [WhatsNewCard(gap: gap), for (final k in left) BlockCard(blockKey: k, gap: gap)])),
              ),
              SizedBox(width: gap + 4),
              Expanded(
                child: Scrollbar(child: ListView(children: [for (final k in right) BlockCard(blockKey: k, gap: gap)])),
              ),
            ]);
      return Padding(
        padding: EdgeInsets.all(gap + 2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Header(desk: desk),
          SizedBox(height: gap),
          Expanded(
            child: gtd
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const SizedBox(width: 196, child: SingleChildScrollView(child: GtdRail())),
                    SizedBox(width: gap + 6),
                    Expanded(child: panel),
                  ])
                : panel,
          ),
        ]),
      );
    });
  }
}

/// Шапка: часы, дата, поиск, меню, настройки; у виджета — перетаскивание и закрытие.
class Header extends StatelessWidget {
  const Header({super.key, this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final compact = m.s['ui_compact'] != false;
    final clock = ValueListenableBuilder(
      valueListenable: m.clock,
      builder: (_, now, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${two(now.hour)}:${two(now.minute)}',
            style: TextStyle(fontSize: compact ? 32 : 42, fontWeight: FontWeight.w300, height: 1, color: C.fg)),
        SizedBox(height: compact ? 3 : 6),
        Text('${weekdays[wd(now)]}, ${dayLong(now)} ${now.year}', style: T.small.copyWith(color: C.muted)),
        if (m.nextUp(m.clockNow()) case (final at, final title))
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${nextUpWhen(at, m.clockNow())} — $title',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.small.copyWith(color: at.difference(m.clockNow()).inMinutes < 15 ? C.warn : C.accent),
            ),
          ),
      ]),
    );
    final head = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _dragArea(clock)),
        const _SaveMark(),
        if (m.s['gtd'] != false) _InboxButton(desk: desk),
        IconBtn(Icons.search, 'Поиск задач (Ctrl+F)', () => sc.actions.openSearch(context)),
        PopupMenuButton<VoidCallback>(
          tooltip: 'Меню',
          icon: Icon(Icons.more_horiz, size: 18, color: C.muted),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 220),
          onSelected: (f) => f(),
          itemBuilder: (_) => [
            PopupMenuItem(value: () => sc.actions.openPalette(context), child: const Text('Все команды (Ctrl+K)')),
            PopupMenuItem(value: () => sc.actions.openWeek(context), child: const Text('Неделя')),
            PopupMenuItem(value: () => sc.actions.openMatrix(context), child: const Text('Матрица Эйзенхауэра')),
            if (m.s['gtd'] != false) PopupMenuItem(value: () => sc.actions.openGtd(context, 'inbox'), child: const Text('GTD: входящие, проекты…')),
            PopupMenuItem(value: () => _templates(context), child: const Text('Шаблоны…')),
            PopupMenuItem(value: () => sc.actions.openEvening(context), child: const Text('Итог дня')),
            PopupMenuItem(value: () => sc.actions.openWeeklyReview(context), child: const Text('Обзор недели')),
            PopupMenuItem(value: () => sc.actions.openLongLivers(context), child: const Text('Долгожители: что переносится')),
            PopupMenuItem(value: () => sc.actions.openYear(context), child: const Text('Год выполненного')),
            PopupMenuItem(value: () => sc.actions.openUnload(context), child: const Text('Разгрузить выбранный день…')),
            PopupMenuItem(value: m.clearDone, child: const Text('Убрать выполненные за выбранный день')),
            const PopupMenuDivider(),
            PopupMenuItem(value: m.undo, child: const Text('Отменить (Ctrl+Z)')),
            PopupMenuItem(value: m.redo, child: const Text('Повторить (Ctrl+Y)')),
            PopupMenuItem(value: () => _toggleAll(m), child: const Text('Свернуть или развернуть все блоки')),
            const PopupMenuDivider(),
            PopupMenuItem(value: () => sc.actions.openSettings(context), child: const Text('Настройки…')),
          ],
        ),
        IconBtn(Icons.tune, 'Настройки', () => sc.actions.openSettings(context)),
        // самопроверка открывает настройки ровно так же — от кнопки в шапке
        Builder(builder: (context) {
          if (desk != null) headerSettings = () => sc.actions.openSettings(context); // не копия панели в настройках
          return const SizedBox.shrink();
        }),
        if (desk != null && desk!.widgetMode)
          IconBtn(Icons.close, desk!.hasTray ? 'Скрыть в трей (вернуть — щелчок по значку)' : 'Закрыть панель', desk!.close),
      ]),
    );
    return head;
  }

  /// Часы и дата — ручка для перетаскивания виджета. Перетаскивание начинается сразу при нажатии:
  /// иначе движение мыши перехватывает прокрутка панели. Кнопки справа остаются обычными кнопками.
  Widget _dragArea(Widget child) {
    if (desk == null || !desk!.widgetMode) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (e.buttons == 1) desk!.startDrag();
        },
        child: child,
      ),
    );
  }

  void _toggleAll(PanelModel m) {
    final keys = m.visibleBlocks;
    final collapse = !keys.every(m.collapsed);
    for (final k in keys) {
      (m.s['collapsed'] as Map)[k] = collapse;
    }
    m.touch();
  }

  Future<void> _templates(BuildContext context) async {
    final items = templateMenu(context);
    final box = context.findRenderObject() as RenderBox?;
    final pos = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final f = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx + 20, pos.dy + 40, pos.dx + 300, pos.dy),
      items: items,
    );
    f?.call();
  }
}

/// Что изменилось в этой версии (номер — whatsNewId в core.dart): карточка покажется один раз.
const whatsNew = [
  'Новые виды панели: лента у края, островки, мини-неделя, бумажный стикер и прямо на обоях. Правый щелчок — меню с выбором вида',
  'Настройки разложены на восемь блоков-тем, поиск ищет во всех сразу, а справа видно, как панель выглядит с новыми настройками',
  'Итог дня вечером, «Долгожители» — что вы переносите чаще всего — и «Год выполненного» (в меню ⋯)',
  'Время, оценка и перенос задачи — щелчком прямо в строке, без окна',
  'Ctrl+щелчок и Shift+щелчок выбирают несколько задач — их можно перенести, пометить или закрыть разом',
  'Выбранной задаче хватает одной клавиши: З — завтра, Д — дата, О — оценка, 1–3 — приоритет. Зажмите Alt — подсказка',
  'При вводе «#» и «@» панель подсказывает метки, а над списком — плашки меток для фильтра',
  '«◷ по часам» — день на шкале: задачи без времени перетаскиваются на час, накладки обведены',
];

class WhatsNewCard extends StatelessWidget {
  const WhatsNewCard({super.key, required this.gap});
  final double gap;

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    if (m.s['seen_whats_new'] == whatsNewId) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.only(bottom: gap),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 8),
      decoration: BoxDecoration(
        color: mix(C.block, C.accent, 0.12),
        borderRadius: BorderRadius.circular(C.cardRadius),
        border: Border.all(color: C.accent.withValues(alpha: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.auto_awesome, size: 15, color: C.accent),
          const SizedBox(width: 6),
          Expanded(child: Text('Что нового', style: T.title)),
          IconBtn(Icons.close, 'Понятно, скрыть', () => m.setSetting('seen_whats_new', whatsNewId), size: 14),
        ]),
        for (final line in whatsNew)
          Padding(
            padding: const EdgeInsets.only(top: 3, right: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('•  ', style: T.small.copyWith(color: C.accent)),
              Expanded(child: Text(line, style: T.small)),
            ]),
          ),
      ]),
    );
  }
}

/// Название окна блока; у стикера — заголовок заметки.
String blockTitle(PanelModel m, String key) {
  if (islandKeys[key] case final name?) return name;
  final id = stickerNote(key);
  if (id == null) return blockNames[key] ?? key;
  final n = m.findNote(id);
  return n == null ? 'Заметка' : noteTitle(n);
}

/// Нажать «Настройки» в шапке (для самопроверки).
VoidCallback? headerSettings;

/// «через 25 мин» в пределах часа, дальше — «в 14:00».
String nextUpWhen(DateTime at, DateTime now) {
  final mins = (at.difference(now).inSeconds / 60).ceil();
  if (mins <= 0) return 'сейчас';
  if (mins < 60) return 'через $mins мин';
  return 'в ${two(at.hour)}:${two(at.minute)}';
}

/// Сохранено ли: тихая галочка, кружок во время записи, отметка слияния, красный знак при ошибке.
class _SaveMark extends StatelessWidget {
  const _SaveMark();

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    return ValueListenableBuilder<String>(
      valueListenable: m.saveState,
      builder: (context, st, _) {
        final (icon, color, tip) = switch (st) {
          'saving' => (Icons.sync, C.muted, 'Сохраняю…'),
          'merged' => (Icons.merge_type, C.accent, 'Слиты правки из другого окна или с другого компьютера'),
          'error' => (Icons.error_outline, C.danger, 'Не удалось сохранить. Щёлкните — откроется журнал ошибок'),
          _ => (Icons.cloud_done_outlined, C.faint, 'Всё сохранено${m.storage.customDir ? ' в ${m.storage.dataDir}' : ''}'),
        };
        return Tooltip(
          message: tip,
          child: InkWell(
            borderRadius: BorderRadius.circular(5),
            onTap: st == 'error' ? () => m.storage.openExternal(m.storage.logPath) : null,
            child: Padding(padding: const EdgeInsets.all(4), child: Icon(icon, size: 14, color: color)),
          ),
        );
      },
    );
  }
}

/// Значок входящих в шапке: число неразобранных. В окне с колонкой GTD открывает раздел, в виджете — окно GTD.
class _InboxButton extends StatelessWidget {
  const _InboxButton({this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final n = sc.m.inboxCount;
    return Tooltip(
      message: n == 0 ? 'Входящие пусты' : 'Во входящих $n — разобрать',
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        hoverColor: C.hover,
        onTap: () {
          final w = MediaQuery.sizeOf(context).width;
          final rail = w >= 860 && (desk == null || !desk!.widgetMode || w >= 900);
          if (rail) {
            sc.m.setGtdView(sc.m.gtdView == 'inbox' ? 'panel' : 'inbox');
          } else {
            sc.actions.openGtd(context, 'inbox');
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.inbox_outlined, size: 16, color: n > 0 ? C.accent : C.muted),
            if (n > 0) Padding(padding: const EdgeInsets.only(left: 2), child: Text('$n', style: T.tiny.copyWith(color: C.accent))),
          ]),
        ),
      ),
    );
  }
}

/// Блок панели: заголовок со стрелкой сворачивания и сводкой, тело.
/// Окно откреплённого блока: один блок, его можно таскать за значок слева и вернуть в панель.
class BlockWindowView extends StatelessWidget {
  const BlockWindowView({super.key, required this.desk});
  final DesktopWindow desk;

  @override
  Widget build(BuildContext context) {
    if (desk.blockKey!.startsWith('isl:')) return IslandView(island: desk.blockKey!, desk: desk);
    final full = Scrollbar(
      child: ListView(
        padding: const EdgeInsets.all(4),
        children: [BlockCard(blockKey: desk.blockKey!, gap: 0, window: desk)],
      ),
    );
    return ValueListenableBuilder(
      valueListenable: desk.capsule,
      builder: (context, cap, _) {
        if (!cap) return full;
        return MouseRegion(
          onEnter: (_) => desk.hoverCapsule(true),
          onExit: (_) => desk.hoverCapsule(false),
          child: ValueListenableBuilder(
            valueListenable: desk.capsuleOpen,
            builder: (context, open, _) => open ? full : _Capsule(desk: desk),
          ),
        );
      },
    );
  }
}

/// Свёрнутый блок: значок, число и название; потянуть — переставить к другому краю.
class _Capsule extends StatelessWidget {
  const _Capsule({required this.desk});
  final DesktopWindow desk;

  static const icons = {
    'calendar': Icons.calendar_month, 'goals': Icons.flag_outlined, 'tasks': Icons.check_circle_outline,
    'future': Icons.upcoming_outlined, 'week': Icons.view_week_outlined, 'pomo': Icons.timer_outlined,
    'notes': Icons.sticky_note_2_outlined, 'stats': Icons.insights, 'events': Icons.event_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final key = desk.blockKey!;
    final count = switch (key) {
      'tasks' => '${m.tasksFor(m.today).where((t) => t['done'] != true).length}',
      'notes' => '${m.notes().length}',
      'calendar' => '${m.today.day}',
      'pomo' => m.pomoRunning ? '${(m.pomoLeft / 60).ceil()}′' : '',
      _ => '',
    };
    // у задач и календаря вместо названия — что ближе всего: встреча или задача со временем, иначе первая несделанная
    String label = blockTitle(m, key);
    String? tip;
    if (key == 'tasks' || key == 'calendar') {
      final now = m.clockNow();
      final next = m.nextUp(now);
      final first = m.tasksFor(m.today).where((t) => t['done'] != true).firstOrNull;
      if (next != null) {
        label = '${two(next.$1.hour)}:${two(next.$1.minute)} ${next.$2}';
        tip = '${nextUpWhen(next.$1, now)} — ${next.$2}';
      } else if (key == 'tasks' && first != null) {
        label = first['text'] as String;
        tip = label;
      }
    }
    return LayoutBuilder(builder: (context, c) {
      final vertical = c.maxHeight > c.maxWidth;
      final parts = [
        Icon(icons[key] ?? (stickerNote(key) != null ? Icons.sticky_note_2_outlined : Icons.widgets_outlined), size: 16, color: C.accent),
        if (count.isNotEmpty) Text(count, style: T.small.copyWith(fontWeight: FontWeight.w600)),
        if (!vertical)
          Flexible(
            child: Tooltip(
              message: tip ?? '',
              child: Text(label, style: T.tiny.copyWith(color: tip != null ? C.fg : null), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
      ];
      return Listener(
        onPointerDown: (_) => desk.startDrag(),
        child: Container(
          decoration: BoxDecoration(color: C.block, borderRadius: BorderRadius.circular(19)),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(6),
          child: vertical
              ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [for (final p in parts) Padding(padding: const EdgeInsets.all(2), child: p)])
              : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final p in parts) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: p),
                ]),
        ),
      );
    });
  }
}

class BlockCard extends StatefulWidget {
  const BlockCard({super.key, required this.blockKey, required this.gap, this.window});
  final String blockKey;
  final double gap;

  /// Блок открыт в своём окне — в шапке ручка для перетаскивания и «вернуть в панель».
  final DesktopWindow? window;

  @override
  State<BlockCard> createState() => _BlockCardState();
}

class _BlockCardState extends State<BlockCard> {
  bool hover = false;
  String get blockKey => widget.blockKey;
  double get gap => widget.gap;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final shut = m.collapsed(blockKey);
    final compact = m.s['ui_compact'] != false;
    final (Widget title, Widget? trailing, Widget body) = switch (blockKey) {
      'calendar' => (Text('Календарь', style: T.title), null, const CalendarBlock()),
      'goals' => (
          Text('Цели недели', style: T.title),
          _count(m.weekGoals().where((g) => g['done'] == true).length, m.weekGoals().length),
          const GoalsBlock()
        ),
      'tasks' => (const TasksHeader(), null, const TasksBlock()),
      'future' => (Text('Будущие задачи', style: T.title), _num(m.futureTasks().length), const FutureBlock()),
      'week' => (
          Text('Неделя', style: T.title),
          IconBtn(Icons.open_in_full, 'Открыть неделю крупно', () => sc.actions.openWeek(context), size: 13),
          Padding(padding: const EdgeInsets.only(top: 6), child: WeekStrip(start: m.today)),
        ),
      'pomo' => (const PomoHeader(), null, const PomoBlock()),
      'notes' => (Text('Заметки', style: T.title), null, const NotesBlock()),
      'stats' => (Text('Итоги недели', style: T.title), null, const StatsBlock()),
      'events' => (Text('События', style: T.title), null, const EventsBlock()),
      _ when stickerNote(blockKey) != null => (
          Text(blockTitle(m, blockKey), style: T.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          null,
          Padding(
            padding: const EdgeInsets.only(top: 4),
            // редактору нужна высота: стикер занимает окно целиком
            child: SizedBox(
              height: math.max(120.0, MediaQuery.sizeOf(context).height - 64),
              child: NoteEditor(
                key: ValueKey(blockKey),
                id: stickerNote(blockKey)!,
                sticker: true,
                onOpenNote: (id) {
                  if (id != null) sc.actions.detachBlock(stickerKey(id)); // ссылка на заметку — ещё один стикер рядом
                },
              ),
            ),
          ),
        ),
      _ => (Text(blockKey), null, const SizedBox.shrink()),
    };
    final summary = shut ? _summary(m) : null;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final win = widget.window;
    final detachBtn = win == null && hover && sc.actions.canDetach
        ? IconBtn(Icons.open_in_new, 'Открепить на рабочий стол', () => sc.actions.detachBlock(blockKey), size: 13)
        : null;
    final card = Container(
      margin: EdgeInsets.only(bottom: gap),
      padding: compact ? const EdgeInsets.fromLTRB(8, 5, 10, 7) : const EdgeInsets.fromLTRB(10, 8, 12, 10),
      decoration: BoxDecoration(color: C.block, borderRadius: BorderRadius.circular(C.cardRadius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => m.toggleCollapsed(blockKey),
          borderRadius: BorderRadius.circular(4),
          child: Row(children: [
            if (win != null)
              Tooltip(
                message: 'Перетащить',
                child: Listener(
                  onPointerDown: (_) => win.startDrag(),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: Padding(padding: const EdgeInsets.only(right: 2), child: Icon(Icons.drag_indicator, size: 15, color: C.faint)),
                  ),
                ),
              ),
            AnimatedRotation(
              turns: shut ? -0.25 : 0,
              duration: still ? Duration.zero : const Duration(milliseconds: 200),
              child: Icon(Icons.expand_more, size: 16, color: C.muted),
            ),
            const SizedBox(width: 2),
            Expanded(child: title),
            if (summary != null) Padding(padding: const EdgeInsets.only(left: 6), child: Text(summary, style: T.tiny)),
            if (!shut && trailing != null) trailing,
            if (detachBtn != null) detachBtn,
            if (win != null)
              ValueListenableBuilder(
                valueListenable: win.capsule,
                builder: (_, cap, __) => IconBtn(cap ? Icons.unfold_more : Icons.unfold_less,
                    cap ? 'Не сворачивать в капсулу' : 'Свернуть в капсулу у края экрана', () => win.setCapsule(!cap), size: 13),
              ),
            if (win != null)
              stickerNote(blockKey) != null
                  ? IconBtn(Icons.close, 'Закрыть стикер (заметка останется)', () => sc.actions.attachBlock(blockKey), size: 13)
                  : IconBtn(Icons.close_fullscreen, 'Вернуть в панель', () => sc.actions.attachBlock(blockKey), size: 13),
          ]),
        ),
        // плавно: высота съезжает, содержимое при раскрытии проявляется (без анимации, если она отключена в Windows)
        AnimatedSize(
          duration: still ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeInOutCubic,
          alignment: Alignment.topCenter,
          child: shut
              ? const SizedBox(width: double.infinity)
              : still
                  ? body
                  : TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 200),
                      builder: (_, v, child) => Opacity(opacity: v, child: child),
                      child: body,
                    ),
        ),
      ]),
    );
    if (win != null || !sc.actions.canDetach) return card;
    return MouseRegion(onEnter: (_) => setState(() => hover = true), onExit: (_) => setState(() => hover = false), child: card);
  }

  Widget _count(int a, int b) => Text(b == 0 ? '' : '$a/$b', style: T.tiny);
  Widget _num(int n) => Text(n == 0 ? '' : '$n', style: T.tiny);

  String? _summary(PanelModel m) {
    switch (blockKey) {
      case 'calendar':
        return '${dayLong(m.today)}, ${wdShort[wd(m.today)].toLowerCase()}';
      case 'future':
        final f = m.futureTasks();
        return f.isEmpty ? null : 'ближайшая ${futureDateText(fromIso(f.first['date'] as String), m.today)}, ${f.length}';
      case 'events':
        final e = m.events;
        if (e.isEmpty) return null;
        final n = daysBetween(m.today, fromIso(e.first['date'] as String));
        return '${short(e.first['title'] as String, 18)}, ${n == 0 ? 'сегодня' : 'через ${pluralDays(n)}'}';
      case 'goals':
        final g = m.weekGoals();
        return g.isEmpty ? null : '${g.where((x) => x['done'] == true).length} из ${g.length}';
      case 'notes':
        final all = m.notes();
        if (all.isEmpty) return null;
        return '${short(noteTitle(all.first), 18)}${all.length > 1 ? ' и ещё ${all.length - 1}' : ''}';
      case 'week':
        final total = [for (var i = 0; i < 7; i++) m.loadMinutes(addDays(m.today, i))].fold<int>(0, (a, b) => a + b);
        return total == 0 ? null : fmtEst(total);
    }
    return null;
  }
}

/// Уголки для изменения размера виджета без рамки.
class ResizeGrips extends StatelessWidget {
  const ResizeGrips({super.key, required this.desk});
  final DesktopWindow desk;

  @override
  Widget build(BuildContext context) {
    Widget grip(ResizeEdge edge, MouseCursor cursor, Alignment al, IconData icon) => Align(
          alignment: al,
          child: MouseRegion(
            cursor: cursor,
            child: GestureDetector(
              onPanStart: (_) => desk.startResize(edge),
              child: SizedBox(width: 16, height: 16, child: Icon(icon, size: 10, color: C.faint)),
            ),
          ),
        );
    return Stack(children: [
      grip(ResizeEdge.bottomRight, SystemMouseCursors.resizeDownRight, Alignment.bottomRight, Icons.south_east),
      grip(ResizeEdge.bottomLeft, SystemMouseCursors.resizeDownLeft, Alignment.bottomLeft, Icons.south_west),
    ]);
  }
}

/// Всплывающие уведомления в углу панели: напоминания, конец помидора.
class Toasts extends StatefulWidget {
  const Toasts({super.key, required this.onOpen});
  final void Function(String id) onOpen;
  @override
  State<Toasts> createState() => _ToastsState();
}

class _ToastsState extends State<Toasts> {
  final items = <(int, Notice)>[];
  StreamSubscription<Notice>? sub;
  int seq = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sub ??= Scope.of(context).m.notices.listen((n) {
      final id = ++seq;
      setState(() => items.add((id, n)));
      Timer(Duration(seconds: n.seconds ?? (n.kind == 'remind' ? 120 : 25)), () => _close(id));
    });
  }

  void _close(int id) {
    if (mounted) setState(() => items.removeWhere((x) => x.$1 == id));
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (id, n) in items)
            Container(
              margin: const EdgeInsets.only(top: 6),
              constraints: const BoxConstraints(maxWidth: 420),
              decoration: BoxDecoration(
                color: C.card,
                borderRadius: BorderRadius.circular(8),
                border: Border(left: BorderSide(color: levelColor(n.kind == 'remind' ? 'accent' : n.kind), width: 4)),
                boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 14, offset: Offset(0, 6))],
              ),
              child: InkWell(
                onTap: () => _close(id),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(n.title, style: T.title.copyWith(color: levelColor(n.kind == 'remind' ? 'accent' : n.kind))),
                    Text(n.text, style: T.norm),
                    if (n.actions.isNotEmpty)
                      Wrap(children: [
                        for (final (label, f) in n.actions)
                          Btn(label, () {
                            f();
                            _close(id);
                          }, pad: 4),
                      ]),
                    if (n.taskId != null)
                      Wrap(children: [
                        Btn('через 10 мин', () {
                          m.snooze(n.taskId!, 10);
                          _close(id);
                        }, pad: 4),
                        Btn('через час', () {
                          m.snooze(n.taskId!, 60);
                          _close(id);
                        }, pad: 4),
                        Btn('завтра', () {
                          m.snoozeTomorrow(n.taskId!);
                          _close(id);
                        }, pad: 4),
                        Btn('открыть', () {
                          _close(id);
                          widget.onOpen(n.taskId!);
                        }, pad: 4),
                      ]),
                    Text('нажмите, чтобы закрыть', style: T.tiny.copyWith(color: C.faint, fontSize: 10)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
