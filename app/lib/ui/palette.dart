import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/core.dart';
import '../core/model.dart';
import '../core/notes.dart';
import 'scope.dart';
import 'theme.dart';

/// Пункт палитры: что показать и что сделать. context — окна панели (палитра к этому времени закрыта).
class PaletteItem {
  const PaletteItem(this.title, this.run, {this.hint = '', this.icon = Icons.chevron_right, this.words = ''});
  final String title;
  final String hint;
  final IconData icon;
  final String words; // дополнительные слова для поиска
  final void Function(BuildContext context) run;
}

/// Действия панели для палитры команд.
List<PaletteItem> paletteActions(PanelModel m, PanelActions a) {
  final gtd = m.s['gtd'] != false;
  return [
    PaletteItem('Сегодня', (_) => m.goToday(), icon: Icons.today, words: 'день календарь перейти'),
    PaletteItem('Завтра', (_) => m.selectDay(addDays(m.today, 1)), icon: Icons.event, words: 'день календарь перейти'),
    PaletteItem('Неделя', (c) => a.openWeek(c), icon: Icons.view_week_outlined),
    PaletteItem('Матрица Эйзенхауэра', (c) => a.openMatrix(c), icon: Icons.grid_view, words: 'срочно важно'),
    PaletteItem('Поиск задач', (c) => a.openSearch(c), hint: 'Ctrl+F', icon: Icons.search),
    PaletteItem('Заметки', (c) => a.openNotes(c, null), icon: Icons.sticky_note_2_outlined),
    PaletteItem('Новая заметка', (c) => a.openNotes(c, m.addNote()), icon: Icons.note_add_outlined, words: 'создать'),
    if (gtd) ...[
      PaletteItem('Входящие', (c) => a.openGtd(c, 'inbox'), icon: Icons.inbox_outlined, words: 'gtd'),
      PaletteItem('Разобрать входящие', (c) => a.openGtd(c, 'process'), icon: Icons.call_split, words: 'gtd разбор'),
      PaletteItem('Следующие действия', (c) => a.openGtd(c, 'next'), icon: Icons.play_arrow_outlined, words: 'gtd контекст'),
      PaletteItem('Проекты', (c) => a.openGtd(c, 'projects'), icon: Icons.folder_outlined, words: 'gtd'),
      PaletteItem('Жду', (c) => a.openGtd(c, 'waiting'), icon: Icons.hourglass_empty, words: 'gtd поручено делегировано'),
      PaletteItem('Когда-нибудь', (c) => a.openGtd(c, 'someday'), icon: Icons.cloud_outlined, words: 'gtd'),
      PaletteItem('Еженедельный обзор GTD', (c) => a.openGtd(c, 'review'), icon: Icons.checklist, words: 'обзор неделя'),
    ],
    PaletteItem('Итог дня', (c) => a.openEvening(c), icon: Icons.nightlight_outlined, words: 'вечер обзор сделано'),
    PaletteItem('Обзор недели', (c) => a.openWeeklyReview(c), icon: Icons.insights, words: 'итоги статистика'),
    PaletteItem('Долгожители', (c) => a.openLongLivers(c), icon: Icons.history, words: 'переносы откладываю хвосты'),
    PaletteItem('Год выполненного', (c) => a.openYear(c), icon: Icons.calendar_view_month, words: 'статистика серия год'),
    PaletteItem('Разгрузить выбранный день', (c) => a.openUnload(c), icon: Icons.low_priority, words: 'перегруз перенести'),
    PaletteItem('Убрать выполненные за выбранный день', (_) => m.clearDone(), icon: Icons.cleaning_services_outlined, words: 'очистить'),
    PaletteItem(m.pomoRunning ? 'Пауза помодоро' : 'Запустить помодоро', (_) => m.pomoToggle(), icon: Icons.timer_outlined, words: 'таймер фокус'),
    PaletteItem('Отменить', (_) => m.undo(), hint: 'Ctrl+Z', icon: Icons.undo),
    PaletteItem('Повторить', (_) => m.redo(), hint: 'Ctrl+Y', icon: Icons.redo),
    PaletteItem('Настройки', (c) => a.openSettings(c), icon: Icons.tune, words: 'тема оформление'),
    for (final e in [('classic', 'Тема: классическая'), ('ember', 'Тема: уголёк')])
      if (m.s['ui_theme'] != e.$1) PaletteItem(e.$2, (_) => m.setSetting('ui_theme', e.$1), icon: Icons.palette_outlined, words: 'оформление цвет'),
  ];
}

/// Палитра команд (Ctrl+K): действие, задача или заметка — по нескольким буквам, с клавиатуры.
class CommandPalette extends StatefulWidget {
  const CommandPalette({super.key});

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  String q = '';
  int sel = 0;
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  List<PaletteItem> _items(PanelModel m, PanelActions a) {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool match(String s) => words.every(s.toLowerCase().contains);
    final out = <PaletteItem>[
      for (final it in paletteActions(m, a))
        if (match('${it.title} ${it.words}')) it,
    ];
    if (words.isEmpty) return out;
    // задачи: сначала открытые, ближайшие по дате
    final tasks = [for (final t in m.search(q)) t].take(8);
    for (final t in tasks) {
      final d = tryIso(t['date']);
      out.add(PaletteItem('${t['text']}', (c) => a.openCard(c, t['id'] as String),
          hint: t['done'] == true ? 'сделана' : (d == null ? (gtdLists[t['list']] ?? '') : shortDate(d, m.today)),
          icon: t['done'] == true ? Icons.check_circle_outline : Icons.circle_outlined));
    }
    for (final n in m.notes(query: q).take(5)) {
      out.add(PaletteItem(noteTitle(n), (c) => a.openNotes(c, n['id'] as String), hint: 'заметка', icon: Icons.sticky_note_2_outlined));
    }
    out.add(PaletteItem('Добавить задачу «$q»', (_) => m.addTask(q), hint: dateTitle(m.selected, m.today).toLowerCase(), icon: Icons.add, words: ''));
    return out;
  }

  void _run(BuildContext context, PaletteItem it) {
    final nav = Navigator.of(context);
    nav.pop();
    it.run(nav.context); // окно палитры уже закрыто — новое окно открываем из окна панели
  }

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final items = _items(sc.m, sc.actions);
    if (sel >= items.length) sel = items.isEmpty ? 0 : items.length - 1;

    void move(int d) {
      if (items.isEmpty) return;
      setState(() => sel = (sel + d) % items.length);
      const rowH = 38.0;
      final top = sel * rowH;
      if (scroll.hasClients) {
        final view = scroll.position.viewportDimension;
        if (top < scroll.offset) scroll.jumpTo(top);
        if (top + rowH > scroll.offset + view) scroll.jumpTo(top + rowH - view);
      }
    }

    return Dialog(
      backgroundColor: C.bg,
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(10, 40, 10, 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 460),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
            const SingleActivator(LogicalKeyboardKey.tab): () => move(1),
          },
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: TextField(
                autofocus: true,
                style: T.norm,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 16, color: C.muted),
                  hintText: 'Действие, задача или заметка…',
                ),
                onChanged: (v) => setState(() {
                  q = v;
                  sel = 0;
                }),
                onSubmitted: (_) {
                  if (items.isNotEmpty) _run(context, items[sel]);
                },
              ),
            ),
            Flexible(
              child: ListView.builder(
                controller: scroll,
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                itemCount: items.length,
                itemExtent: 38,
                itemBuilder: (_, i) {
                  final it = items[i];
                  return InkWell(
                    onTap: () => _run(context, it),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(color: i == sel ? C.selected : null, borderRadius: BorderRadius.circular(6)),
                      child: Row(children: [
                        Icon(it.icon, size: 15, color: i == sel ? C.accent : C.muted),
                        const SizedBox(width: 10),
                        Expanded(child: Text(it.title, style: T.norm, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        if (it.hint.isNotEmpty) Text(it.hint, style: T.tiny),
                      ]),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Text('↑↓ — выбрать, Enter — выполнить, Esc — закрыть', style: T.tiny.copyWith(color: C.faint)),
            ),
          ]),
        ),
      ),
    );
  }
}
