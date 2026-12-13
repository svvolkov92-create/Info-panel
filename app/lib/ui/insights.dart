import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/core.dart';
import '../core/model.dart';
import '../core/notes.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';
import 'windows.dart' show Frame;

// ===================== долгожители =====================

/// Задачи, которые переносили 3 раза и больше: решить — сделать сегодня, отложить или удалить.
class LongLiversWindow extends StatelessWidget {
  const LongLiversWindow({super.key});

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final list = m.longLivers();
    return Frame(
      title: 'Долгожители',
      maxWidth: 640,
      height: 560,
      actions: [Btn('Готово', () => Navigator.pop(context), bold: true)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          list.isEmpty
              ? 'Нет задач, которые переносились 3 раза и больше.'
              : 'Эти задачи переносили 3 раза и больше. Вместо очередного переноса решите: сделать сегодня, отложить в «Когда-нибудь» или удалить.',
          style: T.small.copyWith(color: list.isEmpty ? C.ok : C.muted),
        ),
        const SizedBox(height: 8),
        for (final t in list) _LongLiverRow(t: t),
      ]),
    );
  }
}

class _LongLiverRow extends StatelessWidget {
  const _LongLiverRow({required this.t});
  final Json t;

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final id = t['id'] as String;
    final n = m.movedCount(t);
    final age = m.ageDays(t);
    final est = t['est'] is num ? (t['est'] as num).round() : null;
    final color = n >= 6 ? C.danger : (n >= 4 ? C.warn : C.muted);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(6)),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 4, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 180, maxWidth: 260),
          child: InkWell(
            onTap: () => sc.actions.openCard(context, id),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t['text'] as String, style: T.norm),
              Text(
                [
                  if (age != null) 'живёт ${pluralDays(age)}',
                  if (est != null) 'на это нужно ${fmtEst(est)}',
                ].join(' · '),
                style: T.tiny,
              ),
            ]),
          ),
        ),
        Tooltip(
          message: 'Переносов: $n (руками ${((t['moves'] as num?) ?? 0).toInt()}, сама с прошлых дней ${((t['carries'] as num?) ?? 0).toInt()})',
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < math.min(n, 10); i++)
              Container(width: 7, height: 16, margin: const EdgeInsets.only(right: 2), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 4),
            Text('$n', style: T.small.copyWith(color: color, fontWeight: FontWeight.w700)),
          ]),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Btn('Сегодня', () => m.moveTaskDate(id, m.today), color: C.ok),
          Btn('Когда-нибудь', () => m.setList(id, 'someday'), color: C.muted),
          Btn('Удалить', () => m.deleteTask(id), color: C.danger),
        ]),
      ]),
    );
  }
}

// ===================== год выполненного =====================

class YearWindow extends StatefulWidget {
  const YearWindow({super.key});
  @override
  State<YearWindow> createState() => _YearWindowState();
}

class _YearWindowState extends State<YearWindow> {
  int? year;

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final y = year ??= m.today.year;
    final (byDay, err) = m.doneByDay();
    final first = DateTime(y);
    final last = DateTime(y, 12, 31);
    final gridStart = addDays(first, -wd(first));
    final weeks = daysBetween(gridStart, last) ~/ 7 + 1;
    int count(DateTime d) => byDay[iso(d)] ?? 0;
    var total = 0;
    final perMonth = List.filled(12, 0);
    final perWd = List.filled(7, 0), wdDays = List.filled(7, 0);
    for (var d = first; !d.isAfter(last) && !d.isAfter(m.today); d = addDays(d, 1)) {
      total += count(d);
      perMonth[d.month - 1] += count(d);
      perWd[wd(d)] += count(d);
      wdDays[wd(d)]++;
    }
    final (curStreak, bestStreak) = m.streaks(byDay, y);
    final avg = [for (var i = 0; i < 7; i++) wdDays[i] == 0 ? 0.0 : perWd[i] / wdDays[i]];
    final busyWd = total == 0 ? -1 : avg.indexOf(avg.reduce(math.max));
    final bestMonth = total == 0 ? -1 : perMonth.indexOf(perMonth.reduce(math.max));
    final pom = m.data['pomodoros'] as Json;
    final pomos = [for (final e in pom.entries) if (e.key.startsWith('$y-')) (e.value as num).toInt()].fold<int>(0, (a, b) => a + b);
    final maxDay = math.max(1, byDay.entries.where((e) => e.key.startsWith('$y-')).fold<int>(0, (a, e) => math.max(a, e.value)));
    Color shade(int n) => n == 0 ? C.card : Color.lerp(mix(C.card, C.ok, 0.25), C.ok, math.min(1.0, (n - 1) / math.max(1, maxDay - 1)))!;

    Widget stat(String label, String value, String sub) => SizedBox(
          width: 170,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: T.tiny),
            Text(value, style: T.title.copyWith(fontSize: 20)),
            Text(sub, style: T.tiny),
          ]),
        );

    return Frame(
      title: 'Год выполненного',
      maxWidth: 980,
      top: Row(children: [
        IconBtn(Icons.chevron_left, 'Предыдущий год', () => setState(() => year = y - 1)),
        Text('$y', style: T.title),
        IconBtn(Icons.chevron_right, 'Следующий год', y >= m.today.year ? null : () => setState(() => year = y + 1)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${plural(total, 'задача закрыта', 'задачи закрыто', 'задач закрыто')}'
            '${y == m.today.year ? ' · серия сейчас ${pluralDays(curStreak)}' : ''} · лучшая ${pluralDays(bestStreak)}',
            style: T.small.copyWith(color: C.muted),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, c) {
          const label = 20.0, gap = 3.0;
          final cell = ((c.maxWidth - label) / weeks - gap).clamp(6.0, 16.0);
          final grid = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: label,
              child: Column(children: [
                SizedBox(height: 14 + gap),
                for (var r = 0; r < 7; r++)
                  SizedBox(height: cell + gap, child: Text(r.isEven ? wdShort[r].toLowerCase() : '', style: T.tiny.copyWith(fontSize: 9))),
              ]),
            ),
            for (var w = 0; w < weeks; w++)
              Column(children: [
                SizedBox(
                  width: cell + gap,
                  height: 14 + gap,
                  child: Builder(builder: (_) {
                    // подпись месяца над первой неделей, в которой он начинается
                    final d = addDays(gridStart, w * 7);
                    final starts = [for (var i = 0; i < 7; i++) addDays(d, i)].where((x) => x.year == y && x.day == 1);
                    return starts.isEmpty
                        ? const SizedBox.shrink()
                        : OverflowBox(
                            alignment: Alignment.centerLeft,
                            maxWidth: 40,
                            child: Text(monthsNom[starts.first.month - 1].substring(0, 3).toLowerCase(), style: T.tiny.copyWith(fontSize: 10)),
                          );
                  }),
                ),
                for (var r = 0; r < 7; r++)
                  Builder(builder: (_) {
                    final d = addDays(gridStart, w * 7 + r);
                    final inYear = d.year == y && !d.isAfter(m.today);
                    return Padding(
                      padding: const EdgeInsets.only(right: gap, bottom: gap),
                      child: !inYear
                          ? SizedBox(width: cell, height: cell)
                          : Tooltip(
                              message: '${d.day} ${monthsGen[d.month - 1]}: ${plural(count(d), 'задача', 'задачи', 'задач')}',
                              child: Container(
                                width: cell,
                                height: cell,
                                decoration: BoxDecoration(
                                  color: shade(count(d)),
                                  borderRadius: BorderRadius.circular(2),
                                  border: d == m.today ? Border.all(color: C.fg) : null,
                                ),
                              ),
                            ),
                    );
                  }),
              ]),
          ]);
          return SingleChildScrollView(scrollDirection: Axis.horizontal, child: grid);
        }),
        const SizedBox(height: 14),
        Wrap(spacing: 16, runSpacing: 10, children: [
          stat('Самый плотный день', busyWd < 0 ? '—' : weekdays[busyWd].toLowerCase(),
              busyWd < 0 ? 'пока нечего считать' : '${avg[busyWd].toStringAsFixed(1).replaceAll('.', ',')} задачи в среднем'),
          stat('Лучший месяц', bestMonth < 0 ? '—' : monthsNom[bestMonth].toLowerCase(),
              bestMonth < 0 ? '' : plural(perMonth[bestMonth], 'задача', 'задачи', 'задач')),
          stat('Помидоров за год', '$pomos', pomos == 0 ? '' : '≈ ${fmtEst(pomos * m.pomoMinutes('work'))} фокуса'),
        ]),
        if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err, style: T.small.copyWith(color: C.warn))),
      ]),
    );
  }
}

// ===================== итог дня =====================

/// Вечерний разворот: слева сделанное и встречи, справа заметки дня и что переносится на завтра.
class EveningWindow extends StatelessWidget {
  const EveningWindow({super.key});

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final day = m.today;
    final t0 = iso(day);
    final all = m.tasksFor(day);
    final done = [for (final t in all) if (t['done'] == true) t];
    final open = [for (final t in all) if (t['done'] != true) t];
    final pomos = (((m.data['pomodoros'] as Json)[t0] as num?) ?? 0).toInt();
    final focus = [for (final x in m.data['pomo_log'] as List) if ('${(x as Json)['date']}' == t0) x]
        .fold<int>(0, (a, x) => a + ((x['min'] as num?) ?? 25).toInt());
    final notes = [for (final n in m.notes()) if ('${n['updated'] ?? ''}'.startsWith(t0)) n];
    final meetings = m.meetingsOn(day);
    final long = m.longLivers().length;

    String? doneAt(Json t) {
      final log = (t['log'] as List?) ?? const [];
      for (final e in log.reversed) {
        if (e is List && e.length > 1 && e[1] == 'выполнена' && '${e[0]}'.startsWith(t0)) return '${e[0]}'.substring(11);
      }
      return null;
    }

    done.sort((a, b) => (doneAt(a) ?? '99').compareTo(doneAt(b) ?? '99'));

    final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(weekdays[wd(day)].toLowerCase(), style: T.small.copyWith(color: C.muted)),
      Text('${day.day} ${monthsGen[day.month - 1]}', style: T.title.copyWith(fontSize: 26)),
      const SizedBox(height: 2),
      Text(
        [
          'сделано ${done.length} из ${all.length}',
          if (pomos > 0) plural(pomos, 'помидор', 'помидора', 'помидоров'),
          if (focus > 0) '${fmtEst(focus)} фокуса',
        ].join(' · '),
        style: T.small.copyWith(color: C.muted),
      ),
      const SizedBox(height: 10),
      if (done.isEmpty) Text('Сегодня ничего не закрыто.', style: T.small.copyWith(color: C.faint)),
      for (final t in done)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('✓ ', style: T.norm.copyWith(color: C.ok)),
            Expanded(child: Text(t['text'] as String, style: T.norm)),
            if (doneAt(t) case final at?) Text(at, style: T.tiny),
          ]),
        ),
      if (meetings.isNotEmpty) ...[
        const SectionLabel('Встречи'),
        for (final mt in meetings)
          Text('${mt.start == null ? 'весь день' : '${mt.start}${mt.end != null ? '–${mt.end}' : ''}'}  ${mt.title}', style: T.small.copyWith(color: C.rest)),
      ],
    ]);

    final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Заметки дня'),
      if (notes.isEmpty) Text('Сегодня заметок не было.', style: T.small.copyWith(color: C.faint)),
      for (final n in notes.take(4))
        InkWell(
          onTap: () {
            final nav = Navigator.of(context);
            nav.pop();
            sc.actions.openNotes(nav.context, n['id'] as String);
          },
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(noteTitle(n), style: T.small.copyWith(fontWeight: FontWeight.w600)),
              Text(short(noteBody(n).replaceAll('\n', ' '), 160), style: T.small.copyWith(color: C.muted)),
            ]),
          ),
        ),
      const SectionLabel('Не сделано'),
      if (open.isEmpty) Text('Всё закрыто — можно выключать.', style: T.small.copyWith(color: C.ok)),
      for (final t in open)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(t['text'] as String, style: T.small)),
            if (m.movedCount(t) >= 2) Text('переносилась ${plural(m.movedCount(t), 'раз', 'раза', 'раз')}', style: T.tiny.copyWith(color: C.warn)),
          ]),
        ),
      if (open.isNotEmpty || long > 0) const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 6, children: [
        if (open.isNotEmpty)
          Btn('Всё на завтра', () {
            m.batch(() {
              for (final t in open) {
                m.moveTaskDate(t['id'] as String, addDays(day, 1));
              }
            });
            m.showUndo('На завтра: ${plural(open.length, 'задача', 'задачи', 'задач')}');
          }, bold: true),
        if (open.isNotEmpty)
          Btn('Разобрать по одной', () {
            final nav = Navigator.of(context);
            nav.pop();
            m.selectDay(day);
            sc.actions.openUnload(nav.context);
          }, color: C.muted),
        if (long > 0)
          Btn('Долгожители ($long)', () {
            final nav = Navigator.of(context);
            nav.pop();
            sc.actions.openLongLivers(nav.context);
          }, color: C.warn),
      ]),
    ]);

    return Frame(
      title: 'Итог дня',
      maxWidth: 760,
      actions: [Btn('Закрыть', () => Navigator.pop(context), bold: true)],
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 560
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 12), right])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: left),
                Container(width: 1, height: 260, margin: const EdgeInsets.symmetric(horizontal: 16), color: C.faint.withValues(alpha: 0.4)),
                Expanded(child: right),
              ]),
      ),
    );
  }
}
