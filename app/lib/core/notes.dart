import 'core.dart';
import 'model.dart';

/// Заметки: список записей. Первая строка — заголовок, #метки берутся прямо из текста,
/// «[ ] пункт» — чек-лист, [[Название]] — ссылка на другую заметку.
/// Хранятся в data['note_list'], в истории отмены задач не участвуют.
final noteTagRe = RegExp(r'(?<![\S])#([\p{L}\p{N}_-]+)', unicode: true);
final noteLinkRe = RegExp(r'\[\[([^\[\]\n]+)\]\]');
final _checkRe = RegExp(r'^(\s*(?:[-*]\s+)?)\[( |x|X|х|Х)\]\s?');

/// Ключ окна-стикера заметки среди откреплённых окон.
String stickerKey(String noteId) => 'note:$noteId';
String? stickerNote(String key) => key.startsWith('note:') ? key.substring(5) : null;

String noteTitle(Json n) {
  for (final l in '${n['text'] ?? ''}'.split('\n')) {
    final t = l.replaceFirst(RegExp(r'^#+\s+'), '').trim();
    if (t.isNotEmpty) return t;
  }
  return 'Без названия';
}

/// Текст без первой строки-заголовка — для превью в списке.
String noteBody(Json n) {
  final lines = '${n['text'] ?? ''}'.split('\n');
  final i = lines.indexWhere((l) => l.trim().isNotEmpty);
  return i < 0 ? '' : lines.skip(i + 1).join('\n').trim();
}

List<String> noteTags(String text) {
  final out = <String>[];
  for (final m in noteTagRe.allMatches(text)) {
    final g = m[1]!.toLowerCase();
    if (!out.contains(g)) out.add(g);
  }
  return out;
}

/// Пункт чек-листа в строке: null — строка не пункт, иначе отмечен ли.
bool? checkState(String line) {
  final m = _checkRe.firstMatch(line);
  if (m == null) return null;
  return m[2] != ' ';
}

String checkText(String line) => line.replaceFirst(_checkRe, '').trim();

(int, int) checkProgress(String text) {
  var done = 0, total = 0;
  for (final l in text.split('\n')) {
    final c = checkState(l);
    if (c == null) continue;
    total++;
    if (c) done++;
  }
  return (done, total);
}

extension NotesModel on PanelModel {
  List get _list => (data['note_list'] as List?) ?? (data['note_list'] = []);

  List<Json> get allNotes => [for (final n in _list) n as Json];

  /// Перенос старой единственной заметки и чистка корзины старше 30 дней — при загрузке.
  void migrateNotes() {
    if (data['note_list'] is! List) {
      data['note_list'] = [];
      final old = '${data['notes'] ?? ''}'.trim();
      if (old.isNotEmpty) {
        final now = nowStr(clockNow());
        _list.add(<String, dynamic>{
          'id': newId(), 'text': old.startsWith('Заметки') ? old : 'Заметки\n$old',
          'pinned': true, 'created': now, 'updated': now,
        });
      }
    }
    data['note_list'] = [
      for (final n in _list)
        if (n is Map && n['id'] is String) <String, dynamic>{...n.cast<String, dynamic>(), 'text': '${n['text'] ?? ''}'},
    ];
    final cutoff = iso(addDays(today, -30));
    _list.removeWhere((n) => n['trashed'] is String && (n['trashed'] as String).compareTo(cutoff) < 0);
  }

  Json? findNote(String? id) => id == null ? null : allNotes.where((n) => n['id'] == id).firstOrNull;

  /// Заметки по порядку: закреплённые сверху, затем по времени правки.
  List<Json> notes({String? tag, String query = '', bool trash = false}) {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final found = [
      for (final n in allNotes)
        if ((n['trashed'] != null) == trash &&
            (tag == null || noteTags('${n['text']}').contains(tag)) &&
            words.every('${n['text']}'.toLowerCase().contains))
          n,
    ];
    return stableSorted(found, (a, b) {
      if (!trash && (a['pinned'] == true) != (b['pinned'] == true)) return a['pinned'] == true ? -1 : 1;
      return '${b['updated'] ?? ''}'.compareTo('${a['updated'] ?? ''}');
    });
  }

  /// Метки всех заметок (не из корзины) и сколько заметок у каждой.
  Map<String, int> noteTagCounts() {
    final out = <String, int>{};
    for (final n in notes()) {
      for (final g in noteTags('${n['text']}')) {
        out[g] = (out[g] ?? 0) + 1;
      }
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  String addNote([String text = '']) {
    final now = nowStr(clockNow());
    final n = <String, dynamic>{'id': newId(), 'text': text, 'created': now, 'updated': now};
    _list.add(n);
    touch();
    return n['id'] as String;
  }

  void updateNote(String id, String text) {
    final n = findNote(id);
    if (n == null || n['text'] == text) return;
    n['text'] = text;
    n['updated'] = nowStr(clockNow());
    touch();
  }

  void togglePinNote(String id) {
    final n = findNote(id);
    if (n == null) return;
    if (n['pinned'] == true) {
      n.remove('pinned');
    } else {
      n['pinned'] = true;
    }
    touch();
  }

  /// Пустую заметку удаляем сразу, остальные — в корзину на 30 дней.
  void trashNote(String id) {
    final n = findNote(id);
    if (n == null) return;
    if ('${n['text']}'.trim().isEmpty) {
      _list.remove(n);
    } else {
      n['trashed'] = iso(today);
      n.remove('pinned');
    }
    touch();
  }

  void restoreNote(String id) {
    findNote(id)?.remove('trashed');
    touch();
  }

  void deleteNoteForever(String id) {
    _list.removeWhere((n) => n['id'] == id);
    touch();
  }

  void emptyNoteTrash() {
    _list.removeWhere((n) => n['trashed'] != null);
    touch();
  }

  /// Отметить пункт чек-листа в строке lineIndex.
  void toggleNoteCheck(String id, int lineIndex) {
    final n = findNote(id);
    if (n == null) return;
    final lines = '${n['text']}'.split('\n');
    if (lineIndex < 0 || lineIndex >= lines.length) return;
    final c = checkState(lines[lineIndex]);
    if (c == null) return;
    lines[lineIndex] = lines[lineIndex].replaceFirstMapped(_checkRe, (m) => '${m[1]}[${c ? ' ' : 'x'}] ');
    updateNote(id, lines.join('\n'));
  }

  /// Неотмеченные пункты чек-листа — задачами на выбранный день. Возвращает, сколько добавлено.
  int noteToTasks(String id) {
    final n = findNote(id);
    if (n == null) return 0;
    final items = [
      for (final l in '${n['text']}'.split('\n'))
        if (checkState(l) == false && checkText(l).isNotEmpty) checkText(l),
    ];
    if (items.isNotEmpty) addTasks(items);
    return items.length;
  }

  /// Заметка по заголовку для ссылки [[Название]] (без учёта регистра).
  Json? noteByTitle(String title) {
    final t = title.trim().toLowerCase();
    return notes().where((n) => noteTitle(n).toLowerCase() == t).firstOrNull;
  }

  /// Какие заметки ссылаются на эту.
  List<Json> backlinks(String id) {
    final n = findNote(id);
    if (n == null) return [];
    final title = noteTitle(n).toLowerCase();
    return [
      for (final o in notes())
        if (o['id'] != id && noteLinkRe.allMatches('${o['text']}').any((m) => m[1]!.trim().toLowerCase() == title)) o,
    ];
  }
}
