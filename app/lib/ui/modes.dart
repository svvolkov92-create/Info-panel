import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/core.dart';
import '../core/model.dart';
import '../core/notes.dart';
import 'desktop.dart';
import 'panel.dart';
import 'scope.dart';
import 'task_menu.dart';
import 'tasks_block.dart' show DragChip;
import 'theme.dart';
import 'widgets.dart';

/// Главное окно в компактном виде: что показать вместо обычной панели.
Widget modeView(String mode, DesktopWindow? desk) => switch (mode) {
      'ribbon' => RibbonView(desk: desk),
      'islands' => IslandView(island: 'clock', desk: desk),
      'week' => MiniWeekView(desk: desk),
      'sticker' => StickerView(desk: desk),
      'wallpaper' => WallpaperView(desk: desk),
      _ => PanelView(desk: desk),
    };

/// Правый щелчок по компактному виду: новая задача, смена вида, настройки.
Future<void> showModeMenu(BuildContext context, Offset at, DesktopWindow? desk, {List<PopupMenuEntry<VoidCallback>> extra = const []}) async {
  final sc = Scope.of(context);
  final m = sc.m;
  final size = MediaQuery.sizeOf(context);
  final cur = desk?.mode ?? '${m.s['ui_mode']}';
  final f = await showMenu<VoidCallback>(
    context: context,
    color: C.card,
    position: RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
    items: [
      PopupMenuItem(value: () => _newTask(context), height: 30, child: Text('Новая задача…', style: T.small)),
      ...extra,
      const PopupMenuDivider(),
      PopupMenuItem(enabled: false, height: 24, child: Text('Вид панели', style: T.tiny)),
      for (final e in uiModes.entries)
        PopupMenuItem(
          value: () => desk?.setMode(e.key),
          height: 28,
          child: Row(children: [
            SizedBox(width: 18, child: cur == e.key ? Icon(Icons.check, size: 14, color: C.accent) : null),
            Text(e.value, style: T.small),
          ]),
        ),
      const PopupMenuDivider(),
      PopupMenuItem(value: () => sc.actions.openPalette(context), height: 30, child: Text('Все команды (Ctrl+K)', style: T.small)),
      PopupMenuItem(value: () => sc.actions.openSettings(context), height: 30, child: Text('Настройки…', style: T.small)),
    ],
  );
  if (f != null && context.mounted) f();
}

Future<void> _newTask(BuildContext context) {
  final m = Scope.of(context).m;
  return inputDialog(context, 'Новая задача', 'Как в поле ввода: «15:00 созвон ~30м #работа».', [('Задача', '')], (v) {
    if (v[0].isEmpty) return 'Напишите задачу';
    m.addTask(v[0]);
    return null;
  }, okText: 'Добавить');
}

/// Обёртка компактного вида: правый щелчок — меню, перетаскивание за [handle] — двигает окно.
class _ModeFrame extends StatelessWidget {
  const _ModeFrame({required this.desk, required this.child, this.extra = const []});
  final DesktopWindow? desk;
  final Widget child;
  final List<PopupMenuEntry<VoidCallback>> extra;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: (e) => showModeMenu(context, e.globalPosition, desk, extra: extra),
        child: child,
      );
}

/// Ручка для перетаскивания окна.
class _Drag extends StatelessWidget {
  const _Drag({required this.desk, required this.child});
  final DesktopWindow? desk;
  final Widget child;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.move,
        child: GestureDetector(onPanStart: (_) => desk?.startDrag(), child: child),
      );
}

String _dayTitle(DateTime d) => '${weekdays[wd(d)]}, ${d.day} ${monthsGen[d.month - 1]}';

// ===================== 1. лента у края =====================

/// Узкая лента дня у края экрана: часы сверху вниз, встречи и задачи отрезками, красная черта — сейчас.
/// Дела без времени: с оценкой — пунктиром в свободные окна, без оценки — точками в «кармане» внизу.
class RibbonView extends StatelessWidget {
  const RibbonView({super.key, this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final d = desk;
    if (d == null) return _Ribbon(desk: d);
    return MouseRegion(
      onEnter: (_) => d.enterRibbon(),
      onExit: (_) => d.leaveRibbon(),
      child: ValueListenableBuilder<bool>(
        valueListenable: d.ribbonOpen,
        builder: (context, open, _) => open
            ? Stack(children: [
                PanelView(desk: d),
                Positioned(
                  left: 4,
                  top: 4,
                  child: IconBtn(Icons.keyboard_double_arrow_right, 'Свернуть в ленту', () => d.openRibbon(false), size: 15),
                ),
              ])
            : _Ribbon(desk: d),
      ),
    );
  }
}

class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final now = m.clockNow();
    final nowMin = now.hour * 60 + now.minute;
    final day = m.today;
    final tasks = m.tasksFor(day);
    final meetings = [for (final mt in m.meetingsOn(day)) if (hmMinutes(mt.start) != null) mt];
    final timed = [for (final t in tasks) if (hmMinutes(t['time'] as String?) != null) t];
    final loose = [for (final t in tasks) if (t['done'] != true && hmMinutes(t['time'] as String?) == null) t];
    int lenOf(Json t) => t['est'] is num ? math.max(5, (t['est'] as num).round()) : 0;
    final busy = <(int, int)>[
      for (final mt in meetings) (hmMinutes(mt.start)!, hmMinutes(mt.end) ?? hmMinutes(mt.start)! + 30),
      for (final t in timed) if (t['done'] != true) (hmMinutes(t['time'] as String)!, hmMinutes(t['time'] as String)! + math.max(15, lenOf(t))),
    ];
    final gaps = m.s['ribbon_loose'] != 'pocket';
    final dayEnd = 21 * 60;
    // раньше начала рабочего дня (8:00) дела без времени не ставим — ночью они встали бы на 4 утра
    final starts = gaps ? planIntoGaps([for (final t in loose) lenOf(t)], busy, math.max(nowMin, 8 * 60), dayEnd) : List<int?>.filled(loose.length, null);
    // пересекающиеся задачи со временем — в две дорожки, чтобы не лежали друг на друге
    final laneOf = <Json, int>{};
    var lane0End = -1;
    for (final t in [...timed]..sort((a, b) => hmMinutes(a['time'] as String)!.compareTo(hmMinutes(b['time'] as String)!))) {
      final s0 = hmMinutes(t['time'] as String)!;
      if (s0 >= lane0End) {
        laneOf[t] = 0;
        lane0End = s0 + math.max(15, lenOf(t));
      } else {
        laneOf[t] = 1;
      }
    }
    final ghosts = [for (var i = 0; i < loose.length; i++) if (starts[i] != null) (loose[i], starts[i]!)];
    final pocket = [for (var i = 0; i < loose.length; i++) if (starts[i] == null) loose[i]];
    var from = 8 * 60, to = dayEnd;
    for (final (a, b) in busy) {
      from = math.min(from, a ~/ 60 * 60);
      to = math.max(to, math.min(24 * 60, (b + 59) ~/ 60 * 60));
    }
    final next = m.nextUp(now);

    return _ModeFrame(
      desk: desk,
      extra: [
        PopupMenuItem(
          value: () => m.setSetting('ribbon_loose', gaps ? 'pocket' : 'gaps'),
          height: 30,
          child: Text(gaps ? 'Дела без времени — в карман' : 'Дела без времени — в свободные окна', style: T.small),
        ),
      ],
      child: Container(
        color: C.window,
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Drag(
            desk: desk,
            child: Tooltip(
              message: next == null ? _dayTitle(day) : '${nextUpWhen(next.$1, now)} — ${next.$2}',
              child: Row(children: [
                Expanded(child: Text('${two(now.hour)}:${two(now.minute)}', style: T.title.copyWith(fontSize: 18))),
                if (desk != null) IconBtn(Icons.keyboard_double_arrow_left, 'Раскрыть панель', () => desk!.openRibbon(true), size: 15),
              ]),
            ),
          ),
          if (next != null)
            Text('${two(next.$1.hour)}:${two(next.$1.minute)} ${next.$2}',
                style: T.tiny.copyWith(color: C.accent), maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final h = c.maxHeight, w = c.maxWidth;
              double y(int min) => (min - from) / (to - from) * h;
              const label = 20.0;
              final lane = w - label - 2;
              Widget block(int s, int e,
                  {required Color color, required String tip, bool done = false, bool ghost = false, bool meeting = false, String? id, int track = 0}) {
                final top = y(s), height = math.max(ghost ? 8.0 : 10.0, y(e) - y(s) - 1);
                final left = label + (meeting ? lane * 0.62 : lane * 0.3 * track);
                final width = meeting ? lane * 0.38 : lane * (track == 0 && !laneOf.containsValue(1) ? 0.6 : 0.3) - 1;
                final box = Container(
                  decoration: BoxDecoration(
                    color: ghost ? color.withValues(alpha: 0.18) : (meeting ? color.withValues(alpha: 0.22) : color.withValues(alpha: done ? 0.3 : 0.85)),
                    border: Border.all(color: color.withValues(alpha: ghost ? 0.8 : (meeting ? 0.9 : 0)), width: ghost ? 1 : 1.2),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  alignment: Alignment.topLeft,
                  child: height >= 13
                      ? Text(tip.split('\n').first, maxLines: 1, overflow: TextOverflow.clip,
                          style: TextStyle(fontSize: 9.5, height: 1.2, color: meeting || ghost ? C.fg : C.onAccent))
                      : null,
                );
                return Positioned(
                  top: top,
                  left: left,
                  width: width,
                  height: height,
                  child: Tooltip(
                    message: tip,
                    child: id == null ? box : InkWell(onTap: () => sc.actions.openCard(context, id), child: box),
                  ),
                );
              }

              return Stack(clipBehavior: Clip.hardEdge, children: [
                if (nowMin > from) Positioned(top: 0, left: label, right: 0, height: y(math.min(nowMin, to)), child: ColoredBox(color: C.fg.withValues(alpha: 0.03))),
                // часы: подпись и цель для перетаскивания из кармана
                for (var hr = from ~/ 60; hr < to ~/ 60; hr++)
                  Positioned(
                    top: y(hr * 60),
                    left: 0,
                    right: 0,
                    height: y(hr * 60 + 60) - y(hr * 60),
                    child: DragTarget<DragTask>(
                      onAcceptWithDetails: (dd) => m.placeAt(dd.data.id, day, '${two(hr)}:00'),
                      builder: (_, cand, __) => Container(
                        decoration: BoxDecoration(
                          color: cand.isNotEmpty ? C.accent.withValues(alpha: 0.25) : null,
                          border: Border(top: BorderSide(color: C.faint.withValues(alpha: 0.35), width: 0.5)),
                        ),
                        alignment: Alignment.topLeft,
                        child: Text('$hr', style: T.tiny.copyWith(fontSize: 9.5, color: C.faint)),
                      ),
                    ),
                  ),
                for (final mt in meetings)
                  block(hmMinutes(mt.start)!, hmMinutes(mt.end) ?? hmMinutes(mt.start)! + 30,
                      color: C.rest, meeting: true, tip: '${mt.title}\n${mt.start}${mt.end != null ? '–${mt.end}' : ''} · встреча'),
                for (final t in timed)
                  block(hmMinutes(t['time'] as String)!, hmMinutes(t['time'] as String)! + math.max(15, lenOf(t)),
                      color: tagColorOf(t), done: t['done'] == true, id: t['id'] as String, track: laneOf[t] ?? 0,
                      tip: '${t['text']}\n${t['time']}${lenOf(t) > 0 ? ' · ${fmtEst(lenOf(t))}' : ''}'),
                for (final (t, s) in ghosts)
                  block(s, s + lenOf(t), color: tagColorOf(t), ghost: true, id: t['id'] as String,
                      tip: '${t['text']}\nпримерно ${two(s ~/ 60)}:${two(s % 60)} · ${fmtEst(lenOf(t))} — время не назначено'),
                if (nowMin >= from && nowMin <= to)
                  Positioned(top: y(nowMin), left: label - 4, right: 0, child: IgnorePointer(child: Container(height: 2, color: C.danger))),
              ]);
            }),
          ),
          if (pocket.isNotEmpty) ...[
            Divider(height: 10, color: C.faint.withValues(alpha: 0.4)),
            Tooltip(
              message: 'Без времени: ${pocket.map((t) => t['text']).join(', ')}\nТочку можно перетащить на час',
              child: Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.center, children: [
                for (final t in pocket)
                  Draggable<DragTask>(
                    data: DragTask(t['id'] as String),
                    dragAnchorStrategy: pointerDragAnchorStrategy,
                    feedback: DragChip(text: t['text'] as String),
                    child: TaskMenu(
                      id: t['id'] as String,
                      child: Container(width: 11, height: 11, decoration: BoxDecoration(color: tagColorOf(t), shape: BoxShape.circle)),
                    ),
                  ),
                Text('${pocket.length}', style: T.tiny.copyWith(fontWeight: FontWeight.w700)),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Цвет задачи по первой метке, без меток — акцент.
Color tagColorOf(Json t) {
  final tags = [for (final g in (t['tags'] as List?) ?? const []) '$g'].where((g) => !g.startsWith('@'));
  return tags.isEmpty ? C.accent : tagColor(tags.first);
}

// ===================== 6. островки =====================

/// Маленькая плашка на рабочем столе. Главное окно — часы, остальные — отдельные окна (isl:*).
class IslandView extends StatelessWidget {
  const IslandView({super.key, required this.island, this.desk});
  final String island;
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final now = m.clockNow();
    final open = [for (final t in m.tasksFor(m.today)) if (t['done'] != true) t];
    VoidCallback? tap;
    final Widget body;
    switch (island) {
      case 'clock':
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('${two(now.hour)}:${two(now.minute)}', style: T.title.copyWith(fontSize: 34, height: 1.1, fontWeight: FontWeight.w800)),
          Text(_dayTitle(now).toLowerCase(), style: T.small.copyWith(color: C.muted)),
        ]);
      case 'isl:next':
        final next = m.nextUp(now);
        tap = () => sc.actions.openWeek(context);
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('Ближайшее', style: T.tiny),
          Text(next == null ? 'Сегодня больше ничего по времени' : '${two(next.$1.hour)}:${two(next.$1.minute)}  ${next.$2}',
              style: T.norm.copyWith(color: next == null ? C.muted : C.fg, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          if (next != null) Text(nextUpWhen(next.$1, now), style: T.tiny.copyWith(color: C.rest)),
        ]);
      case 'isl:count':
        final done = m.tasksFor(m.today).length - open.length;
        tap = () => _newTask(context);
        body = Row(children: [
          Text('${open.length}', style: T.title.copyWith(fontSize: 32, fontWeight: FontWeight.w800, color: open.isEmpty ? C.ok : C.fg)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(open.isEmpty ? 'всё сделано' : 'дел осталось', style: T.small),
              Text('сделано $done · щелчок — новая', style: T.tiny),
            ]),
          ),
        ]);
      case 'isl:pomo':
        final left = m.pomoLeft;
        final task = m.findTask(m.s['pomo_task'] as String?);
        tap = m.pomoToggle;
        body = Row(children: [
          Text('${two(left ~/ 60)}:${two(left % 60)}',
              style: T.title.copyWith(fontSize: 24, fontWeight: FontWeight.w800, color: m.pomoRunning ? C.danger : C.muted)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(task?['text'] as String? ?? (m.pomoRunning ? m.pomoModeName : 'Щелчок — начать помидор'),
                style: T.small, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ]);
      case 'isl:note':
        final notes = m.notes();
        final n = notes.where((x) => x['pinned'] == true).firstOrNull ?? notes.firstOrNull;
        tap = () => sc.actions.openNotes(context, n?['id'] as String?);
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(n == null ? 'Заметка' : noteTitle(n), style: T.tiny.copyWith(color: C.warn), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(n == null ? 'Заметок пока нет — щелчок, чтобы написать' : short(noteBody(n).replaceAll('\n', ' '), 140),
              style: T.small, maxLines: 3, overflow: TextOverflow.ellipsis),
        ]);
      default:
        body = Text(island);
    }
    return _ModeFrame(
      desk: desk,
      extra: [
        if (island.startsWith('isl:'))
          PopupMenuItem(value: () => m.attachBlock(island), height: 30, child: Text('Убрать этот островок', style: T.small)),
        if (island == 'clock')
          PopupMenuItem(value: () => m.setIslands(true), height: 30, child: Text('Вернуть убранные островки', style: T.small)),
      ],
      child: GestureDetector(
        onPanStart: (_) => desk?.startDrag(),
        onTap: tap,
        child: Container(
          decoration: BoxDecoration(
            color: island == 'isl:note' ? mix(C.window, C.warn, 0.14) : C.window,
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          alignment: Alignment.centerLeft,
          child: body,
        ),
      ),
    );
  }
}

// ===================== 8. мини-неделя =====================

/// Семь столбиков недели (план и сделано, точки — встречи) и дела выбранного дня под ними.
class MiniWeekView extends StatelessWidget {
  const MiniWeekView({super.key, this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final start = addDays(m.selected, -wd(m.selected));
    final days = [for (var i = 0; i < 7; i++) addDays(start, i)];
    final plans = [for (final d in days) m.tasksFor(d)];
    final maxN = math.max(4, plans.fold<int>(0, (a, l) => math.max(a, l.length)));
    final limit = m.dayHoursMinutes();
    final sel = m.selected;
    final list = m.tasksFor(sel);
    final end = days.last;
    return _ModeFrame(
      desk: desk,
      child: Container(
        color: C.window,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Drag(
            desk: desk,
            child: Row(children: [
              IconBtn(Icons.chevron_left, 'Прошлая неделя', () => m.selectDay(addDays(sel, -7)), size: 15),
              Expanded(
                child: Text(
                  start.month == end.month ? 'Неделя ${start.day}–${end.day} ${monthsGen[end.month - 1]}' : 'Неделя ${start.day}.${two(start.month)}–${end.day}.${two(end.month)}',
                  style: T.title,
                  textAlign: TextAlign.center,
                ),
              ),
              IconBtn(Icons.chevron_right, 'Следующая неделя', () => m.selectDay(addDays(sel, 7)), size: 15),
            ]),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 120,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < 7; i++)
                Expanded(child: _WeekColumn(day: days[i], tasks: plans[i], maxN: maxN, limit: limit)),
            ]),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text(sel == m.today ? 'Сегодня' : _dayTitle(sel), style: T.small.copyWith(fontWeight: FontWeight.w600))),
            IconBtn(Icons.add, 'Новая задача', () => _newTask(context), size: 15),
          ]),
          Divider(height: 8, color: C.faint.withValues(alpha: 0.4)),
          Expanded(
            child: list.isEmpty
                ? Text('Дел нет. Перетащите задачу на любой столбик, чтобы перенести её на тот день.', style: T.tiny)
                : ListView(children: [for (final t in list) _CheckRow(t: t)]),
          ),
        ]),
      ),
    );
  }
}

class _WeekColumn extends StatelessWidget {
  const _WeekColumn({required this.day, required this.tasks, required this.maxN, required this.limit});
  final DateTime day;
  final List<Json> tasks;
  final int maxN;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final done = tasks.where((t) => t['done'] == true).length;
    final est = tasks.where((t) => t['done'] != true).fold<int>(0, (a, t) => a + (t['est'] is num ? (t['est'] as num).round() : 0));
    final over = limit > 0 && est > limit;
    final meet = m.meetingsOn(day).length;
    final today = day == m.today, sel = day == m.selected;
    final full = tasks.isEmpty ? 4.0 : 6 + tasks.length / maxN * 74;
    return DragTarget<DragTask>(
      onAcceptWithDetails: (dd) => m.moveTaskDate(dd.data.id, day),
      builder: (context, cand, _) => InkWell(
        onTap: () => m.selectDay(day),
        borderRadius: BorderRadius.circular(6),
        child: Tooltip(
          message: '${_dayTitle(day)}: ${plural(tasks.length, 'дело', 'дела', 'дел')}, сделано $done'
              '${est > 0 ? ', осталось ${fmtEst(est)}' : ''}${over ? ' — больше рабочего дня' : ''}${meet > 0 ? ', встреч: $meet' : ''}',
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(color: cand.isNotEmpty ? C.accent.withValues(alpha: 0.2) : (sel ? C.selected : null), borderRadius: BorderRadius.circular(6)),
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              SizedBox(
                height: 8,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var k = 0; k < math.min(meet, 3); k++)
                    Container(width: 5, height: 5, margin: const EdgeInsets.symmetric(horizontal: 1), decoration: BoxDecoration(color: C.rest, shape: BoxShape.circle)),
                ]),
              ),
              Container(
                width: 22,
                height: full,
                decoration: BoxDecoration(
                  color: C.card,
                  borderRadius: BorderRadius.circular(4),
                  border: over ? Border.all(color: C.danger, width: 1.5) : null,
                ),
                alignment: Alignment.bottomCenter,
                child: tasks.isEmpty
                    ? null
                    : FractionallySizedBox(
                        heightFactor: done / tasks.length,
                        widthFactor: 1,
                        child: Container(decoration: BoxDecoration(color: today ? C.accent : C.ok, borderRadius: BorderRadius.circular(4))),
                      ),
              ),
              const SizedBox(height: 3),
              Text(wdShort[wd(day)], style: T.tiny.copyWith(color: today ? C.accent : C.muted, fontWeight: today ? FontWeight.w700 : null)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Строка дела: отметка, текст, время или оценка; можно перетащить на другой день.
class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.t});
  final Json t;
  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final id = t['id'] as String;
    final done = t['done'] == true;
    final meta = t['time'] as String? ?? (t['est'] is num ? fmtEst((t['est'] as num).round()) : '');
    return Draggable<DragTask>(
      data: DragTask(id),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: DragChip(text: t['text'] as String),
      child: TaskMenu(
        id: id,
        child: InkWell(
          onTap: () => sc.actions.openCard(context, id),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              InkWell(
                onTap: () => m.toggleTask(id),
                child: Icon(done ? Icons.check_box : Icons.check_box_outline_blank, size: 16, color: done ? C.ok : C.muted),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(t['text'] as String,
                    style: T.small.copyWith(color: done ? C.faint : C.fg, decoration: done ? TextDecoration.lineThrough : null),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              Text(meta, style: T.tiny),
            ]),
          ),
        ),
      ),
    );
  }
}

// ===================== 9. бумажный стикер =====================

const _paper = Color(0xFFFCE98A), _paperInk = Color(0xFF3A3320), _paperLine = Color(0xFFB9A95A);
const _hand = TextStyle(fontFamily: 'Segoe Print', fontFamilyFallback: ['Comic Sans MS', 'Ink Free'], color: _paperInk);

/// Жёлтый стикер: дела дня чек-листом рукописным шрифтом, внизу — закреплённая заметка.
class StickerView extends StatelessWidget {
  const StickerView({super.key, this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final day = m.today;
    final list = m.tasksFor(day);
    final pinned = m.notes().where((n) => n['pinned'] == true).firstOrNull;
    return _ModeFrame(
      desk: desk,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF3A8), _paper]),
        ),
        padding: const EdgeInsets.fromLTRB(16, 0, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Drag(
            desk: desk,
            child: Center(
              child: Container(width: 70, height: 16, margin: const EdgeInsets.only(bottom: 6), color: Colors.white.withValues(alpha: 0.45)),
            ),
          ),
          _Drag(desk: desk, child: Text('${weekdays[wd(day)]}, ${two(day.day)}.${two(day.month)}', style: _hand.copyWith(fontSize: 17, fontWeight: FontWeight.w700))),
          const SizedBox(height: 6),
          Expanded(
            child: list.isEmpty
                ? Text('На сегодня пусто. Правый щелчок — новая задача.', style: _hand.copyWith(fontSize: 13))
                : ListView(children: [
                    for (final t in list)
                      InkWell(
                        onTap: () => m.toggleTask(t['id'] as String),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Container(
                              width: 14,
                              height: 14,
                              margin: const EdgeInsets.only(top: 4, right: 8),
                              decoration: BoxDecoration(border: Border.all(color: _paperInk.withValues(alpha: 0.7), width: 1.5), borderRadius: BorderRadius.circular(2)),
                              child: t['done'] == true ? const Icon(Icons.check, size: 12, color: _paperInk) : null,
                            ),
                            Expanded(
                              child: Text(
                                '${t['time'] != null ? '${t['time']} ' : ''}${t['text']}',
                                style: _hand.copyWith(
                                  fontSize: 14,
                                  decoration: t['done'] == true ? TextDecoration.lineThrough : null,
                                  color: _paperInk.withValues(alpha: t['done'] == true ? 0.5 : 1),
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                  ]),
          ),
          if (pinned != null) ...[
            Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 6), color: _paperLine),
            InkWell(
              onTap: () => sc.actions.openNotes(context, pinned['id'] as String),
              child: Text(short(noteBody(pinned).isEmpty ? noteTitle(pinned) : noteBody(pinned).replaceAll('\n', ' '), 120),
                  style: _hand.copyWith(fontSize: 12.5), maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
          ],
        ]),
      ),
    );
  }
}

// ===================== 10. прямо на обоях =====================

const _shadow = [Shadow(blurRadius: 12, color: Color(0x8C000000)), Shadow(blurRadius: 2, offset: Offset(0, 1), color: Color(0x99000000))];

/// Без фона: крупные часы, дата и три ближайших дела белым текстом с тенью.
/// Щелчки проходят на рабочий стол; с зажатым Ctrl — в панель (отметить дело, правый щелчок — меню).
class WallpaperView extends StatelessWidget {
  const WallpaperView({super.key, this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final now = m.clockNow();
    final open = [for (final t in m.tasksFor(m.today)) if (t['done'] != true) t];
    final top = open.take(3).toList();
    final meet = m.meetingsOn(m.today).where((mt) => (hmMinutes(mt.start) ?? -1) > now.hour * 60 + now.minute).firstOrNull;
    const white = TextStyle(color: Colors.white, shadows: _shadow);
    return _ModeFrame(
      desk: desk,
      child: Container(
        color: Colors.transparent,
        padding: const EdgeInsets.fromLTRB(16, 8, 20, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          _Drag(
            desk: desk,
            child: FittedBox(
              child: Text('${two(now.hour)}:${two(now.minute)}', style: white.copyWith(fontSize: 88, fontWeight: FontWeight.w200, height: 1, letterSpacing: -3)),
            ),
          ),
          Text(_dayTitle(now).toLowerCase(), style: white.copyWith(fontSize: 17, fontWeight: FontWeight.w500)),
          const SizedBox(height: 18),
          for (final t in top)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                onTap: () => m.toggleTask(t['id'] as String),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Flexible(
                    child: Text.rich(
                      TextSpan(children: [
                        if (t['time'] != null) TextSpan(text: '${t['time']}  ', style: const TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(text: t['text'] as String),
                      ]),
                      style: white.copyWith(fontSize: 16),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(width: 15, height: 15, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2))),
                ]),
              ),
            ),
          if (open.isEmpty) Text('На сегодня всё сделано', style: white.copyWith(fontSize: 16)),
          if (open.length > 3 || meet != null)
            Text(
              [
                if (open.length > 3) 'и ещё ${open.length - 3}',
                if (meet != null) 'встреча в ${meet.start}',
              ].join(' · '),
              style: white.copyWith(fontSize: 13, color: Colors.white.withValues(alpha: 0.8)),
            ),
        ]),
      ),
    );
  }
}
