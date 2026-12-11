import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/core.dart';
import '../core/model.dart';
import 'scope.dart';
import 'task_menu.dart';
import 'tasks_block.dart';
import 'theme.dart';

/// Отрезок дня на шкале: задача со временем или встреча.
class _Slot {
  _Slot(this.start, this.end, this.title, {this.task, this.done = false});
  final int start; // минуты от полуночи
  final int end;
  final String title;
  final Json? task; // null — встреча из календаря
  final bool done;
  int col = 0;
  int cols = 1;
  bool clash = false;
}

int? _minutes(String? hm) {
  final mt = hm == null ? null : RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hm);
  return mt == null ? null : int.parse(mt[1]!) * 60 + int.parse(mt[2]!);
}

/// Раскладка отрезков: пересекающиеся встают рядом и помечаются как накладки.
List<_Slot> layoutSlots(List<_Slot> slots) {
  slots.sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : b.end.compareTo(a.end));
  var group = <_Slot>[];
  var groupEnd = -1;
  void close() {
    final n = group.fold<int>(0, (c, s) => math.max(c, s.col + 1));
    for (final s in group) {
      s.cols = n;
    }
    group = [];
  }

  for (final s in slots) {
    if (s.start >= groupEnd) {
      close();
      groupEnd = -1;
    }
    final used = {for (final g in group) if (g.end > s.start) g.col};
    var c = 0;
    while (used.contains(c)) {
      c++;
    }
    s.col = c;
    for (final g in group) {
      if (g.end > s.start && !g.done && !s.done) {
        g.clash = true;
        s.clash = true;
      }
    }
    group.add(s);
    groupEnd = math.max(groupEnd, s.end);
  }
  close();
  return slots;
}

/// День по часам: задачи со временем и встречи на шкале, задачи без времени — сверху,
/// их можно перетащить на нужный час. Накладки обведены.
class DayTimeline extends StatelessWidget {
  const DayTimeline({super.key});

  static const hourHeight = 40.0;
  static const labelWidth = 38.0;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final d = m.selected;
    final tasks = m.viewTasks(d);
    final slots = <_Slot>[];
    final loose = <Json>[];
    for (final t in tasks) {
      final s = _minutes(t['time'] as String?);
      if (s == null) {
        if (t['done'] != true) loose.add(t);
        continue;
      }
      final len = t['est'] is num ? math.max(15, (t['est'] as num).round()) : 30;
      slots.add(_Slot(s, math.min(s + len, 24 * 60), t['text'] as String, task: t, done: t['done'] == true));
    }
    for (final mt in m.meetingsOn(d)) {
      final s = _minutes(mt.start);
      if (s == null) continue;
      final e = _minutes(mt.end) ?? s + 30;
      slots.add(_Slot(s, math.max(e, s + 15), mt.title));
    }
    layoutSlots(slots);
    final first = slots.isEmpty ? 8 : math.min(8, slots.map((s) => s.start ~/ 60).reduce(math.min));
    final last = slots.isEmpty ? 20 : math.max(20, slots.map((s) => (s.end + 59) ~/ 60).reduce(math.max));
    final now = m.clockNow();
    final nowMin = d == m.today ? now.hour * 60 + now.minute : null;
    double y(int minutes) => (minutes - first * 60) / 60 * hourHeight;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (loose.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Без времени — перетащите на час:', style: T.tiny),
            for (final t in loose)
              Draggable<DragTask>(
                data: DragTask(t['id'] as String),
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: DragChip(text: t['text'] as String),
                child: TaskMenu(
                  id: t['id'] as String,
                  child: InkWell(
                    onTap: () => sc.actions.openCard(context, t['id'] as String),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(4), border: Border.all(color: C.faint)),
                      child: Text(short(t['text'] as String, 28), style: T.tiny.copyWith(color: C.fg)),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      LayoutBuilder(builder: (context, c) {
        final area = c.maxWidth - labelWidth - 4;
        return SizedBox(
          height: (last - first) * hourHeight,
          child: Stack(children: [
            // часы: подписи и цели для перетаскивания — по получасу
            for (var h = first; h < last; h++)
              for (final half in const [0, 30])
                Positioned(
                  top: y(h * 60 + half),
                  left: 0,
                  right: 0,
                  height: hourHeight / 2,
                  child: DragTarget<DragTask>(
                    onWillAcceptWithDetails: (_) => !d.isBefore(m.today),
                    onAcceptWithDetails: (dd) => m.placeAt(dd.data.id, d, '${two(h)}:${two(half)}'),
                    builder: (_, cand, __) => Container(
                      decoration: BoxDecoration(
                        color: cand.isNotEmpty ? C.accent.withValues(alpha: 0.25) : null,
                        border: half == 0 ? Border(top: BorderSide(color: C.faint.withValues(alpha: 0.5), width: 0.5)) : null,
                      ),
                      alignment: Alignment.topLeft,
                      child: half == 0
                          ? SizedBox(width: labelWidth, child: Text('${two(h)}:00', style: T.tiny.copyWith(color: C.faint)))
                          : null,
                    ),
                  ),
                ),
            for (final s in slots)
              Positioned(
                top: y(s.start) + 1,
                height: math.max(y(s.end) - y(s.start) - 2, 16),
                left: labelWidth + area * s.col / s.cols,
                width: area / s.cols - 2,
                child: _SlotView(slot: s),
              ),
            if (nowMin != null && nowMin >= first * 60 && nowMin <= last * 60)
              Positioned(
                top: y(nowMin),
                left: labelWidth - 4,
                right: 0,
                child: IgnorePointer(child: Container(height: 1.5, color: C.danger)),
              ),
          ]),
        );
      }),
    ]);
  }
}

class _SlotView extends StatelessWidget {
  const _SlotView({required this.slot});
  final _Slot slot;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final t = slot.task;
    final meeting = t == null;
    final color = meeting ? C.rest : (prioColor[t['priority']] ?? C.accent);
    final label = '${two(slot.start ~/ 60)}:${two(slot.start % 60)} ${slot.title}';
    final box = Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: slot.done ? C.card.withValues(alpha: 0.5) : mix(C.card, color, 0.22),
        borderRadius: BorderRadius.circular(4),
        border: slot.clash ? Border.all(color: C.warn, width: 1.5) : Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          color: slot.done ? C.muted : C.fg,
          decoration: slot.done ? TextDecoration.lineThrough : null,
        ),
      ),
    );
    final tip = slot.clash ? '$label\nНакладка по времени' : (meeting ? '$label\nВстреча из календаря' : label);
    if (meeting) return Tooltip(message: tip, child: box);
    final id = t['id'] as String;
    return Tooltip(
      message: tip,
      child: TaskMenu(
        id: id,
        child: Draggable<DragTask>(
          data: DragTask(id),
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: DragChip(text: t['text'] as String),
          child: InkWell(onTap: () => sc.actions.openCard(context, id), child: box),
        ),
      ),
    );
  }
}
