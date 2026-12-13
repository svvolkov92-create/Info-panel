import 'dart:convert';
import 'dart:io';

import 'package:desktop_panel/core/core.dart';
import 'package:desktop_panel/core/ics.dart';
import 'package:desktop_panel/core/merge.dart';
import 'package:desktop_panel/core/model.dart';
import 'package:desktop_panel/core/notes.dart';
import 'package:desktop_panel/core/storage.dart';
import 'package:flutter_test/flutter_test.dart';

final today = DateTime(2026, 11, 23); // понедельник

PanelModel makeModel({DateTime? now, Map<String, dynamic>? demo}) {
  final dir = Directory.systemTemp.createTempSync('panel_test');
  final m = PanelModel(storage: Storage(dirPath: dir.path), clock: () => now ?? today.add(const Duration(hours: 9)), network: false);
  m.load(demo: demo ?? {'tasks': []});
  return m;
}

void main() {
  group('даты', () {
    test('parseDate', () {
      expect(parseDate('25.11', today), DateTime(2026, 11, 25));
      expect(parseDate('01.01', today), DateTime(2027, 1, 1));
      expect(parseDate('+3', today), DateTime(2026, 11, 26));
      expect(parseDate('завтра', today), DateTime(2026, 11, 24));
      expect(parseDate('пн', today), DateTime(2026, 11, 30));
      expect(parseDate('пт', today), DateTime(2026, 11, 27));
      expect(parseDate('31.02', today), isNull);
      expect(parseDate('2026-12-05', today), DateTime(2026, 12, 5));
      expect(parseDate('15.03.27', today), DateTime(2027, 3, 15));
    });

    test('dateTitle и futureDateText', () {
      expect(dateTitle(DateTime(2026, 11, 24), today), 'Завтра · вт, 24 ноября');
      expect(futureDateText(DateTime(2026, 11, 25), today), 'послезавтра');
      expect(futureDateText(DateTime(2026, 11, 30), today), 'пн 30.11');
    });

    test('daysBetween через переход времени', () {
      expect(daysBetween(DateTime(2026, 3, 28), DateTime(2026, 3, 30)), 2);
      expect(daysBetween(DateTime(2026, 10, 24), DateTime(2026, 10, 26)), 2);
    });
  });

  group('разбор ввода', () {
    test('время, метки, оценка', () {
      final q = parseQuick('15:00 отчёт #работа ~2ч', today);
      expect(q.time, '15:00');
      expect(q.tags, ['работа']);
      expect(q.est, 120);
      expect(q.text, 'отчёт');
    });

    test('дата в начале, квадрант, приоритет, дедлайн', () {
      final q = parseQuick('! завтра 9.30 договор !!1 до пт', today);
      expect(q.prio, isTrue);
      expect(q.date, DateTime(2026, 11, 24));
      expect(q.time, '09:30');
      expect(q.eis, 'q1');
      expect(q.deadline, DateTime(2026, 11, 27));
      expect(q.text, 'договор');
    });

    test('точка: дата или время', () {
      expect(parseQuick('25.11 врач', today).date, DateTime(2026, 11, 25));
      expect(parseQuick('14.00 врач', today).time, '14:00');
    });

    test('«во вторник» и «в среду»', () {
      expect(parseQuick('во вторник созвон', today).date, DateTime(2026, 11, 24));
      expect(parseQuick('в среду созвон', today).date, DateTime(2026, 11, 25));
    });

    test('оценка без единицы', () {
      expect(parseExtras('x ~2', today).$2.est, 120);
      expect(parseExtras('x ~45', today).$2.est, 45);
      expect(parseExtras('x ~1,5ч', today).$2.est, 90);
    });

    test('вставка списком', () {
      expect(pastedLines('- один\n2) два\n[ ] три\n\n'), ['один', 'два', 'три']);
    });

    test('будущая задача с датой в конце', () {
      final (text, d) = splitTaskDate('Купить билеты 20.12', today);
      expect(text, 'Купить билеты');
      expect(d, DateTime(2026, 12, 20));
    });
  });

  group('повторы', () {
    test('правила', () {
      expect(ruleMatches('weekdays', today), isTrue);
      expect(ruleMatches('w0', today), isTrue);
      expect(ruleMatches('d3', DateTime(2026, 11, 26), today), isTrue);
      expect(ruleMatches('d3', DateTime(2026, 11, 25), today), isFalse);
      expect(ruleMatches('W2:0', DateTime(2026, 12, 7), today), isTrue);
      expect(ruleMatches('W2:0', DateTime(2026, 11, 30), today), isFalse);
      expect(ruleMatches('m31', DateTime(2026, 11, 30)), isTrue);
      expect(ruleMatches('m4:0', today), isTrue); // 4-й понедельник ноября 2026
      expect(ruleMatches('mL0', DateTime(2026, 11, 30)), isTrue);
    });

    test('тексты правил', () {
      expect(ruleText('W2:1'), 'каждые 2 недели во вторник');
      expect(ruleText('m2:4'), 'во вторую пятницу месяца');
      expect(ruleText('mL6'), 'в последнее воскресенье месяца');
    });
  });

  group('выходные', () {
    bool off(DateTime d) => d.weekday >= 6;
    test('в субботу держим пятницу', () {
      expect(holdDates(DateTime(2026, 11, 28), off), [DateTime(2026, 11, 27)]);
      expect(holdDates(DateTime(2026, 11, 29), off), [DateTime(2026, 11, 27), DateTime(2026, 11, 28)]);
      expect(holdDates(today, off), isEmpty);
    });
  });

  group('склонения и форматы', () {
    test('plural и fmtEst', () {
      expect(plural(1, 'задача', 'задачи', 'задач'), '1 задача');
      expect(plural(12, 'задача', 'задачи', 'задач'), '12 задач');
      expect(plural(22, 'задача', 'задачи', 'задач'), '22 задачи');
      expect(fmtEst(90), '1,5 ч');
      expect(fmtEst(120), '2 ч');
      expect(fmtEst(30), '30 мин');
    });

    test('цвет метки как в Python (crc32)', () {
      // zlib.crc32('работа'.encode()) % 8 == 4 в Python
      expect(tagColorIndex('работа', 8), 4);
    });
  });

  group('модель', () {
    test('добавление, выполнение, отмена', () {
      final m = makeModel();
      m.addTask('отчёт ~2ч #работа');
      expect(m.tasksFor(today).length, 1);
      final id = m.tasksFor(today).first['id'] as String;
      m.toggleTask(id);
      expect(m.findTask(id)!['done'], isTrue);
      m.undo();
      expect(m.findTask(id)!['done'], isFalse);
      m.redo();
      expect(m.findTask(id)!['done'], isTrue);
    });

    test('перенос незакрытых на сегодня с пометкой', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'старая', 'date': '2026-11-20', 'done': false},
          {'id': 'b', 'text': 'сделана', 'date': '2026-11-20', 'done': true},
        ],
      });
      expect(m.findTask('a')!['date'], '2026-11-23');
      expect(m.findTask('a')!['from'], '2026-11-20');
      expect(m.findTask('b')!['date'], '2026-11-20');
      expect(carriedNote(m.findTask('a')!, today), 'не закрыта с 20 ноября, 3 дня');
      // в прошедших днях перенесённая задача видна как «не успелось»
      expect(m.carriedThrough(DateTime(2026, 11, 20)).map((t) => t['id']), ['a']);
      expect(m.carriedThrough(DateTime(2026, 11, 22)).map((t) => t['id']), ['a']);
      expect(m.carriedThrough(DateTime(2026, 11, 19)), isEmpty);
      expect(m.carriedThrough(today), isEmpty);
    });

    test('в субботу задачи пятницы не переносятся, но видны сегодня', () {
      final sat = DateTime(2026, 11, 28, 10);
      final m = makeModel(now: sat, demo: {
        'tasks': [
          {'id': 'a', 'text': 'пятничная', 'date': '2026-11-27', 'done': false},
          {'id': 'b', 'text': 'четверговая', 'date': '2026-11-26', 'done': false},
        ],
        'settings': {'prod_cal': false},
      });
      expect(m.findTask('a')!['date'], '2026-11-27');
      expect(m.findTask('b')!['date'], '2026-11-27');
      expect(m.tasksFor(DateTime(2026, 11, 28)).map((t) => t['id']), containsAll(['a', 'b']));
    });

    test('повторяющаяся задача создаётся раз в день', () {
      final m = makeModel(demo: {
        'tasks': [],
        'recurring': [
          {'id': 'r', 'text': 'планёрка', 'rule': 'weekdays', 'last': '2026-11-20', 'start': '2026-11-02'},
        ],
      });
      expect(m.tasksFor(today).where((t) => t['rec'] == 'r').length, 1);
      m.generateRecurring();
      expect(m.tasksFor(today).where((t) => t['rec'] == 'r').length, 1);
    });

    test('авто-срочность при близком дедлайне', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'x', 'date': '2026-11-23', 'done': false, 'eis': 'q2', 'deadline': '2026-11-25'},
        ],
      });
      expect(m.findTask('a')!['eis'], 'q1');
    });

    test('правка одной строкой', () {
      final m = makeModel();
      m.addTask('черновик');
      final id = m.tasksFor(today).first['id'] as String;
      m.editTask(id, '! 14:00 договор ~30м #юр до пт');
      final t = m.findTask(id)!;
      expect(t['text'], 'договор');
      expect(t['priority'], 'high');
      expect(t['time'], '14:00');
      expect(t['est'], 30);
      expect(t['tags'], ['юр']);
      expect(t['deadline'], '2026-11-27');
      expect(taskEditLine(t, today), '! 14:00 договор ~30м #юр до 27.11');
    });

    test('сохранение и чтение файла', () {
      final dir = Directory.systemTemp.createTempSync('panel_io');
      final st = Storage(dirPath: dir.path);
      final m = PanelModel(storage: st, clock: () => today, network: false)..load();
      m.addTask('сохранить');
      m.flushSave();
      final m2 = PanelModel(storage: Storage(dirPath: dir.path), clock: () => today, network: false)..load();
      expect(m2.tasks.length, 1);
      // испорченный файл уходит в сторону, данные берутся из копии
      m.addTask('ещё');
      m.flushSave();
      File('${dir.path}/data.json').writeAsStringSync('{oops');
      final st3 = Storage(dirPath: dir.path);
      final m3 = PanelModel(storage: st3, clock: () => today, network: false)..load();
      expect(st3.corrupt, isNotNull);
      expect(m3.tasks.length, 1);
    });

    test('цели недели и прогресс', () {
      final m = makeModel();
      m.addGoal('рассылка');
      final g = m.weekGoals().first;
      m.addTask('письмо');
      final id = m.tasksFor(today).first['id'] as String;
      m.setField(id, 'goal', g['id']);
      m.toggleTask(id);
      expect(m.goalProgress(g['id'] as String), (1, 1));
    });

    test('шаблон дня', () {
      final m = makeModel();
      m.addTask('a ~1ч');
      m.addTemplate('день', m.dayTemplateItems());
      m.selectDay(addDays(today, 2));
      m.applyTemplate(m.templates.first['id'] as String);
      expect(m.tasksFor(addDays(today, 2)).first['est'], 60);
    });

    test('напоминание за 10 минут', () async {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'созвон', 'date': '2026-11-23', 'done': false, 'time': '10:00'},
        ],
      });
      final got = <Notice>[];
      final sub = m.notices.listen(got.add);
      m.checkReminders(DateTime(2026, 11, 23, 9, 51));
      await Future<void>.delayed(Duration.zero);
      expect(got.length, 1);
      expect(got.first.title, startsWith('Через 9 минут'));
      m.checkReminders(DateTime(2026, 11, 23, 9, 55));
      await Future<void>.delayed(Duration.zero);
      expect(got.length, 1);
      await sub.cancel();
    });

    test('испорченные события и задачи не ломают загрузку', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'x', 'date': 'вчера', 'done': false, 'deadline': '32.13'},
          'мусор',
        ],
        'events': [
          {'id': 'e1', 'title': 'Отпуск', 'date': '2026-12-01'},
          {'id': 'e2', 'title': 'Сломанное', 'date': '2026-13-45'},
          'мусор',
        ],
      });
      expect(m.tasks.length, 1);
      expect(m.findTask('a')!['date'], '2026-11-23');
      expect(m.findTask('a')!.containsKey('deadline'), isFalse);
      expect(m.events.map((e) => e['id']), ['e1']);
    });

    test('поиск по заметке и метке', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'отчёт', 'date': '2026-11-23', 'done': false, 'note': 'шаблон в папке', 'tags': ['работа']},
          {'id': 'b', 'text': 'хлеб', 'date': '2026-11-23', 'done': false},
        ],
      });
      expect(m.search('шаблон #работа').map((t) => t['id']), ['a']);
    });
  });

  group('GTD', () {
    test('@контекст разбирается в метку', () {
      final q = parseQuick('Позвонить врачу @Телефон #здоровье ~15м', today, allowDate: false);
      expect(q.text, 'Позвонить врачу');
      expect(q.tags, ['здоровье', '@телефон']);
      expect(tagLabel('@телефон'), '@телефон');
      expect(tagLabel('дом'), '#дом');
      expect(parseQuick('почта me@mail.ru', today).tags, isEmpty);
    });

    test('входящие живут без даты и не переносятся', () {
      final m = makeModel();
      final t = m.addInbox('завтра купить лампочку @город');
      expect(t['date'], isNull);
      expect(t['text'], 'завтра купить лампочку');
      expect(m.inboxCount, 1);
      expect(m.tasksFor(today).where((x) => x['id'] == t['id']), isEmpty);
      m.carryOverTasks();
      expect(m.findTask(t['id'] as String)!['date'], isNull);
      expect(m.futureTasks(), isEmpty);
      m.save();
      m.flushSave();
    });

    test('списки, делегирование и возврат в календарь', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'Отчёт', 'date': '2026-11-23', 'done': false},
          {'id': 'b', 'text': 'Без даты', 'done': false, 'list': 'someday'},
          {'id': 'c', 'text': 'Битая', 'date': 'xx', 'done': false},
        ]
      });
      expect(m.findTask('b')!['date'], isNull); // GTD-задачу без даты загрузка не трогает
      expect(m.findTask('c')!['date'], '2026-11-23');
      m.setList('a', 'next');
      expect(m.findTask('a')!['date'], isNull);
      expect(m.gtdList('next').map((t) => t['id']), ['a']);
      m.delegate('a', 'Иван');
      final a = m.findTask('a')!;
      expect([a['list'], a['waiting_for'], a['waiting_since']], ['waiting', 'Иван', '2026-11-23']);
      m.moveTaskDate('a', DateTime(2026, 11, 25));
      expect([a['list'], a['waiting_for'], a['date']], [null, null, '2026-11-25']);
      m.toggleTask('b');
      expect(m.findTask('b')!['date'], '2026-11-23');
      m.setList('b', null);
      expect(m.findTask('b')!['list'], isNull);
    });

    test('проекты и следующий шаг', () {
      final m = makeModel();
      final p = m.addProject('Ремонт кухни');
      expect(m.projectStuck(p), isTrue);
      m.addProjectAction(p, 'Выбрать плитку @город');
      m.addProjectAction(p, 'пт Замер');
      final ts = m.projectTasks(p);
      expect(ts.map((t) => [t['text'], t['list'], t['date']]), [
        ['Выбрать плитку', 'next', null],
        ['Замер', null, '2026-11-27'],
      ]);
      expect(m.projectStuck(p), isFalse);
      m.setProjectStatus(p, 'someday');
      expect(m.projectsBy('someday').length, 1);
      m.deleteProject(p);
      expect(m.projects, isEmpty);
      expect(m.tasks.every((t) => (t as Map)['project'] == null), isTrue);
    });
  });

  group('архив', () {
    test('раз в месяц старые выполненные уходят в archive.json', () {
      final dir = Directory.systemTemp.createTempSync('panel_arch');
      final st = Storage(dirPath: dir.path);
      final m = PanelModel(storage: st, clock: () => today.add(const Duration(hours: 9)), network: false);
      m.load(demo: {
        'tasks': [
          {'id': 'old', 'text': 'Сдать отчёт за сентябрь', 'date': '2026-09-30', 'done': true, 'tags': ['работа']},
          {'id': 'fresh', 'text': 'Свежая', 'date': '2026-11-10', 'done': true},
          {'id': 'open', 'text': 'Старая незакрытая', 'date': '2026-09-01', 'done': false},
        ]
      });
      expect(m.tasks.map((t) => (t as Map)['id']), ['fresh', 'open']);
      expect(st.readArchive().map((t) => (t as Map)['id']), ['old']);
      expect(m.s['archive_month'], '2026-11');
      expect(m.s['archive_count'], 1);

      // в этом месяце второй раз не архивирует, даже если появилось старое
      m.tasks.add({'id': 'old2', 'text': 'Ещё старая', 'date': '2026-09-02', 'done': true});
      m.archiveMonthly();
      expect(m.findTask('old2'), isNotNull);

      expect(m.searchArchive('отчёт #работа').map((t) => t['id']), ['old']);
      m.repeatFromArchive(m.searchArchive('отчёт').single);
      final copy = m.tasks.last as Map;
      expect([copy['text'], copy['date'], copy['done'], copy['tags']], ['Сдать отчёт за сентябрь', '2026-11-23', false, ['работа']]);

      // ручной запуск дописывает, а не перезаписывает
      m.archiveMonthly(force: true);
      expect(st.readArchive().map((t) => (t as Map)['id']), ['old', 'old2']);
      expect(m.searchArchive('ещё').single['id'], 'old2');
      m.flushSave();
    });
  });

  group('заметки', () {
    test('старая заметка переезжает в список', () {
      final m = makeModel(demo: {'tasks': [], 'notes': 'купить хлеб\nhttps://ya.ru'});
      expect(m.allNotes.length, 1);
      expect(noteTitle(m.allNotes.single), 'Заметки');
      expect(m.allNotes.single['pinned'], true);
      expect(makeModel(demo: {'tasks': [], 'notes': ''}).allNotes, isEmpty);
    });

    test('метки, поиск, порядок, корзина', () {
      final m = makeModel();
      final a = m.addNote('# Отпуск\nвзять #паспорт и #Документы');
      final b = m.addNote('Рецепт борща\n#еда');
      expect(noteTitle(m.findNote(a)!), 'Отпуск');
      expect(noteTags('# Отпуск #работа'), ['работа']); // «# Заголовок» — не метка
      expect(m.noteTagCounts(), {'документы': 1, 'еда': 1, 'паспорт': 1});
      expect(m.notes(tag: 'еда').map((n) => n['id']), [b]);
      expect(m.notes(query: 'ПАСПОРТ').map((n) => n['id']), [a]);
      m.togglePinNote(a);
      expect(m.notes().first['id'], a);
      m.trashNote(b);
      expect(m.notes().map((n) => n['id']), [a]);
      expect(m.notes(trash: true).map((n) => n['id']), [b]);
      m.restoreNote(b);
      expect(m.notes().length, 2);
      final empty = m.addNote();
      m.trashNote(empty);
      expect(m.findNote(empty), isNull); // пустая удаляется сразу
    });

    test('чек-лист, задачи из пунктов, ссылки', () {
      final m = makeModel();
      final id = m.addNote('Покупки\n[ ] молоко\n- [x] хлеб\n[ ] яйца\nсм. [[Рецепт]]');
      expect(checkProgress(m.findNote(id)!['text'] as String), (1, 3));
      m.toggleNoteCheck(id, 1);
      expect('${m.findNote(id)!['text']}'.split('\n')[1], '[x] молоко');
      m.toggleNoteCheck(id, 2);
      expect('${m.findNote(id)!['text']}'.split('\n')[2], '- [ ] хлеб');
      final before = m.tasks.length;
      expect(m.noteToTasks(id), 2); // хлеб и яйца
      expect(m.tasks.length, before + 2);
      final r = m.addNote('рецепт\nсвёкла');
      expect(m.noteByTitle('Рецепт')!['id'], r);
      expect(m.backlinks(r).map((n) => n['id']), [id]);
    });
  });

  group('повторы', () {
    test('через N дней после выполнения', () {
      final m = makeModel(demo: {'tasks': [{'id': 'p', 'text': 'Полить цветы', 'date': '2026-11-23', 'done': false}]});
      m.setRepeat('p', 'a5');
      expect(m.repeatLabel(m.findTask('p')!), 'через 5 дней после выполнения');
      m.generateRecurring();
      expect(m.tasks.length, 1); // по календарю не создаётся
      m.toggleTask('p');
      final next = m.tasks.firstWhere((t) => (t as Map)['spawned_by'] == 'p') as Map;
      expect(next['date'], '2026-11-28');
      m.toggleTask('p'); // отметку сняли — следующая пропала
      expect(m.tasks.where((t) => (t as Map)['spawned_by'] == 'p'), isEmpty);
    });

    test('конец серии', () {
      final m = makeModel(demo: {'tasks': [{'id': 'r', 'text': 'Зарядка', 'date': '2026-11-20', 'done': true}]});
      m.setRepeat('r', 'daily');
      m.setRepeatUntil('r', DateTime(2026, 11, 22));
      expect(m.repeatLabel(m.findTask('r')!), 'каждый день, до 22 ноября');
      m.generateRecurring();
      expect(m.tasks.length, 1); // 23-е уже после конца серии
      m.setRepeatUntil('r', null);
      m.generateRecurring();
      expect(m.tasks.length, 2);
      m.setRepeat('r', 'a3');
      m.setRepeatUntil('r', DateTime(2026, 11, 24));
      m.toggleTask(m.tasks.last['id'] as String); // 23+3 = 26-е позже конца
      expect(m.tasks.where((t) => (t as Map)['spawned_by'] != null), isEmpty);
    });
  });

  group('календари ICS', () {
    const ics = 'BEGIN:VCALENDAR\r\n'
        'BEGIN:VEVENT\r\nUID:1\r\nSUMMARY:Планёрка\\, отдел\r\nDTSTART:20261123T093000\r\nDTEND:20261123T100000\r\n'
        'RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=5\r\nEXDATE:20261125T093000\r\n'
        'BEGIN:VALARM\r\nSUMMARY:не это\r\nEND:VALARM\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nUID:1\r\nRECURRENCE-ID:20261130T093000\r\nSUMMARY:Планёрка (перенос)\r\nDTSTART:20261201T110000\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nUID:2\r\nSUMMARY:Отпуск в\r\n  Сочи\r\nDTSTART;VALUE=DATE:20261126\r\nDTEND;VALUE=DATE:20261128\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nUID:3\r\nSUMMARY:Отменили\r\nSTATUS:CANCELLED\r\nDTSTART:20261124T120000\r\nEND:VEVENT\r\n'
        'END:VCALENDAR\r\n';

    test('разбор: повторы, исключения, перенос, весь день, отмена', () {
      final list = parseIcs(ics, DateTime(2026, 11, 20), DateTime(2026, 12, 31));
      expect([for (final x in list) '${x.date} ${x.start ?? '-'} ${x.title}'], [
        '2026-11-23 09:30 Планёрка, отдел',
        '2026-11-26 - Отпуск в Сочи',
        '2026-11-27 - Отпуск в Сочи',
        '2026-12-01 11:00 Планёрка (перенос)',
        '2026-12-02 09:30 Планёрка, отдел',
        '2026-12-07 09:30 Планёрка, отдел',
      ]); // 25.11 исключено, 30.11 перенесено; COUNT=5 считает и их, поэтому пятая — 07.12, а 09.12 уже нет
      expect(list.first.end, '10:00');
    });

    test('время в UTC переводится в местное', () {
      final d = icsDate('20261123T013000Z')!;
      expect(d, DateTime.utc(2026, 11, 23, 1, 30).toLocal());
      expect(icsDate('20261123'), DateTime(2026, 11, 23));
      expect(icsDate('мусор'), isNull);
    });

    test('встречи дня и отключение календаря', () {
      final m = makeModel();
      m.data['ics_cache'] = {
        'items': [
          Meeting('2026-11-23', 'Звонок', start: '15:00', cal: 0).toJson(),
          Meeting('2026-11-23', 'Обед', start: '13:00', cal: 1).toJson(),
        ],
      };
      m.s['ics'] = ['https://a', 'https://b'];
      expect(m.meetingsOn(DateTime(2026, 11, 23)).map((x) => x.title), ['Звонок', 'Обед']);
      m.removeIcs(0);
      expect(m.meetingsOn(DateTime(2026, 11, 23)).map((x) => '${x.title}${x.cal}'), ['Обед0']);
    });
  });

  group('слияние данных', () {
    Map<String, dynamic> t(String id, String text, {bool done = false}) => {'id': id, 'text': text, 'done': done};

    test('правки разных задач с двух сторон сохраняются обе', () {
      final base = {'tasks': [t('a', 'A'), t('b', 'B'), t('c', 'C')], 'settings': {'x': 1, 'y': 1}};
      final ours = {'tasks': [t('a', 'A', done: true), t('b', 'B'), t('c', 'C'), t('n1', 'наша новая')], 'settings': {'x': 2, 'y': 1}};
      final theirs = {'tasks': [t('a', 'A'), t('b', 'B изменена'), t('n2', 'их новая')], 'settings': {'x': 1, 'y': 3}};
      final r = mergeData(base, ours, theirs);
      expect([for (final x in r['tasks'] as List) '${x['id']}:${x['text']}:${x['done']}'],
          ['a:A:true', 'b:B изменена:false', 'n1:наша новая:false', 'n2:их новая:false']); // c удалили там
      expect(r['settings'], {'x': 2, 'y': 3});
    });

    test('одна задача: разные поля сливаются, одинаковое поле — побеждает наше', () {
      final base = {'tasks': [{'id': 'a', 'text': 'A', 'priority': 'low'}]};
      final ours = {'tasks': [{'id': 'a', 'text': 'A!', 'priority': 'low'}]};
      final theirs = {'tasks': [{'id': 'a', 'text': 'A?', 'priority': 'high'}]};
      expect(mergeData(base, ours, theirs)['tasks'], [{'id': 'a', 'text': 'A!', 'priority': 'high'}]);
    });

    test('удалили здесь, а там не трогали — не возвращается; там поменяли — остаётся', () {
      final base = {'tasks': [t('a', 'A'), t('b', 'B')]};
      final ours = {'tasks': <dynamic>[]};
      final theirs = {'tasks': [t('a', 'A'), t('b', 'B правка')]};
      expect([for (final x in mergeData(base, ours, theirs)['tasks'] as List) x['id']], ['b']);
    });

    test('конфликтная копия без общего предка — объединение', () {
      final ours = {'tasks': [t('a', 'A')], 'note_list': [{'id': 'n', 'text': 'x'}]};
      final theirs = {'tasks': [t('b', 'B')], 'note_list': [{'id': 'n', 'text': 'y'}]};
      final r = mergeData(null, ours, theirs);
      expect([for (final x in r['tasks'] as List) x['id']], ['a', 'b']);
      expect((r['note_list'] as List).single['text'], 'x');
    });

    test('две копии программы пишут один файл — изменения не теряются', () {
      final dir = Directory.systemTemp.createTempSync('panel_merge');
      PanelModel open() => PanelModel(storage: Storage(dirPath: dir.path), clock: () => today.add(const Duration(hours: 9)), network: false)
        ..load();
      final first = open();
      first.addTask('общая задача');
      first.flushSave();
      final a = open(), b = open();
      a.addTask('из окна панели');
      a.flushSave();
      b.addTask('из окна блока');
      b.s['ui_bounds'] = [1.0, 2.0, 3.0, 4.0]; // своё у каждого компьютера — не попадает в общие данные других
      b.flushSave();
      final c = open();
      expect(c.tasks.map((x) => (x as Map)['text']).toSet(), {'общая задача', 'из окна панели', 'из окна блока'});
      expect(b.tasks.length, 3); // сам писавший тоже видит всё
    });

    test('конфликтные копии облака сливаются и убираются', () {
      final dir = Directory.systemTemp.createTempSync('panel_conflict');
      final m = PanelModel(storage: Storage(dirPath: dir.path), clock: () => today.add(const Duration(hours: 9)), network: false)..load();
      m.addTask('здесь');
      m.flushSave();
      File('${dir.path}/data-WORK-PC.json').writeAsStringSync(jsonEncode({
        'tasks': [{'id': 'zz', 'text': 'с работы', 'date': '2026-11-23', 'done': false}],
      }));
      expect(m.mergeConflictCopies(), 1);
      expect(m.tasks.map((x) => (x as Map)['text']).toSet(), {'здесь', 'с работы'});
      expect(File('${dir.path}/data-WORK-PC.json').existsSync(), isFalse);
      expect(File('${dir.path}/data-WORK-PC.json.merged').existsSync(), isTrue);
    });
  });

  group('выбор нескольких и подсказки', () {
    test('batch: несколько правок — один шаг отмены', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'A', 'date': iso(today), 'done': false},
          {'id': 'b', 'text': 'B', 'date': iso(today), 'done': false},
        ],
      });
      m.batch(() {
        m.moveTaskDate('a', addDays(today, 1));
        m.moveTaskDate('b', addDays(today, 1));
      });
      expect(m.findTask('a')!['date'], iso(addDays(today, 1)));
      m.undo();
      expect(m.findTask('a')!['date'], iso(today));
      expect(m.findTask('b')!['date'], iso(today));
    });

    test('selectRange и clearMulti', () {
      final m = makeModel();
      m.selectRange(['a', 'b', 'c', 'd'], 'c', 'a');
      expect(m.multi, {'a', 'b', 'c'});
      m.toggleMulti('b');
      expect(m.multi, {'a', 'c'});
      m.clearMulti();
      expect(m.multi, isEmpty);
    });

    test('suggestTags: частые первыми, контексты со своим знаком', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'A', 'date': iso(today), 'tags': ['работа', '@телефон']},
          {'id': 'b', 'text': 'B', 'date': iso(today), 'tags': ['работа', 'рассылка']},
          {'id': 'c', 'text': 'C', 'date': iso(today), 'tags': ['рассылка', 'работа']},
        ],
      });
      expect(m.suggestTags('#р'), ['#работа', '#рассылка']);
      expect(m.suggestTags('#раб'), ['#работа']);
      expect(m.suggestTags('#работа'), isEmpty); // уже дописано
      expect(m.suggestTags('@те'), ['@телефон']);
      expect(m.suggestTags('#'), isEmpty);
    });
  });

  group('день по часам', () {
    test('nextUp: ближайшая задача со временем, прошедшие и сделанные не в счёт', () {
      final m = makeModel(now: today.add(const Duration(hours: 10, minutes: 5)), demo: {
        'tasks': [
          {'id': 'a', 'text': 'Утро', 'date': iso(today), 'time': '09:00'},
          {'id': 'b', 'text': 'Обед', 'date': iso(today), 'time': '13:00'},
          {'id': 'c', 'text': 'Созвон', 'date': iso(today), 'time': '10:30'},
          {'id': 'd', 'text': 'Сделано', 'date': iso(today), 'time': '10:15', 'done': true},
        ],
      });
      final n = m.nextUp(m.clockNow())!;
      expect(n.$2, 'Созвон');
      expect(n.$1, today.add(const Duration(hours: 10, minutes: 30)));
    });

    test('placeAt: перенос на день и время одним шагом отмены', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'A', 'list': 'next'},
        ],
      });
      m.placeAt('a', addDays(today, 1), '14:30');
      expect(m.findTask('a')!['date'], iso(addDays(today, 1)));
      expect(m.findTask('a')!['time'], '14:30');
      expect(m.findTask('a')!['list'], isNull);
      m.undo();
      expect(m.findTask('a')!['time'], isNull);
      expect(m.findTask('a')!['list'], 'next');
    });
  });

  group('значок и сохранение', () {
    test('icoFromPng: заголовок ICO и PNG внутри', () {
      final png = List<int>.generate(100, (i) => i);
      final ico = icoFromPng(png, 32);
      expect(ico.sublist(0, 6), [0, 0, 1, 0, 1, 0]);
      expect(ico[6], 32);
      expect(ico[7], 32);
      expect(ico[14] | (ico[15] << 8), 100); // размер картинки
      expect(ico[18], 22); // смещение
      expect(ico.sublist(22), png);
    });

    test('saveState: запись через миг, потом сохранено', () {
      final m = makeModel();
      m.flushSave();
      expect(m.saveState.value, 'ok');
      m.addTask('A');
      expect(m.saveState.value, 'saving');
      m.flushSave();
      expect(m.saveState.value, 'ok');
    });

    test('стикер: ключ окна заметки', () {
      expect(stickerKey('n1'), 'note:n1');
      expect(stickerNote('note:n1'), 'n1');
      expect(stickerNote('notes'), isNull);
    });
  });

  group('долгожители, год, итог дня', () {
    test('longLivers: переносы руками и сами, по убыванию; возраст по created', () {
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'A', 'date': iso(today), 'moves': 1, 'carries': 2, 'created': '${iso(addDays(today, -10))} 10:00'},
          {'id': 'b', 'text': 'B', 'date': iso(today), 'moves': 6},
          {'id': 'c', 'text': 'C', 'date': iso(today), 'moves': 2},
          {'id': 'd', 'text': 'D', 'date': iso(today), 'moves': 9, 'done': true},
        ],
      });
      expect([for (final t in m.longLivers()) t['id']], ['b', 'a']);
      m.setList('b', 'someday');
      expect([for (final t in m.longLivers()) t['id']], ['a']); // отложенное — уже решено
      expect(m.ageDays(m.findTask('a')!), 10);
      expect(m.ageDays(m.findTask('b')!), isNull);
    });

    test('doneByDay и серии: сегодня без сделанного серию не рвёт', () {
      final y = addDays(today, -1), y2 = addDays(today, -2), y4 = addDays(today, -4);
      final m = makeModel(demo: {
        'tasks': [
          {'id': 'a', 'text': 'A', 'date': iso(y), 'done': true, 'done_at': iso(y)},
          {'id': 'b', 'text': 'B', 'date': iso(y2), 'done': true, 'done_at': iso(y2)},
          {'id': 'c', 'text': 'C', 'date': iso(y2), 'done': true, 'done_at': iso(y2)},
          {'id': 'e', 'text': 'E', 'date': iso(y4), 'done': true, 'done_at': iso(y4)},
          {'id': 'f', 'text': 'F', 'date': iso(today)},
        ],
      });
      final (by, err) = m.doneByDay();
      expect(err, isNull);
      expect(by[iso(y2)], 2);
      expect(m.streaks(by, today.year), (2, 2));
    });

    test('итог дня: раз в день, не раньше заданного часа', () async {
      final m = makeModel(now: today.add(const Duration(hours: 19)), demo: {
        'tasks': [
          {'id': 'a', 'text': 'A', 'date': iso(today)},
        ],
      });
      final got = <String>[];
      final sub = m.reviews.listen(got.add);
      m.maybeEveningReview(today.add(const Duration(hours: 17)));
      m.maybeEveningReview(today.add(const Duration(hours: 19)));
      m.maybeEveningReview(today.add(const Duration(hours: 20)));
      await Future<void>.delayed(Duration.zero);
      expect(got, ['evening']);
      await sub.cancel();
    });
  });

  group('виды панели', () {
    test('planIntoGaps: в первое свободное окно после «сейчас», без оценки и не влезшее — null', () {
      // занято 12:00–15:00 и 15:30–16:30, сейчас 11:28 → считаем с 11:30
      final r = planIntoGaps([20, 15, 0, 300], [(720, 900), (930, 990)], 688, 1260);
      expect(r, [690, 900, null, null]); // 11:30 до отчёта; 15:00 между отчётом и встречей; без оценки; 5 ч не влезает
      expect(planIntoGaps([30, 30], [], 600, 1260), [600, 630]);
      expect(hmMinutes('09:30'), 570);
      expect(hmMinutes('весь день'), isNull);
    });

    test('островки: включить — окна стопкой, выключить — убрать все', () {
      final m = makeModel();
      m.setIslands(true, left: 100, top: 200);
      expect(islandKeys.keys.every(m.isDetached), isTrue);
      expect((m.detached['isl:next'] as Map)['b'], [100, 200, 240.0, 84.0]);
      expect(((m.detached['isl:count'] as Map)['b'] as List)[1], 294); // 200 + 84 + 10
      m.attachBlock('isl:pomo');
      m.setIslands(true, left: 0, top: 0); // «вернуть убранные»: остальные остаются на своих местах
      expect((m.detached['isl:next'] as Map)['b'], [100, 200, 240.0, 84.0]);
      expect(m.isDetached('isl:pomo'), isTrue);
      m.setIslands(false);
      expect(islandKeys.keys.any(m.isDetached), isFalse);
    });
  });
}
