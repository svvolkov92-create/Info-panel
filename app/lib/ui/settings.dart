import 'package:flutter/material.dart';

import '../core/core.dart';
import '../core/model.dart';
import '../core/storage.dart';
import 'desktop.dart';
import 'modes.dart' show IslandView, modeView;
import 'panel.dart' show PanelView;
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// Все настройки в одном окне: вид, блоки, помодоро, планирование.
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, this.desk});
  final DesktopWindow? desk;

  /// Для тестов: показать выбор вида и вне ПК.
  @visibleForTesting
  static bool forceModes = false;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  /// Выбранный, но ещё не принятый вид панели: пока он есть, предпросмотр показывает его.
  final pendingMode = ValueNotifier<String?>(null);

  @override
  void dispose() {
    pendingMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Scope.of(context).m, pendingMode]),
        builder: (context, _) => _SettingsFrame(sections: _sections(context), pendingMode: pendingMode.value),
      );

  List<_Section> _sections(BuildContext context) {
    final m = Scope.of(context).m;
    final s = m.s;
    final desk = widget.desk;
    final curMode = '${s['ui_mode'] ?? 'widget'}';
    final pending = pendingMode.value;
    final chosenMode = pending ?? curMode;
    void acceptMode() {
      pendingMode.value = null;
      if (desk != null) {
        desk.setMode(chosenMode); // перезапуск в новом виде
      } else {
        m.setSetting('ui_mode', chosenMode);
      }
    }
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
      // ---- Оформление ----
      _Section('look', 'Тема', 'тема цвет оформление классическая уголёк', [
        Wrap(children: [
          for (final e in palettes.entries) _ThemeChip(keyName: e.key, p: e.value, selected: C.name == e.key),
        ]),
        const SizedBox(height: 8),
      ]),
      if (isDesktop)
        _Section('look', 'Фон и прозрачность', 'фон акрил слюда прозрачность непрозрачность плотность стекло', [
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
        ]),
      _Section('look', 'Размер и плотность', 'масштаб размер компактно отступ шрифт крупнее мельче', [
        slider('Масштаб', numOf('ui_scale', 0.85), 0.6, 1.4, 16, '${(numOf('ui_scale', 0.85) * 100).round()} %',
            (v) => m.setSetting('ui_scale', (v * 20).round() / 20)),
        check('Компактно: меньше отступов', 'ui_compact'),
        slider('Шрифт задач', numOf('task_font', 10), 8, 16, 8, '${numOf('task_font', 10).round()}',
            (v) => m.setSetting('task_font', v.round())),
        slider('Отступ между задачами', numOf('task_gap', 1), 0, 8, 8, '${numOf('task_gap', 1).round()} px',
            (v) => m.setSetting('task_gap', v.round())),
      ]),
      // ---- Вид и место на экране ----
      if (isDesktop || SettingsDialog.forceModes)
        _Section('place', 'Вид панели', 'вид виджет окно лента островки неделя стикер обои режим', [
          Wrap(children: [
            for (final e in uiModes.entries)
              // выбор только показывает вид в предпросмотре; включается он кнопкой «Принять»
              Pill(e.value, chosenMode == e.key, () => pendingMode.value = e.key == curMode ? null : e.key),
          ]),
          if (_modeHints[chosenMode] case final hint?) Text(hint, style: T.tiny.copyWith(color: C.muted)),
          if (chosenMode == 'ribbon')
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Дела без времени: ', style: T.small),
              Pill('в свободные окна', s['ribbon_loose'] != 'pocket', () => m.setSetting('ribbon_loose', 'gaps')),
              Pill('в карман', s['ribbon_loose'] == 'pocket', () => m.setSetting('ribbon_loose', 'pocket')),
            ]),
          if (pending != null) ...[
            const _InlineModePreview(),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text('Сейчас: «${uiModes[curMode] ?? curMode}». После «Принять» панель перезапустится в виде «${uiModes[pending]}».',
                    style: T.tiny.copyWith(color: C.muted)),
              ),
              Btn('Отмена', () => pendingMode.value = null, color: C.muted),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: acceptMode,
                style: FilledButton.styleFrom(backgroundColor: C.accent, visualDensity: VisualDensity.compact),
                child: const Text('Принять'),
              ),
            ]),
          ] else
            Text('Выбранный вид сначала появится в предпросмотре и включится кнопкой «Принять». В любом виде правый щелчок открывает меню с выбором вида.',
                style: T.tiny.copyWith(color: C.faint)),
          const SizedBox(height: 8),
        ]),
      if (isDesktop) ...[
        _Section('place', 'Где держать', 'слой поверх под окнами ярлыки сквозные щелчки клики мышь ctrl', [
          Wrap(children: [
            Pill('Под ярлыками', layer == 'desktop', () => desk?.setLayer('desktop')),
            Pill('Под окнами', layer == 'bottom', () => desk?.setLayer('bottom')),
            Pill('Обычно', layer == 'normal', () => desk?.setLayer('normal')),
            Pill('Поверх всех окон', layer == 'top', () => desk?.setLayer('top')),
          ]),
          const SizedBox(height: 8),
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
        ]),
      ],
      // ---- Блоки панели ----
      _Section('blocks', 'Блоки: видимость и порядок', 'блок скрыть показать порядок открепить рабочий стол ' + blockNames.values.join(' '), [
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
      _Section('blocks', 'Дополнительно', 'метки плашки фильтр gtd входящие проекты жду', [
        check('Плашки меток над списком задач', 'tag_chips'),
        check('GTD: входящие, проекты, «жду» (в окне — колонка слева)', 'gtd'),
      ]),
      // ---- Задачи и рабочий день ----
      _Section('day', 'Рабочий день', 'лимит сделать сейчас рабочих часов перегруз оценки', [
        stepper('Рабочих часов в дне', 'day_hours', 1, 24),
        stepper('Лимит «Сделать сейчас»', 'q1_limit', 1, 50),
      ]),
      _Section('day', 'Переносы и праздники', 'выходные перенос производственный календарь праздники', [
        check('В выходные задачи последнего рабочего дня не переносятся', 'weekend_hold'),
        check('Производственный календарь РФ (праздники, переносы)', 'prod_cal'),
      ]),
      // ---- Разборы и итоги ----
      _Section('reviews', 'Разборы и итоги', 'утренний разбор итог дня вечер обзор недели пятница', [
        check('Утренний разбор незакрытых задач', 'review'),
        check('Итог дня вечером', 'evening_review'),
        if (s['evening_review'] != false) stepper('Показывать итог дня с', 'evening_hour', 14, 23, unit: ' ч'),
        check('Обзор недели по пятницам после 15:00', 'weekly_review'),
      ]),
      // ---- Помидор ----
      _Section('pomo', 'Длительности и фокус', 'помидор работа перерыв длинный фокус помодоро', [
        stepper('Работа', 'work', 1, 180, unit: ' мин'),
        stepper('Перерыв', 'break', 1, 60, unit: ' мин'),
        stepper('Длинный перерыв', 'long', 1, 90, unit: ' мин'),
        stepper('Длинный после помидоров', 'cycle', 1, 12),
        check('Сразу начинать перерыв', 'auto_break', def: false),
        check('Режим фокуса во время работы', 'focus_mode'),
      ]),
      _Section('pomo', 'Звуки', 'звук сигнал громкость помидор', [
        for (final (kind, label) in const [('work', 'Конец работы'), ('break', 'Конец перерыва')]) _soundRow(m, kind, label),
      ]),
      // ---- Календари и встречи ----
      _Section('cal', 'Календари по ссылке', 'календарь ics встречи ссылка напоминать outlook google яндекс', [
        const _IcsSection(),
        stepper('Напоминать о встрече за, мин (0 — нет)', 'ics_remind', 0, 120),
      ]),
      // ---- Данные и система ----
      if (Storage.persistent)
        _Section('data', 'Данные', 'папка данные облако onedrive яндекс диск журнал ошибок архив', [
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
      if (isDesktop) _Section('data', 'Запуск', 'автозапуск windows запуск', [_AutostartRow()]),
      _Section('data', 'О программе', 'версия о программе', [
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

/// Раздел настроек: в каком блоке-теме, заголовок и слова для поиска.
class _Section {
  const _Section(this.topic, this.title, this.words, this.body);
  final String topic;
  final String title;
  final String words;
  final List<Widget> body;

  bool matches(String q) => '${_topicOf(topic).$2} $title $words'.toLowerCase().contains(q);
}

/// Восемь блоков-тем: всё, что можно настроить, разложено по ним.
/// (ключ, название, подпись, значок, номер цвета из палитры меток, видно ли изменение на панели)
const _topics = [
  ('look', 'Оформление', 'тема, фон, размер', Icons.palette_outlined, 0, true),
  ('place', 'Вид и место на экране', 'как и где стоит панель', Icons.desktop_windows_outlined, 4, true),
  ('blocks', 'Блоки панели', 'что показывать и в каком порядке', Icons.dashboard_outlined, 3, true),
  ('day', 'Задачи и рабочий день', 'сколько успеть, переносы', Icons.task_alt, 1, true),
  ('reviews', 'Разборы и итоги', 'утро, вечер, неделя', Icons.wb_sunny_outlined, 2, false),
  ('pomo', 'Помидор', 'длительности, звуки, фокус', Icons.timer_outlined, 6, true),
  ('cal', 'Календари и встречи', 'встречи по ссылке, напоминания', Icons.calendar_month_outlined, 7, false),
  ('data', 'Данные и система', 'где хранится, запуск, журнал', Icons.storage_outlined, 5, false),
];

(String, String, String, IconData, int, bool) _topicOf(String id) => _topics.firstWhere((t) => t.$1 == id);

Color _topicColor(int i) => C.tags[i % C.tags.length];

/// Окно настроек: слева блоки-темы, посередине настройки выбранного блока, справа — живая панель.
/// Поиск сверху ищет по всем блокам и показывает найденное с заголовками блоков.
class _SettingsFrame extends StatefulWidget {
  const _SettingsFrame({required this.sections, this.pendingMode});
  final List<_Section> sections;
  final String? pendingMode;

  @override
  State<_SettingsFrame> createState() => _SettingsFrameState();
}

class _SettingsFrameState extends State<_SettingsFrame> {
  static String _lastTopic = _topics.first.$1; // окно открывается на том блоке, где его закрыли
  String topic = _lastTopic;
  final query = TextEditingController();

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void _pick(String id) => setState(() {
        topic = _lastTopic = id;
        query.clear();
      });

  Widget _topicHeader((String, String, String, IconData, int, bool) t) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Row(children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: _topicColor(t.$5).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
            child: Icon(t.$4, size: 16, color: _topicColor(t.$5)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.$2, style: T.title.copyWith(fontSize: 15)),
              Text(t.$3, style: T.tiny),
            ]),
          ),
        ]),
      );

  Widget _nav(bool searching, {required bool row}) {
    Widget item((String, String, String, IconData, int, bool) t) {
      final on = !searching && t.$1 == topic;
      return InkWell(
        onTap: () => _pick(t.$1),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: on ? C.selected : null, borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: row ? MainAxisSize.min : MainAxisSize.max, children: [
            Icon(t.$4, size: 16, color: _topicColor(t.$5)),
            const SizedBox(width: 8),
            if (row) Text(t.$2, style: T.small.copyWith(color: on ? C.fg : C.muted)) else Expanded(child: Text(t.$2, style: T.small.copyWith(color: on ? C.fg : C.muted))),
          ]),
        ),
      );
    }

    final present = [for (final t in _topics) if (widget.sections.any((s) => s.topic == t.$1)) t];
    return row ? Wrap(spacing: 2, runSpacing: 2, children: [for (final t in present) item(t)]) : Column(children: [for (final t in present) item(t)]);
  }

  /// Уменьшенная настоящая панель: меняется сразу вместе с настройками.
  /// Выбранный, но не принятый вид показывается здесь же — вместо текущего.
  Widget _preview(bool affects) {
    final pending = widget.pendingMode;
    if (pending != null) {
      return Container(
        padding: const EdgeInsets.all(12),
        color: C.window,
        child: Column(children: [
          Expanded(child: _ModePreview(pending)),
          const SizedBox(height: 6),
          Text('так будет выглядеть «${uiModes[pending]}» — включится после «Принять»',
              style: T.tiny.copyWith(color: C.accent), textAlign: TextAlign.center),
        ]),
      );
    }
    return Container(
        padding: const EdgeInsets.all(12),
        color: C.window,
        child: Column(children: [
          Expanded(
            child: IgnorePointer(
              child: ExcludeFocus(
                // копия шириной с обычный виджет, высотой — сколько поместится в колонку
                child: LayoutBuilder(builder: (context, c) => FittedBox(
                  alignment: Alignment.topCenter,
                  child: Container(
                    width: 340,
                    height: 340 * c.maxHeight / c.maxWidth,
                    decoration: BoxDecoration(border: Border.all(color: C.faint.withValues(alpha: 0.5)), borderRadius: BorderRadius.circular(10)),
                    clipBehavior: Clip.antiAlias,
                    child: const PanelView(),
                  ),
                )),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(affects ? 'так панель выглядит сейчас — меняется сразу' : 'этот блок на вид панели не влияет',
              style: T.tiny.copyWith(color: C.faint), textAlign: TextAlign.center),
        ]),
      );
  }

  @override
  Widget build(BuildContext context) {
    final q = query.text.trim().toLowerCase();
    final searching = q.isNotEmpty;
    final cur = _topicOf(topic);
    final shown = [for (final sec in widget.sections) if (searching ? sec.matches(q) : sec.topic == topic) sec];
    final body = <Widget>[
      if (!searching) _topicHeader(cur),
      if (searching && shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text('Ничего не нашлось. Попробуйте другое слово: «тема», «звук», «папка».', style: T.small.copyWith(color: C.muted)),
        ),
      for (var i = 0; i < shown.length; i++) ...[
        // в поиске найденное разложено под заголовками своих блоков
        if (searching && (i == 0 || shown[i - 1].topic != shown[i].topic)) _topicHeader(_topicOf(shown[i].topic)),
        SectionLabel(shown[i].title),
        ...shown[i].body,
      ],
    ];
    final content = Scrollbar(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
      ),
    );
    return Dialog(
      backgroundColor: C.bg,
      insetPadding: const EdgeInsets.all(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 940, maxHeight: 780, minHeight: 460),
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 620, preview = c.maxWidth >= _previewWidth;
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Row(children: [
                Text('Настройки', style: T.title.copyWith(fontSize: 16)),
                const SizedBox(width: 16),
                Expanded(
                  child: Field(
                    controller: query,
                    hint: 'Найти настройку во всех блоках…',
                    clearOnSubmit: false,
                    onChanged: (_) => setState(() {}),
                    suffix: q.isEmpty ? null : IconBtn(Icons.close, 'Очистить', () => setState(query.clear), size: 14),
                  ),
                ),
                IconBtn(Icons.close, 'Закрыть (Esc)', () => Navigator.pop(context)),
              ]),
            ),
            Divider(height: 1, color: C.faint.withValues(alpha: 0.4)),
            if (!wide) Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 0), child: _nav(searching, row: true)),
            Flexible(
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SizedBox(width: 210, child: SingleChildScrollView(padding: const EdgeInsets.all(8), child: _nav(searching, row: false))),
                      VerticalDivider(width: 1, color: C.faint.withValues(alpha: 0.4)),
                      Expanded(child: content),
                      if (preview) ...[
                        VerticalDivider(width: 1, color: C.faint.withValues(alpha: 0.4)),
                        SizedBox(width: 250, child: _preview(searching || cur.$6 || widget.pendingMode != null)),
                      ],
                    ])
                  : content,
            ),
          ]);
        }),
      ),
    );
  }
}

/// С какой ширины окна настроек справа есть колонка предпросмотра.
const _previewWidth = 820.0;

/// Уменьшенная копия панели в выбранном виде — тем же кодом, что рисует настоящий вид.
class _ModePreview extends StatelessWidget {
  const _ModePreview(this.mode);
  final String mode;

  @override
  Widget build(BuildContext context) {
    final islands = mode == 'islands';
    // островки — столбик отдельных плашек: высота по содержимому
    final size = islands
        ? const Size(240, 0)
        : DesktopWindow.compactSize[mode] ?? (mode == 'window' ? const Size(980, 760) : const Size(340, 760));
    Widget view = islands
        ? Column(mainAxisSize: MainAxisSize.min, children: [
            for (final k in ['clock', ...islandKeys.keys])
              Padding(padding: const EdgeInsets.only(bottom: 6), child: IslandView(island: k)),
          ])
        : modeView(mode, null);
    if (mode == 'wallpaper') {
      // вид «обои» прозрачный — показываем его поверх условных обоев
      view = DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF2E4A62), Color(0xFF6B8F71)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
        child: view,
      );
    }
    return IgnorePointer(
      child: ExcludeFocus(
        child: FittedBox(
          alignment: Alignment.topCenter,
          child: Container(
            width: size.width,
            height: islands ? null : size.height,
            decoration: BoxDecoration(border: Border.all(color: C.accent.withValues(alpha: 0.6)), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: view,
          ),
        ),
      ),
    );
  }
}

/// Если окно настроек узкое и колонки предпросмотра нет — тот же предпросмотр прямо под выбором вида.
class _InlineModePreview extends StatelessWidget {
  const _InlineModePreview();

  @override
  Widget build(BuildContext context) {
    final frame = context.findAncestorWidgetOfExactType<_SettingsFrame>();
    final mode = frame?.pendingMode;
    // ширина диалога = ширина экрана минус поля (insetPadding 10 с каждой стороны), но не больше 940
    if (mode == null || MediaQuery.sizeOf(context).width - 20 >= _previewWidth) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(top: 6), child: SizedBox(height: 240, child: _ModePreview(mode)));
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
