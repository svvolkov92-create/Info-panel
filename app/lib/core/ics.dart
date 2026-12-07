import 'core.dart';

/// Встреча из чужого календаря (по ссылке ICS): только для показа.
class Meeting {
  const Meeting(this.date, this.title, {this.start, this.end, this.cal = 0});
  final String date; // ISO-день
  final String title;
  final String? start; // «09:30», null — на весь день
  final String? end;
  final int cal; // номер календаря в настройках

  Map<String, dynamic> toJson() => {'d': date, 't': title, if (start != null) 's': start, if (end != null) 'e': end, 'c': cal};

  static Meeting? fromJson(Object? x) {
    if (x is! Map || x['d'] is! String || x['t'] is! String) return null;
    return Meeting(x['d'] as String, x['t'] as String, start: x['s'] as String?, end: x['e'] as String?, cal: (x['c'] as num?)?.toInt() ?? 0);
  }
}

String _2(int n) => n.toString().padLeft(2, '0');

/// Разбор значения даты ICS: «20261201», «20261201T093000», «20261201T013000Z».
/// Время с Z переводится в местное; с TZID считается местным (часовые пояса не пересчитываем).
DateTime? icsDate(String v) {
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$').firstMatch(v.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (m[4] == null) return DateTime(y, mo, d);
  final h = int.parse(m[4]!), mi = int.parse(m[5]!), s = int.parse(m[6] ?? '0');
  return m[7] != null ? DateTime.utc(y, mo, d, h, mi, s).toLocal() : DateTime(y, mo, d, h, mi, s);
}

class _Event {
  String uid = '', title = '', status = '';
  DateTime? start, end;
  bool allDay = false;
  String? rrule;
  final exdates = <String>{}; // ISO-дни, исключённые из повтора
  String? recurrenceId; // ISO-день заменяемого повтора
}

/// Встречи из текста ICS в окне дат [from, to]. Повторы: FREQ DAILY/WEEKLY/MONTHLY/YEARLY,
/// INTERVAL, COUNT, UNTIL, BYDAY (для недель); EXDATE и изменённые экземпляры (RECURRENCE-ID).
List<Meeting> parseIcs(String text, DateTime from, DateTime to, {int cal = 0}) {
  // строки, начинающиеся с пробела или табуляции, продолжают предыдущую
  final lines = <String>[];
  for (final raw in text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
    if ((raw.startsWith(' ') || raw.startsWith('\t')) && lines.isNotEmpty) {
      lines[lines.length - 1] += raw.substring(1);
    } else {
      lines.add(raw);
    }
  }
  final events = <_Event>[];
  _Event? cur;
  var depth = 0; // вложенные блоки (VALARM) внутри события
  for (final line in lines) {
    if (line == 'BEGIN:VEVENT') {
      cur = _Event();
      depth = 0;
      continue;
    }
    if (cur == null) continue;
    if (line.startsWith('BEGIN:')) depth++;
    if (line.startsWith('END:') && line != 'END:VEVENT') depth--;
    if (line == 'END:VEVENT') {
      if (cur.start != null) events.add(cur);
      cur = null;
      continue;
    }
    if (depth > 0) continue;
    final colon = line.indexOf(':');
    if (colon < 0) continue;
    final head = line.substring(0, colon);
    final value = line.substring(colon + 1);
    final name = head.split(';').first.toUpperCase();
    final isDate = head.toUpperCase().contains('VALUE=DATE') && !head.toUpperCase().contains('VALUE=DATE-TIME');
    switch (name) {
      case 'UID':
        cur.uid = value;
      case 'SUMMARY':
        cur.title = value.replaceAll(r'\,', ',').replaceAll(r'\;', ';').replaceAll(r'\n', ' ').replaceAll(r'\N', ' ').trim();
      case 'STATUS':
        cur.status = value.toUpperCase();
      case 'DTSTART':
        cur.start = icsDate(value);
        cur.allDay = isDate || value.trim().length == 8;
      case 'DTEND':
        cur.end = icsDate(value);
      case 'RRULE':
        cur.rrule = value;
      case 'EXDATE':
        for (final v in value.split(',')) {
          final d = icsDate(v);
          if (d != null) cur.exdates.add(iso(d));
        }
      case 'RECURRENCE-ID':
        final d = icsDate(value);
        if (d != null) cur.recurrenceId = iso(d);
    }
  }

  // изменённые экземпляры повторов: дату исходного повтора пропускаем
  final moved = <String, Set<String>>{};
  for (final e in events) {
    if (e.recurrenceId != null) (moved[e.uid] ??= {}).add(e.recurrenceId!);
  }

  final out = <Meeting>[];
  final f = dayOnly(from), t = dayOnly(to);
  void add(_Event e, DateTime day) {
    final d = dayOnly(day);
    if (d.isBefore(f) || d.isAfter(t)) return;
    final s = e.start!;
    final dur = e.end?.difference(s);
    final endAt = dur == null ? null : DateTime(d.year, d.month, d.day, s.hour, s.minute).add(dur);
    out.add(Meeting(iso(d), e.title.isEmpty ? 'Без названия' : e.title,
        start: e.allDay ? null : '${_2(s.hour)}:${_2(s.minute)}',
        end: e.allDay || endAt == null ? null : '${_2(endAt.hour)}:${_2(endAt.minute)}',
        cal: cal));
  }

  for (final e in events) {
    if (e.status == 'CANCELLED') continue;
    final s = e.start!;
    if (e.rrule == null || e.recurrenceId != null) {
      add(e, s);
      // многодневное событие на весь день — на каждый его день
      if (e.allDay && e.end != null) {
        for (var d = addDays(dayOnly(s), 1); d.isBefore(dayOnly(e.end!)); d = addDays(d, 1)) {
          add(e, d);
        }
      }
      continue;
    }
    final p = <String, String>{
      for (final kv in e.rrule!.split(';'))
        if (kv.contains('=')) kv.split('=')[0].toUpperCase(): kv.split('=')[1],
    };
    final freq = p['FREQ'] ?? '';
    final interval = int.tryParse(p['INTERVAL'] ?? '') ?? 1;
    final count = int.tryParse(p['COUNT'] ?? '');
    final until = p['UNTIL'] == null ? null : icsDate(p['UNTIL']!);
    const byDayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    final byDay = [
      for (final c in (p['BYDAY'] ?? '').split(','))
        if (byDayCodes.contains(c.replaceAll(RegExp(r'[^A-Z]'), ''))) byDayCodes.indexOf(c.replaceAll(RegExp(r'[^A-Z]'), '')),
    ];
    final skip = {...e.exdates, ...?moved[e.uid]};
    var n = 0;
    final first = dayOnly(s);
    // идём по дням от начала серии; серия до 5 лет назад/вперёд — с запасом, но конечно
    for (var d = first; !d.isAfter(t) && daysBetween(first, d) < 3660; d = addDays(d, 1)) {
      if (until != null && d.isAfter(dayOnly(until))) break;
      var hit = false;
      switch (freq) {
        case 'DAILY':
          hit = daysBetween(first, d) % interval == 0;
        case 'WEEKLY':
          final days = byDay.isEmpty ? [wd(first)] : byDay;
          final weeks = daysBetween(addDays(first, -wd(first)), addDays(d, -wd(d))) ~/ 7;
          hit = days.contains(wd(d)) && weeks % interval == 0;
        case 'MONTHLY':
          final months = (d.year - first.year) * 12 + d.month - first.month;
          hit = d.day == first.day && months % interval == 0;
        case 'YEARLY':
          hit = d.month == first.month && d.day == first.day && (d.year - first.year) % interval == 0;
      }
      if (!hit) continue;
      n++;
      if (count != null && n > count) break;
      if (skip.contains(iso(d))) continue;
      add(e, d);
    }
  }
  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : (a.start ?? '').compareTo(b.start ?? '');
  });
  return out;
}
