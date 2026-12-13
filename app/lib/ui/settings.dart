import 'package:flutter/material.dart';

import '../core/core.dart';
import '../core/model.dart';
import '../core/storage.dart';
import 'desktop.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// Все настройки в одном окне: вид, блоки, помодоро, планирование.
class SettingsDialog extends StatelessWidget {
  const SettingsDialog({super.key, this.desk});
  final DesktopWindow? desk;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Scope.of(context).m,
        builder: (context, _) => _SettingsFrame(sections: _sections(context)),
      );

  List<_Section> _sections(BuildContext context) {
    final m = Scope.of(context).m;
    final s = m.s;
    double numOf(String k, double d) => ((s[k] as num?) ?? d).toDouble();

    Widget slider(String label, double value, double min, double max, int div, String text, void Function(double) set) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [Expanded(child: Text(label, style: T.small)), Text(text, style: T.small.copyWith(color: C.muted))]),
            SliderTheme(
              data: const SliderThemeData(trackHeight: 3, overlayShape: RoundSliderOverlayShape(overlayRadius: 10)),
              child: Slider(value: value.clamp(min, max), min: min, max: max, divisions: div, onChanged: set),
            ),
          ],
        );

    Widget check(String label, String key, {bool def = true}) => InkWell(
          onTap: () => m.setSetting(key, (s[key] ?? def) != true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Icon((s[key] ?? def) == true ? Icons.check_box : Icons.check_box_outline_blank, size: 16,
                  color: (s[key] ?? def) == true ? C.accent : C.muted),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: T.small)),
            ]),
          ),
        );

    Widget stepper(String label, String key, int min, int max, {int step = 1, String unit = ''}) {
      final v = ((s[key] as num?) ?? min).toInt();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: T.small)),
          IconBtn(Icons.remove, 'Меньше', v - step >= min ? () => m.setPomoOrSetting(key, v - step) : null, size: 14),
          SizedBox(width: 44, child: Text('$v$unit', style: T.small, textAlign: TextAlign.center)),
          IconBtn(Icons.add, 'Больше', v + step <= max ? () => m.setPomoOrSetting(key, v + step) : null, size: 14),
        ]),
      );
    }

    final layer = '${s['ui_layer'] ?? 'normal'}';
    final sections = <_Section>[
      _Section('Вид', 'Вид', 'оформление тема виджет окно лента островки неделя стикер обои слой поверх ярлыки фон акрил слюда прозрачность масштаб компактно gtd шрифт отступ метки', [
        Text('Оформление', style: T.small),
        const SizedBox(height: 4),
        Wrap(children: [
          for (final e in palettes.entries) _ThemeChip(keyName: e.key, p: e.value, selected: C.name == e.key),
        ]),
        const SizedBox(height: 8),
        if (isDesktop) ...[
          Text('Как показывать панель', style: T.small),
          const SizedBox(height: 4),
          Wrap(children: [
            for (final e in uiModes.entries)
              Pill(e.value, (s['ui_mode'] ?? 'widget') == e.key, () => desk?.setMode(e.key)),
          ]),
          if (_modeHints[s['ui_mode'] ?? 'widget'] case final hint?) Text(hint, style: T.tiny.copyWith(color: C.muted)),
          if (s['ui_mode'] == 'ribbon')
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Дела без времени: ', style: T.small),
              Pill('в свободные окна', s['ribbon_loose'] != 'pocket', () => m.setSetting('ribbon_loose', 'gaps')),
              Pill('в карман', s['ribbon_loose'] == 'pocket', () => m.setSetting('ribbon_loose', 'pocket')),
            ]),
          Text('При переключении панель перезапустится. В любом виде правый щелчок открывает меню с выбором вида.', style: T.tiny.copyWith(color: C.faint)),
          const SizedBox(height: 8),
          Text('Где держать', style: T.small),
          const SizedBox(height: 4),
          Wrap(children: [
            Pill('Под ярлыками', layer == 'desktop', () => desk?.setLayer('desktop')),
            Pill('Под окнами', layer == 'bottom', () => desk?.setLayer('bottom')),
            Pill('Обычно', layer == 'normal', () => desk?.setLayer('normal')),
            Pill('Поверх всех окон', layer == 'top', () => desk?.setLayer('top')),
          ]),
          const SizedBox(height: 8),
          Text('Фон окна', style: T.small),
          const SizedBox(height: 4),
          Wrap(children: [
            Pill('Сплошной', '${s['ui_backdrop']}' == 'none' || s['ui_backdrop'] == null, () => desk?.setBackdropKind('none')),
            if (DesktopWindow.acrylicSupported)
              Pill('Акрил — размытие того, что за панелью', s['ui_backdrop'] == 'acrylic', () => desk?.setBackdropKind('acrylic')),
            if (DesktopWindow.micaSupported)
              Pill('Слюда — оттенок обоев', s['ui_backdrop'] == 'mica', () => desk?.setBackdropKind('mica')),
          ]),
          if (!DesktopWindow.micaSupported)
            Text('Слюда есть только в Windows 11${DesktopWindow.acrylicSupported ? '' : ', акрил — в Windows 10 начиная с версии 1803'}.',
                style: T.tiny.copyWith(color: C.faint)),
          if (desk?.backdropActive ?? false)
            slider('Плотность фона', numOf('ui_glass', 0.55), 0.1, 0.95, 17, '${(numOf('ui_glass', 0.55) * 100).round()} %',
                (v) => m.setSetting('ui_glass', (v * 20).round() / 20))
          else if (layer == 'desktop' && s['ui_backdrop'] != 'none' && s['ui_backdrop'] != null)
            Text('Под ярлыками акрил и слюда не работают — фон сплошной.', style: T.tiny.copyWith(color: C.faint))
          else
            slider('Непрозрачность', numOf('alpha', 1), 0.3, 1, 14, '${(numOf('alpha', 1) * 100).round()} %', (v) => desk?.setOpacity(v)),
        ],
        slider('Масштаб', numOf('ui_scale', 0.85), 0.6, 1.4, 16, '${(numOf('ui_scale', 0.85) * 100).round()} %',
            (v) => m.setSetting('ui_scale', (v * 20).round() / 20)),
        check('Компактно: меньше отступов', 'ui_compact'),
        check('Плашки меток над списком задач', 'tag_chips'),
        check('GTD: входящие, проекты, «жду» (в окне — колонка слева)', 'gtd'),
        slider('Шрифт задач', numOf('task_font', 10), 8, 16, 8, '${numOf('task_font', 10).round()}',
            (v) => m.setSetting('task_font', v.round())),
        slider('Отступ между задачами', numOf('task_gap', 1), 0, 8, 8, '${numOf('task_gap', 1).round()} px',
            (v) => m.setSetting('task_gap', v.round())),
      ]),
      _Section('Блоки', 'Блоки: видимость и порядок', 'блок скрыть показать порядок открепить рабочий стол ' + blockNames.values.join(' '), [
        for (final k in (s['order'] as List).cast<String>())
          Row(children: [
            InkWell(
              onTap: () => m.setBlockHidden(k, !(s['hidden_blocks'] as List).contains(k)),
              child: Icon(!(s['hidden_blocks'] as List).contains(k) ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 16, color: !(s['hidden_blocks'] as List).contains(k) ? C.accent : C.muted),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(blockNames[k] ?? k, style: T.small)),
            if (m.isDetached(k))
              Btn('на столе — вернуть', () => m.attachBlock(k), size: 11, pad: 4)
            else if (Scope.of(context).actions.canDetach)
              IconBtn(Icons.open_in_new, 'Открепить на рабочий стол', () => Scope.of(context).actions.detachBlock(k), size: 13),
            IconBtn(Icons.arrow_upward, 'Выше', () => m.moveBlock(k, -1), size: 13),
            IconBtn(Icons.arrow_downward, 'Ниже', () => m.moveBlock(k, 1), size: 13),
          ]),
      ]),
      _Section('Время', 'Помодоро', 'помидор работа перерыв длинный фокус', [
        stepper('Работа', 'work', 1, 180, unit: ' мин'),
        stepper('Перерыв', 'break', 1, 60, unit: ' мин'),
        stepper('Длинный перерыв', 'long', 1, 90, unit: ' мин'),
        stepper('Длинный после помидоров', 'cycle', 1, 12),
        check('Сразу начинать перерыв', 'auto_break', def: false),
        check('Режим фокуса во время работы', 'focus_mode'),
      ]),
      _Section('Время', 'Звуки помодоро', 'звук сигнал', [
        for (final (kind, label) in const [('work', 'Конец работы'), ('break', 'Конец перерыва')]) _soundRow(m, kind, label),
      ]),
      _Section('Время', 'Планирование', 'лимит сделать сейчас рабочих часов выходные производственный календарь праздники утренний разбор обзор недели', [
        stepper('Лимит «Сделать сейчас»', 'q1_limit', 1, 50),
        stepper('Рабочих часов в дне', 'day_hours', 1, 24),
        check('В выходные задачи последнего рабочего дня не переносятся', 'weekend_hold'),
        check('Производственный календарь РФ (праздники, переносы)', 'prod_cal'),
        check('Утренний разбор незакрытых задач', 'review'),
        check('Обзор недели по пятницам после 15:00', 'weekly_review'),
        check('Итог дня вечером', 'evening_review'),
        if (s['evening_review'] != false) stepper('Показывать итог дня с', 'evening_hour', 14, 23, unit: ' ч'),
      ]),
      _Section('Время', 'Календари по ссылке (встречи)', 'календарь ics встречи ссылка напоминать', [
        const _IcsSection(),
        stepper('Напоминать о встрече за, мин (0 — нет)', 'ics_remind', 0, 120),
      ]),
      if (isDesktop)
        _Section('Система', 'Система', 'сквозные клики автозапуск windows', [
        InkWell(
          onTap: () => desk?.setClickThrough(s['click_through'] != true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Icon(s['click_through'] == true ? Icons.check_box : Icons.check_box_outline_blank, size: 16,
                  color: s['click_through'] == true ? C.accent : C.muted),
              const SizedBox(width: 8),
              Expanded(child: Text('Сквозные клики: панель не мешает щёлкать по рабочему столу, нажимать — с зажатым Ctrl', style: T.small)),
            ]),
          ),
        ),
        _AutostartRow(),
        ]),
      if (Storage.persistent)
        _Section('Система', 'Данные', 'папка данные облако onedrive яндекс диск журнал ошибок архив', [
        Text('Папка: ${m.storage.dataDir}', style: T.tiny),
        if (m.storage.customDir)
          Text('Своё место окна и слой у каждого компьютера; задачи, заметки и настройки — общие.', style: T.tiny.copyWith(color: C.faint)),
        Wrap(spacing: 12, children: [
          Btn('Открыть папку с данными', () => m.storage.openExternal(m.storage.dataDir), pad: 0),
          if (isDesktop)
            Btn('Перенести в облачную папку…', () => inputDialog(
                  context,
                  'Папка для данных',
                  'Например, папка в OneDrive или на Яндекс Диске. Укажите её на каждом компьютере — '
                      'панели будут работать с одними данными и сливать изменения. Если в папке данных ещё нет, '
                      'туда скопируются нынешние. Панель перезапустится.',
                  [('Путь к папке', m.storage.customDir ? m.storage.dataDir : '')],
                  (v) {
                    final err = m.storage.setDataDir(v[0]);
                    if (err != null) return err;
                    m.flushSave();
                    desk?.restart();
                    return null;
                  },
                  okText: 'Перенести',
                ),
                pad: 0),
          if (isDesktop && m.storage.customDir)
            Btn('Вернуть стандартную', () {
              m.storage.setDataDir(null);
              desk?.restart();
            }, color: C.muted, pad: 0),
          Btn('Журнал ошибок', () => m.storage.openExternal(m.storage.logPath), color: C.muted),
        ]),
        const SizedBox(height: 4),
        Text('Архив: выполненные задачи старше 30 дней раз в месяц уходят в archive.json. '
            'Ищутся через поиск с галочкой «и в архиве». Перенесено всего: ${s['archive_count'] ?? 0}.',
            style: T.tiny),
        Btn('Архивировать сейчас', () {
          final before = m.tasks.length;
          m.archiveMonthly(force: true);
          m.flash('В архив: ${before - m.tasks.length}', 'ok');
        }, pad: 0),
        ]),
      _Section('Система', 'О программе', 'версия о программе', [
        Text('Информационная панель 2.0. Данные совместимы с прежней версией.', style: T.tiny),
        Text('Сегодня ${dayLong(m.today)} ${m.today.year}', style: T.tiny.copyWith(color: C.faint)),
      ]),
    ];
    return sections;
  }
}

const _modeHints = {
  'ribbon': 'Узкая лента дня у края экрана. Кнопка « сверху раскрывает обычную панель.',
  'islands': 'Часы и отдельные плашки: ближайшее, дела, помидор, заметка. Каждую можно перетащить или убрать.',
  'week': 'Семь столбиков недели и дела выбранного дня. Задачу можно перетащить на другой день.',
  'sticker': 'Жёлтый стикер с делами дня. Галочки ставятся щелчком.',
  'wallpaper': 'Часы и три дела прямо на обоях, без фона. Щелчки проходят на рабочий стол; с зажатым Ctrl — в панель.',
};

/// Раздел настроек: вкладка, заголовок и слова для поиска.
class _Section {
  const _Section(this.tab, this.title, this.words, this.body);
  final String tab;
  final String title;
  final String words;
  final List<Widget> body;

  bool matches(String q) => '$title $words'.toLowerCase().contains(q);
}

const _tabs = ['Вид', 'Блоки', 'Время', 'Система'];

/// Окно настроек: вкладки сверху и поиск по всем разделам.
class _SettingsFrame extends StatefulWidget {
  const _SettingsFrame({required this.sections});
  final List<_Section> sections;

  @override
  State<_SettingsFrame> createState() => _SettingsFrameState();
}

class _SettingsFrameState extends State<_SettingsFrame> {
  static String _lastTab = _tabs.first; // окно открывается на той вкладке, где его закрыли
  String tab = _lastTab;
  final query = TextEditingController();

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = query.text.trim().toLowerCase();
    final shown = [
      for (final sec in widget.sections)
        if (q.isEmpty ? sec.tab == tab : sec.matches(q)) sec,
    ];
    return Dialog(
      backgroundColor: C.bg,
      insetPadding: const EdgeInsets.all(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 780, minHeight: 420),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: Row(children: [
              Expanded(child: Text('Настройки', style: T.title.copyWith(fontSize: 16))),
              IconBtn(Icons.close, 'Закрыть (Esc)', () => Navigator.pop(context)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Field(
              controller: query,
              hint: 'Найти настройку…',
              clearOnSubmit: false,
              onChanged: (_) => setState(() {}),
              suffix: q.isEmpty ? null : IconBtn(Icons.close, 'Очистить', () => setState(query.clear), size: 14),
            ),
          ),
          if (q.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(children: [
                for (final t in _tabs)
                  if (widget.sections.any((sec) => sec.tab == t))
                    Pill(t, tab == t, () => setState(() => tab = _lastTab = t)),
              ]),
            ),
          Flexible(
            child: Scrollbar(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text('Ничего не нашлось. Попробуйте другое слово: «тема», «звук», «папка».',
                          style: T.small.copyWith(color: C.muted)),
                    ),
                  for (final sec in shown) ...[
                    SectionLabel(sec.title),
                    ...sec.body,
                  ],
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

Widget _soundRow(PanelModel m, String kind, String label) {
  final sounds = (m.s['sounds'] as Map?) ?? {};
  final cfg = (sounds[kind] as Map?) ?? {'file': 'default'};
  final cur = '${cfg['file'] ?? 'default'}';
  final files = m.storage.systemSounds();
  String nameOf(String path) {
    final n = path.split(RegExp(r'[\\/]')).last;
    return n.toLowerCase().endsWith('.wav') ? n.substring(0, n.length - 4) : n;
  }

  final items = <String>['default', 'none', ...files, if (cur != 'default' && cur != 'none' && !files.contains(cur)) cur];
  return Row(children: [
    SizedBox(width: 130, child: Text(label, style: T.small)),
    Expanded(
      child: DropdownButton<String>(
        value: cur,
        isExpanded: true,
        isDense: true,
        dropdownColor: C.card,
        items: [
          for (final f in items)
            DropdownMenuItem(
              value: f,
              child: Text(f == 'default' ? 'Системный звук' : f == 'none' ? 'Без звука' : nameOf(f), style: T.small, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          final all = Map<String, dynamic>.from(sounds);
          all[kind] = {...Map<String, dynamic>.from(cfg), 'file': v};
          m.setSetting('sounds', all);
        },
      ),
    ),
    IconBtn(Icons.play_arrow_rounded, 'Послушать', () => m.storage.playSound(cur), color: C.accent),
  ]);
}

class _AutostartRow extends StatefulWidget {
  @override
  State<_AutostartRow> createState() => _AutostartRowState();
}

class _AutostartRowState extends State<_AutostartRow> {
  bool? on;

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    on ??= m.storage.autostartEnabled();
    return InkWell(
      onTap: () {
        m.storage.setAutostart(!on!);
        setState(() => on = m.storage.autostartEnabled());
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(on! ? Icons.check_box : Icons.check_box_outline_blank, size: 16, color: on! ? C.accent : C.muted),
          const SizedBox(width: 8),
          Expanded(child: Text('Запускать вместе с Windows', style: T.small)),
        ]),
      ),
    );
  }
}

/// Выбор темы: образец фона, плашки и акцента, название.
class _ThemeChip extends StatelessWidget {
  const _ThemeChip({required this.keyName, required this.p, required this.selected});
  final String keyName;
  final Palette p;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 4),
      child: InkWell(
        onTap: () => m.setSetting('ui_theme', keyName),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
          decoration: BoxDecoration(
            color: p.bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? C.accent : C.faint, width: selected ? 2 : 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 26,
              height: 18,
              decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(p.cardRadius > 0 ? 3 : 0)),
              alignment: Alignment.center,
              child: Container(width: 8, height: 8, decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle)),
            ),
            const SizedBox(width: 8),
            Text(p.title, style: TextStyle(fontSize: 12, color: p.fg)),
          ]),
        ),
      ),
    );
  }
}

/// Подключённые календари: Google, Яндекс, Outlook — по секретной ссылке в формате ICS.
class _IcsSection extends StatelessWidget {
  const _IcsSection();

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final urls = m.icsUrls;
    final cache = m.icsCache;
    final errors = (cache['errors'] as Map?) ?? const {};
    final count = ((cache['items'] as List?) ?? const []).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Ссылка «в формате iCal» из настроек календаря. Встречи только показываются в панели, '
          'правятся в самом календаре. Обновляются раз в 30 минут.', style: T.tiny),
      const SizedBox(height: 4),
      for (var i = 0; i < urls.length; i++)
        Row(children: [
          Icon(errors.containsKey('$i') ? Icons.error_outline : Icons.event_outlined, size: 13,
              color: errors.containsKey('$i') ? C.danger : C.rest),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: errors.containsKey('$i') ? 'Не загрузился: ${errors['$i']}' : urls[i],
              child: Text(short(urls[i], 46), style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          IconBtn(Icons.close, 'Отключить календарь', () => m.removeIcs(i), size: 13),
        ]),
      Field(hint: 'Вставьте ссылку и Enter', style: T.small, onSubmit: (v) {
        if (v.trim().isNotEmpty) m.addIcs(v);
      }),
      if (urls.isNotEmpty)
        Row(children: [
          Expanded(
            child: Text(m.icsLoading ? 'Загружаю…' : 'Встреч: $count${cache['at'] != null ? ', обновлено ${'${cache['at']}'.split(' ').last.substring(0, 5)}' : ''}',
                style: T.tiny),
          ),
          Btn('Обновить', () => m.fetchIcs(force: true), size: 11, pad: 4),
        ]),
    ]);
  }
}
