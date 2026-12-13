import 'dart:io';

import 'package:desktop_panel/core/core.dart';
import 'package:desktop_panel/core/model.dart';
import 'package:desktop_panel/core/notes.dart';
import 'package:desktop_panel/core/storage.dart';
import 'package:desktop_panel/ui/app.dart';
import 'package:desktop_panel/ui/settings.dart';
import 'package:desktop_panel/ui/theme.dart';
import 'package:desktop_panel/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Интерфейс на тестовых данных: открываем основные окна и проверяем, что ничего не падает.
void main() {
  final now = DateTime(2026, 11, 23, 9);

  PanelModel model() {
    final dir = Directory.systemTemp.createTempSync('panel_ui');
    final m = PanelModel(storage: Storage(dirPath: dir.path), clock: () => now, network: false);
    m.load(demo: demoData(now));
    return m;
  }

  Future<void> pump(WidgetTester tester, PanelModel m, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(PanelApp(m: m));
    await tester.pump(const Duration(milliseconds: 300));
  }

  for (final size in const [Size(380, 1000), Size(1280, 820)]) {
    testWidgets('панель ${size.width.round()}px: блоки, карточка, окна', (tester) async {
      final m = model();
      await pump(tester, m, size);
      expect(find.text('Квартальный отчёт'), findsWidgets);
      expect(find.text('Будущие задачи'), findsOneWidget);

      // карточка задачи
      await tester.tap(find.text('Договор юристам').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Матрица Эйзенхауэра'), findsWidgets);
      await tester.tap(find.text('Высокий'));
      await tester.pumpAndSettle();
      expect(m.findTask('b')!['priority'], 'high');
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();

      // добавление задачи с распознаванием
      final entry = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Новая задача и Enter, или Ctrl+V списком');
      await tester.enterText(entry, 'завтра 15:00 отчёт ~2ч');
      await tester.pump();
      expect(find.textContaining('15:00'), findsWidgets);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(m.tasks.where((t) => (t as Map)['text'] == 'отчёт').length, 1);
      // после Enter поле остаётся в фокусе — следующую задачу можно вводить сразу
      final editable = tester.widget<EditableText>(find.descendant(of: entry, matching: find.byType(EditableText)));
      expect(editable.focusNode.hasFocus, isTrue);

      // будущая задача без даты не пропадает: текст остаётся в поле, появляется подсказка
      final future = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Задача и дата: «Купить билеты 20.11»');
      final count = m.tasks.length;
      await tester.enterText(future, 'Позвонить в банк');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(m.tasks.length, count);
      expect(tester.widget<TextField>(future).controller?.text ?? find.text('Позвонить в банк').evaluate().length.toString(), isNot(''));
      expect(find.text('Позвонить в банк'), findsOneWidget);
      expect(find.textContaining('Добавьте дату в конце'), findsOneWidget);
      await tester.enterText(future, 'Позвонить в банк пт');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(m.tasks.length, count + 1);

      // меню: неделя, матрица, настройки
      for (final item in ['Неделя', 'Матрица Эйзенхауэра', 'Настройки…']) {
        await tester.tap(find.byTooltip('Меню'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      // щелчок по дню календаря меняет заголовок списка задач
      await tester.tap(find.text('25').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(m.selected, DateTime(2026, 11, 25));
      expect(find.text('Задачи на 25 ноября'), findsOneWidget);
      await tester.tap(find.text('сегодня').first);
      await tester.pumpAndSettle();
      expect(find.text('Задачи на сегодня'), findsOneWidget);

      // поиск: выбор задачи открывает её карточку
      await tester.tap(find.byTooltip('Поиск задач (Ctrl+F)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Текст, заметка, подзадача или #метка'), 'юристам');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Матрица Эйзенхауэра'), findsWidgets); // открыта карточка
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();

      // сворачивание блока
      await tester.tap(find.text('Календарь'));
      await tester.pumpAndSettle();
      expect(m.collapsed('calendar'), isTrue);

      // отметка выполнения и отмена
      final before = m.findTask('d')!['done'];
      m.toggleTask('d');
      await tester.pump();
      expect(find.text('Отменить'), findsOneWidget);
      m.undo();
      await tester.pump();
      expect(m.findTask('d')!['done'], before);

      await tester.pump(const Duration(seconds: 10)); // дождаться подсказок и отложенного сохранения
      m.dispose();
    });
  }

  Finder hint(String h) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == h);

  Future<void> submit(WidgetTester tester, String h, String text) async {
    await tester.enterText(hint(h), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('GTD в окне: входящие, разбор, проекты, обзор', (tester) async {
    final m = model();
    await pump(tester, m, const Size(1280, 820));
    await tester.tap(find.text('Входящие').first);
    await tester.pumpAndSettle();
    await submit(tester, 'Мысль, дело, идея — и Enter', 'Позвонить в банк @телефон');
    expect(m.inboxCount, 1);
    expect(find.text('@телефон'), findsWidgets);

    await tester.tap(find.text('Разобрать по одной'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Как только смогу → следующие действия'));
    await tester.pumpAndSettle();
    expect(m.gtdList('next').length, 1);
    expect(find.text('Разбирать нечего — входящие пусты.'), findsOneWidget);

    await tester.tap(find.text('Проекты').first);
    await tester.pumpAndSettle();
    await submit(tester, 'Новый проект и Enter', 'Ремонт');
    expect(find.text('нет следующего шага'), findsOneWidget);
    await submit(tester, 'Какой следующий шаг? Enter', 'Купить краску');
    expect(m.projectStuck(m.projects.single['id'] as String), isFalse);

    for (final v in ['Следующие действия', 'Жду', 'Когда-нибудь', 'Еженедельный обзор']) {
      await tester.tap(find.text(v).first);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Обзор завершён'));
    await tester.pumpAndSettle();
    expect(m.s['gtd_review_week'], weekKey(m.today));

    await tester.tap(find.text('Панель'));
    await tester.pumpAndSettle();
    expect(find.text('Будущие задачи'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('GTD в узкой панели: окно входящих из шапки', (tester) async {
    final m = model();
    await pump(tester, m, const Size(380, 1000));
    await tester.tap(find.byTooltip('Входящие пусты'));
    await tester.pumpAndSettle();
    await submit(tester, 'Мысль, дело, идея — и Enter', 'Идея для отпуска');
    expect(m.inboxCount, 1);
    await tester.tap(find.text('Проекты 0').evaluate().isEmpty ? find.text('Проекты') : find.text('Проекты 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Во входящих 1 — разобрать'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('прошлый день: «всё сделано» только если ничего не перенеслось', (tester) async {
    final dir = Directory.systemTemp.createTempSync('panel_ui');
    final m = PanelModel(storage: Storage(dirPath: dir.path), clock: () => now, network: false);
    m.load(demo: {
      'tasks': [
        {'id': 'a', 'text': 'Сделанная', 'date': '2026-11-20', 'done': true},
        {'id': 'b', 'text': 'Перенесённая', 'date': '2026-11-23', 'from': '2026-11-20', 'done': false},
        {'id': 'c', 'text': 'Тоже сделанная', 'date': '2026-11-21', 'done': true},
      ]
    });
    await pump(tester, m, const Size(380, 1000));
    m.selectDay(DateTime(2026, 11, 20));
    await tester.pump();
    expect(find.text('сделано 1 из 2'), findsOneWidget);
    expect(find.textContaining('всё сделано'), findsNothing);
    m.selectDay(DateTime(2026, 11, 21)); // через 21-е задача тоже переносилась
    await tester.pump();
    expect(find.text('сделано 1 из 2'), findsOneWidget);
    m.selectDay(DateTime(2026, 11, 19));
    await tester.pump();
    expect(find.textContaining('всё сделано'), findsNothing);
    m.selectDay(DateTime(2026, 11, 23));
    m.toggleTask('b');
    await tester.pump();
    expect(find.text('всё сделано ✓ 1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('тема «Уголёк» включается из настроек без перезапуска', (tester) async {
    final m = model();
    await pump(tester, m, const Size(1280, 820));
    expect(C.name, 'classic');
    await tester.tap(find.byTooltip('Меню'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки…').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Уголёк'));
    await tester.pumpAndSettle();
    expect(m.s['ui_theme'], 'ember');
    expect(C.accent, const Color(0xFFFF4700));
    expect(find.text('Оформление'), findsWidgets); // окно настроек осталось открытым
    final dialog = tester.widget<Dialog>(find.byType(Dialog).last);
    expect(dialog.backgroundColor, const Color(0xFF0F0D0A));
    await tester.tap(find.text('Классическая'));
    await tester.pumpAndSettle();
    expect(C.name, 'classic');
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  test('акрил/слюда: полупрозрачны только фон окна и блоков', () {
    C.apply('ember', glass: 0.5);
    expect(C.window.a, closeTo(0.5, 0.01));
    expect(C.block.a, closeTo(0.75, 0.01));
    expect(C.bg.a, 1); // окна настроек, карточки и поля остаются сплошными
    C.apply('classic');
    expect(C.window, C.bg);
    expect(C.glass, isNull);
  });

  testWidgets('заметки: блок в виджете и менеджер в окне', (tester) async {
    final m = model();
    m.s['order'] = ['notes', ...(m.s['order'] as List).where((k) => k != 'notes')]; // блок заметок первым — без прокрутки
    await pump(tester, m, const Size(380, 1000));
    // закреплённая заметка видна в блоке, пункт отмечается щелчком
    expect(find.text('Забрать посылку'), findsOneWidget);
    await tester.tap(find.text('Забрать посылку'));
    await tester.pump();
    expect('${m.findNote('n1')!['text']}', contains('[x] Забрать посылку'));
    // окно заметок из блока
    await tester.tap(find.textContaining('Все заметки ('));
    await tester.pumpAndSettle();
    expect(find.text('Отпуск в феврале'), findsWidgets);
    await tester.tap(find.text('Отпуск в феврале').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Алтай или Байкал'), findsOneWidget); // [[ссылка]] показана словом
    await tester.tap(find.byTooltip('К списку'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Байкал').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ольхон'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('заметки в окне: метки, новая заметка, корзина', (tester) async {
    final m = model();
    await pump(tester, m, const Size(1280, 820));
    await tester.tap(find.text('Заметки').first);
    await tester.pumpAndSettle();
    expect(find.text('#путешествия'), findsWidgets);
    await tester.tap(find.text('#путешествия').first);
    await tester.pumpAndSettle();
    expect(find.text('Идеи для рассылки'), findsNothing);
    await tester.tap(find.byTooltip('Новая заметка (Ctrl+N)'));
    await tester.pumpAndSettle();
    final editor = find.byWidgetPredicate((w) => w is TextField && w.expands);
    await tester.enterText(editor, 'Список подарков\n[ ] маме\n#путешествия');
    await tester.pump(const Duration(seconds: 1));
    final created = m.notes().firstWhere((n) => noteTitle(n) == 'Список подарков');
    expect(noteTags('${created['text']}'), ['путешествия']);
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пункты → задачи (1)'));
    await tester.pumpAndSettle();
    expect(m.tasks.any((t) => (t as Map)['text'] == 'маме'), isTrue);
    await tester.tap(find.byTooltip('В корзину'));
    await tester.pumpAndSettle();
    expect(m.notes(trash: true).single['id'], created['id']);
    await tester.tap(find.text('Панель'));
    await tester.pumpAndSettle();
    expect(find.text('Будущие задачи'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('палитра команд Ctrl+K: действие и задача', (tester) async {
    final m = model();
    await pump(tester, m, const Size(1280, 820));
    Future<void> palette() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await palette();
    final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Действие, задача или заметка…');
    expect(field, findsOneWidget);
    await tester.enterText(field, 'матр');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Матрица Эйзенхауэра'), findsWidgets);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();

    await palette();
    await tester.enterText(field, 'юристам');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done); // первая строка — задача «Договор юристам»
    await tester.pumpAndSettle();
    expect(find.text('Закрыть'), findsOneWidget); // открылась карточка задачи
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('самая узкая панель (240px): ничего не вылезает за край', (tester) async {
    final m = model();
    await pump(tester, m, const Size(240, 900));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('строка задачи: метки-фильтр, выбор нескольких, подсказка меток, клавиши', (tester) async {
    final m = model();
    await pump(tester, m, const Size(1280, 820));
    // плашка метки над списком включает фильтр
    await tester.tap(find.text('#дом 1'));
    await tester.pumpAndSettle();
    expect(m.s['filter'], '#дом');
    await tester.tap(find.text('#дом 1'));
    await tester.pumpAndSettle();
    expect(m.s['filter'], 'all');

    // Ctrl+щелчок — выбор нескольких и панель действий
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Договор юристам').first);
    await tester.tap(find.text('Купить билеты в Казань').first);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Выбрано: 2'), findsOneWidget);
    await tester.tap(find.widgetWithText(Btn, 'Завтра'));
    await tester.pumpAndSettle();
    final tomorrow = iso(addDays(dayOnly(now), 1));
    expect(m.findTask('b')!['date'], tomorrow);
    expect(m.findTask('d')!['date'], tomorrow);
    m.undo();
    expect(m.findTask('b')!['date'], iso(dayOnly(now)));
    expect(m.findTask('d')!['date'], iso(dayOnly(now))); // один шаг отмены на всё
    m.clearMulti();
    await tester.pumpAndSettle();
    expect(find.text('Выбрано: 2'), findsNothing);

    // подсказка метки: «#ра» + Tab → «#работа »
    final entry = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Новая задача и Enter, или Ctrl+V списком');
    await tester.enterText(entry, 'отчёт #ра');
    await tester.pump();
    expect(find.text('Tab — вставить'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<TextField>(entry).controller!.text, 'отчёт #работа ');
    await tester.enterText(entry, '');
    await tester.pump();

    // клавиши на выбранной задаче: 1 — высокий приоритет, P (З) — на завтра
    Focus.of(tester.element(find.byType(Scaffold).first)).requestFocus();
    await tester.pump();
    m.setKbSel('d');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, physicalKey: PhysicalKeyboardKey.digit1);
    expect(m.findTask('d')!['priority'], 'high');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP, physicalKey: PhysicalKeyboardKey.keyP);
    expect(m.findTask('d')!['date'], tomorrow);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('настройки: вкладки и поиск; «что нового» один раз', (tester) async {
    final m = model();
    m.s['seen_whats_new'] = null;
    await pump(tester, m, const Size(1280, 820));
    expect(find.text('Что нового'), findsOneWidget);
    await tester.tap(find.byTooltip('Понятно, скрыть'));
    await tester.pumpAndSettle();
    expect(find.text('Что нового'), findsNothing);
    expect(m.s['seen_whats_new'], whatsNewId);

    await tester.tap(find.byTooltip('Меню'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки…').last);
    await tester.pumpAndSettle();
    // слева восемь блоков-тем; открыт первый — «Оформление»
    expect(find.widgetWithText(SectionLabel, 'Тема'), findsOneWidget);
    expect(find.text('Календари и встречи'), findsOneWidget);
    await tester.tap(find.text('Помидор').first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SectionLabel, 'Длительности и фокус'), findsOneWidget);
    expect(find.widgetWithText(SectionLabel, 'Тема'), findsNothing);
    // поиск — по всем блокам, найденное под заголовками своих блоков
    final search = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Найти настройку во всех блоках…');
    await tester.enterText(search, 'папка');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SectionLabel, 'Длительности и фокус'), findsNothing);
    expect(find.widgetWithText(SectionLabel, 'Данные'), findsOneWidget);
    expect(find.text('Данные и система'), findsNWidgets(2)); // в списке слева и заголовком найденного
    await tester.enterText(search, 'звук');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SectionLabel, 'Звуки'), findsOneWidget);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SectionLabel, 'Длительности и фокус'), findsOneWidget); // вернулись в выбранный блок
    await tester.tap(find.text('Оформление').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Закрыть (Esc)'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  for (final size in const [Size(1280, 820), Size(700, 820)]) {
    testWidgets('настройки ${size.width.round()}px: другой вид сначала в предпросмотре, включается по «Принять»', (tester) async {
      SettingsDialog.forceModes = true;
      addTearDown(() => SettingsDialog.forceModes = false);
      final m = model();
      await pump(tester, m, size);
      await tester.tap(find.byTooltip('Меню'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Настройки…').last);
      await tester.pumpAndSettle();
      Finder inDialog(String t) => find.descendant(of: find.byType(Dialog), matching: find.text(t)).first;
      await tester.tap(inDialog('Вид и место на экране'));
      await tester.pumpAndSettle();
      expect(find.text('Принять'), findsNothing);
      for (final mode in ['ribbon', 'islands', 'week', 'sticker', 'wallpaper', 'window']) {
        await tester.tap(inDialog(uiModes[mode]!));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: mode);
        expect(find.text('Принять'), findsOneWidget, reason: mode);
        expect(m.s['ui_mode'] ?? 'widget', 'widget', reason: 'выбор вида сам по себе ничего не включает: $mode');
      }
      // выбрать текущий вид — то же, что отменить
      await tester.tap(inDialog(uiModes['widget']!));
      await tester.pumpAndSettle();
      expect(find.text('Принять'), findsNothing);
      await tester.tap(inDialog(uiModes['sticker']!));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(find.text('Принять'), findsNothing);
      expect(m.s['ui_mode'] ?? 'widget', 'widget');
      await tester.tap(inDialog(uiModes['week']!));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Принять'));
      await tester.pumpAndSettle();
      expect(m.s['ui_mode'], 'week');
      expect(find.text('Принять'), findsNothing);
      await tester.tap(find.byTooltip('Закрыть (Esc)'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10));
      m.dispose();
    });
  }

  testWidgets('день по часам: шкала, накладки, ближайшее под часами', (tester) async {
    final m = model();
    m.addTask('11:00 планёрка ~30м');
    await pump(tester, m, const Size(1280, 820));
    expect(find.text('в 10:00 — Квартальный отчёт'), findsOneWidget);
    await tester.tap(find.text('◷ по часам'));
    await tester.pumpAndSettle();
    expect(m.s['tasks_view'], 'hours');
    expect(find.text('Без времени — перетащите на час:'), findsOneWidget);
    expect(find.text('10:00 Квартальный отчёт'), findsOneWidget);
    expect(find.byTooltip('11:00 планёрка\nНакладка по времени'), findsOneWidget);
    await tester.tap(find.text('☰ списком'));
    await tester.pumpAndSettle();
    expect(m.s['tasks_view'], 'list');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  testWidgets('окна: итог дня, долгожители, год выполненного', (tester) async {
    final m = model();
    m.findTask('d')!['moves'] = 4;
    await pump(tester, m, const Size(1280, 820));
    Future<void> menu(String item) async {
      await tester.tap(find.byTooltip('Меню'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item).last);
      await tester.pumpAndSettle();
    }

    final n = m.longLivers().length;
    expect(n, greaterThan(0));
    await menu('Итог дня');
    expect(find.text('Заметки дня'), findsOneWidget);
    await tester.tap(find.text('Долгожители ($n)'));
    await tester.pumpAndSettle();
    for (var i = 0; i < n; i++) {
      await tester.tap(find.widgetWithText(Btn, 'Когда-нибудь').first);
      await tester.pumpAndSettle();
    }
    expect(m.findTask('d')!['list'], 'someday');
    expect(find.text('Нет задач, которые переносились 3 раза и больше.'), findsOneWidget);
    await tester.tap(find.widgetWithText(Btn, 'Готово'));
    await tester.pumpAndSettle();

    await menu('Год выполненного');
    expect(find.byTooltip('Предыдущий год'), findsOneWidget);
    await tester.tap(find.byTooltip('Предыдущий год'));
    await tester.pumpAndSettle();
    expect(find.text('${dayOnly(now).year - 1}'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    m.dispose();
  });

  for (final (mode, size) in const [
    ('ribbon', Size(150, 760)),
    ('islands', Size(240, 110)),
    ('week', Size(330, 430)),
    ('sticker', Size(270, 330)),
    ('wallpaper', Size(460, 340)),
  ]) {
    testWidgets('вид «$mode»: рисуется без ошибок в своём размере', (tester) async {
      final m = model();
      m.s['ui_mode'] = mode;
      await pump(tester, m, size);
      expect(tester.takeException(), isNull);
      switch (mode) {
        case 'ribbon':
          // дела без времени с оценкой — пунктиром в окна, без оценки — в карман
          expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').contains('время не назначено')), findsWidgets);
          m.setSetting('ribbon_loose', 'pocket');
          await tester.pumpAndSettle();
          expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Без времени:')), findsOneWidget);
        case 'sticker':
          await tester.tap(find.textContaining('Купить билеты в Казань'));
          await tester.pumpAndSettle();
          expect(m.findTask('d')!['done'], isTrue);
        case 'week':
          final before = m.selected;
          await tester.tap(find.text(wdShort[(wd(before) + 1) % 7]));
          await tester.pumpAndSettle();
          expect(m.selected, isNot(before));
        case 'wallpaper':
          expect(find.textContaining('Квартальный отчёт'), findsOneWidget);
        case 'islands':
          expect(find.textContaining(':'), findsWidgets);
      }
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10));
      m.dispose();
    });
  }
}
