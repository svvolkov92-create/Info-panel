import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/core.dart';
import '../core/model.dart';
import '../core/notes.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

String _when(String? stamp, DateTime today) {
  final d = DateTime.tryParse('${stamp ?? ''}'.replaceFirst(' ', 'T'));
  if (d == null) return '';
  final day = dayOnly(d);
  if (day == today) return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  return shortDate(day, today);
}

// ===================== просмотр заметки =====================

/// Заметка в режиме чтения: заголовки, чек-листы (щёлкаются), списки, ссылки, #метки, [[ссылки на заметки]].
class NoteView extends StatefulWidget {
  const NoteView({super.key, required this.note, required this.onOpenNote, this.onTag, this.maxLines});
  final Json note;
  final void Function(String id) onOpenNote;
  final void Function(String tag)? onTag;
  final int? maxLines; // для превью: сколько строк показать

  @override
  State<NoteView> createState() => _NoteViewState();
}

class _NoteViewState extends State<NoteView> {
  final _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _taps) {
      r.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer _tap(VoidCallback f) {
    final r = TapGestureRecognizer()..onTap = f;
    _taps.add(r);
    return r;
  }

  /// Ссылки, метки и [[заметки]] внутри строки.
  List<InlineSpan> _inline(String text, TextStyle base) {
    final sc = Scope.of(context);
    final m = sc.m;
    final re = RegExp('${noteLinkRe.pattern}|${linkRe.pattern}|${noteTagRe.pattern}', unicode: true);
    final out = <InlineSpan>[];
    var pos = 0;
    for (final x in re.allMatches(text)) {
      if (x.start > pos) out.add(TextSpan(text: text.substring(pos, x.start)));
      final s = x[0]!;
      if (s.startsWith('[[')) {
        final target = m.noteByTitle(s.substring(2, s.length - 2));
        out.add(TextSpan(
          text: s.substring(2, s.length - 2),
          style: base.copyWith(
              color: target == null ? C.faint : C.accent,
              decoration: TextDecoration.underline,
              decorationStyle: target == null ? TextDecorationStyle.dotted : TextDecorationStyle.solid,
              decorationColor: target == null ? C.faint : C.accent),
          recognizer: _tap(() {
            if (target != null) {
              widget.onOpenNote(target['id'] as String);
            } else {
              // заметки ещё нет — создаём её с этим названием, как в Obsidian
              widget.onOpenNote(m.addNote(s.substring(2, s.length - 2)));
            }
          }),
        ));
      } else if (s.trimLeft().startsWith('#')) {
        final tag = s.trim().substring(1).toLowerCase();
        out.add(TextSpan(
          text: s,
          style: base.copyWith(color: tagColor(tag)),
          recognizer: widget.onTag == null ? null : _tap(() => widget.onTag!(tag)),
        ));
      } else {
        out.add(TextSpan(
          text: short(s.replaceAll('"', ''), 60),
          style: base.copyWith(color: C.accent, decoration: TextDecoration.underline, decorationColor: C.accent),
          recognizer: _tap(() => sc.actions.openTarget(s)),
        ));
      }
      pos = x.end;
    }
    if (pos < text.length) out.add(TextSpan(text: text.substring(pos)));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
    final m = Scope.of(context).m;
    final id = widget.note['id'] as String;
    var lines = '${widget.note['text'] ?? ''}'.split('\n');
    final limit = widget.maxLines;
    if (limit != null) lines = lines.take(limit).toList();
    final rows = <Widget>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final check = checkState(line);
      final heading = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(line);
      if (check != null) {
        rows.add(InkWell(
          onTap: () => m.toggleNoteCheck(id, i),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 1, right: 6),
                child: Icon(check ? Icons.check_box : Icons.check_box_outline_blank, size: 15, color: check ? C.ok : C.muted),
              ),
              Expanded(
                child: Text.rich(TextSpan(
                  style: T.norm.copyWith(color: check ? C.muted : C.fg, decoration: check ? TextDecoration.lineThrough : null),
                  children: _inline(checkText(line), T.norm),
                )),
              ),
            ]),
          ),
        ));
      } else if (heading != null) {
        final level = heading[1]!.length;
        rows.add(Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6, bottom: 2),
          child: Text.rich(TextSpan(
            style: T.title.copyWith(fontSize: level == 1 ? 17 : (level == 2 ? 15 : 13)),
            children: _inline(heading[2]!, T.title),
          )),
        ));
      } else if (RegExp(r'^\s*[-*•]\s+').hasMatch(line)) {
        rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(left: 4, right: 8), child: Text('•', style: T.norm.copyWith(color: C.muted))),
          Expanded(child: Text.rich(TextSpan(style: T.norm, children: _inline(line.replaceFirst(RegExp(r'^\s*[-*•]\s+'), ''), T.norm)))),
        ]));
      } else if (line.trim().isEmpty) {
        rows.add(const SizedBox(height: 8));
      } else {
        rows.add(Text.rich(TextSpan(style: i == 0 && limit == null ? T.title.copyWith(fontSize: 17) : T.norm, children: _inline(line, T.norm))));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

// ===================== редактор =====================

/// Одна заметка: чтение или правка, панель действий, обратные ссылки.
class NoteEditor extends StatefulWidget {
  const NoteEditor(
      {super.key, required this.id, required this.onOpenNote, this.onTag, this.onBack, this.startEditing = false, this.sticker = false});
  final String id;
  final void Function(String? id) onOpenNote;
  final void Function(String tag)? onTag;
  final VoidCallback? onBack;
  final bool startEditing;

  /// Заметка в своём окне-стикере на рабочем столе.
  final bool sticker;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  final ctl = TextEditingController();
  final focus = FocusNode();
  Timer? _save;
  late bool editing = widget.startEditing;
  PanelModel? _m;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_m == null) {
      _m = Scope.of(context).m;
      ctl.text = '${_m!.findNote(widget.id)?['text'] ?? ''}';
      if (editing) WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
    }
  }

  void _flush() {
    if (_save?.isActive == true) {
      _save!.cancel();
      _m?.updateNote(widget.id, ctl.text); // несохранённое не теряем при переходе к другой заметке
    }
  }

  @override
  void dispose() {
    _flush();
    ctl.dispose();
    focus.dispose();
    super.dispose();
  }

  void _setEditing(bool v) {
    _flush();
    if (!v) _m?.updateNote(widget.id, ctl.text);
    if (v) ctl.text = '${_m?.findNote(widget.id)?['text'] ?? ''}';
    setState(() => editing = v);
    if (v) WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final n = m.findNote(widget.id);
    if (n == null) return Center(child: Text('Заметка удалена', style: T.small.copyWith(color: C.faint)));
    final trashed = n['trashed'] != null;
    final text = '${n['text']}';
    final (done, total) = checkProgress(text);
    final open = total - done;
    final words = RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text).length;
    final back = m.backlinks(widget.id);

    final bar = Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (widget.onBack != null) IconBtn(Icons.arrow_back, 'К списку', () {
        _flush();
        widget.onBack!();
      }),
      if (trashed) ...[
        Text('В корзине', style: T.small.copyWith(color: C.warn)),
        const SizedBox(width: 8),
        Btn('Восстановить', () => m.restoreNote(widget.id)),
        Btn('Удалить навсегда', () async {
          if (await confirmDialog(context, 'Удалить заметку навсегда?', '«${noteTitle(n)}»', yes: 'Удалить')) {
            m.deleteNoteForever(widget.id);
            widget.onOpenNote(null);
          }
        }, color: C.danger),
      ] else ...[
        Pill(editing ? 'Готово' : 'Править', editing, () => _setEditing(!editing)),
        IconBtn(n['pinned'] == true ? Icons.push_pin : Icons.push_pin_outlined,
            n['pinned'] == true ? 'Открепить' : 'Закрепить сверху', () => m.togglePinNote(widget.id),
            color: n['pinned'] == true ? C.accent : C.muted),
        if (!widget.sticker && Scope.of(context).actions.canDetach)
          m.isDetached(stickerKey(widget.id))
              ? IconBtn(Icons.sticky_note_2, 'Стикер на рабочем столе — убрать', () => Scope.of(context).actions.attachBlock(stickerKey(widget.id)),
                  color: C.accent)
              : IconBtn(Icons.sticky_note_2_outlined, 'Стикером на рабочий стол', () {
                  _flush();
                  Scope.of(context).actions.detachBlock(stickerKey(widget.id));
                }),
        if (open > 0)
          Btn('Пункты → задачи ($open)', () {
            _flush();
            final k = m.noteToTasks(widget.id);
            m.flash('Задач на ${dateTitle(m.selected, m.today).toLowerCase()}: $k', 'ok');
          }, size: 11),
        IconBtn(Icons.delete_outline, 'В корзину', () {
          _flush();
          m.trashNote(widget.id);
          widget.onOpenNote(null);
        }),
      ],
    ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      bar,
      const SizedBox(height: 6),
      Expanded(
        child: editing && !trashed
            ? TextField(
                controller: ctl,
                focusNode: focus,
                expands: true,
                maxLines: null,
                minLines: null,
                textAlignVertical: TextAlignVertical.top,
                style: T.norm.copyWith(height: 1.45),
                decoration: const InputDecoration(
                  hintText: 'Первая строка — заголовок.\n#метка · [ ] пункт чек-листа · - список · # Подзаголовок · [[Другая заметка]]',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onChanged: (_) {
                  _save?.cancel();
                  _save = Timer(const Duration(milliseconds: 700), () => m.updateNote(widget.id, ctl.text));
                },
              )
            : GestureDetector(
                onDoubleTap: trashed ? null : () => _setEditing(true),
                child: Scrollbar(
                  child: SingleChildScrollView(
                    child: text.trim().isEmpty
                        ? Text('Пустая заметка. «Править» или двойной щелчок — начать писать.', style: T.small.copyWith(color: C.faint))
                        : NoteView(note: n, onOpenNote: (id) => widget.onOpenNote(id), onTag: widget.onTag),
                  ),
                ),
              ),
      ),
      const SizedBox(height: 4),
      Wrap(spacing: 10, children: [
        Text('изменена ${_when(n['updated'] as String?, m.today)}', style: T.tiny.copyWith(color: C.faint)),
        Text('слов: $words', style: T.tiny.copyWith(color: C.faint)),
        if (total > 0) Text('пункты $done из $total', style: T.tiny.copyWith(color: open == 0 ? C.ok : C.faint)),
        if (back.isNotEmpty) ...[
          Text('ссылаются:', style: T.tiny.copyWith(color: C.faint)),
          for (final b in back.take(5))
            InkWell(
              onTap: () {
                _flush();
                widget.onOpenNote(b['id'] as String);
              },
              child: Text(short(noteTitle(b), 24), style: T.tiny.copyWith(color: C.accent)),
            ),
        ],
      ]),
    ]);
  }
}

// ===================== список заметок =====================

class NoteTile extends StatelessWidget {
  const NoteTile({super.key, required this.n, required this.selected, required this.onTap});
  final Json n;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    // превью без разметки: пункты, списки, [[ссылки]] — просто текстом
    final body = noteBody(n)
        .split('\n')
        .map((l) => checkState(l) == null ? l.replaceFirst(RegExp(r'^\s*([-*•]|#{1,3})\s+'), '') : checkText(l))
        .where((l) => l.trim().isNotEmpty)
        .join(' · ')
        .replaceAllMapped(noteLinkRe, (x) => x[1]!);
    final (done, total) = checkProgress('${n['text']}');
    return InkWell(
      onTap: onTap,
      hoverColor: C.hover,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(color: selected ? C.selected : null, borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (n['pinned'] == true) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 12, color: C.accent)),
            Expanded(child: Text(noteTitle(n), style: T.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text(_when(n['updated'] as String?, m.today), style: T.tiny.copyWith(color: C.faint)),
          ]),
          if (body.isNotEmpty || total > 0)
            Text(
              '${total > 0 ? '✓ $done/$total  ' : ''}$body',
              style: T.tiny,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ]),
      ),
    );
  }
}

/// Менеджер заметок: метки слева, список, справа заметка. Узкое окно — список или заметка.
class NotesManager extends StatefulWidget {
  const NotesManager({super.key, this.initial});
  final String? initial;

  @override
  State<NotesManager> createState() => _NotesManagerState();
}

class _NotesManagerState extends State<NotesManager> {
  String? tag;
  bool trash = false;
  String query = '';
  late String? current = widget.initial;
  bool fresh = false; // только что созданная — открыть сразу на правку

  void _open(String? id, {bool edit = false}) => setState(() {
        current = id;
        fresh = edit;
      });

  void _create(PanelModel m) {
    final id = m.addNote(tag == null ? '' : '\n#$tag');
    setState(() {
      trash = false;
      query = '';
    });
    _open(id, edit: true);
  }

  @override
  Widget build(BuildContext context) {
    final m = Scope.of(context).m;
    final list = m.notes(tag: tag, query: query, trash: trash);
    final tags = m.noteTagCounts();
    final trashCount = m.notes(trash: true).length;
    final wide = MediaQuery.sizeOf(context).width >= 860;

    Widget side(String label, bool sel, VoidCallback onTap, {int? count, Color? color}) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          hoverColor: C.hover,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(color: sel ? C.selected : null, borderRadius: BorderRadius.circular(6)),
            child: Row(children: [
              Expanded(child: Text(label, style: T.small.copyWith(color: color ?? (sel ? C.fg : C.muted)), overflow: TextOverflow.ellipsis)),
              if (count != null) Text('$count', style: T.tiny),
            ]),
          ),
        );

    final filters = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      side('Все заметки', tag == null && !trash, () => setState(() {
            tag = null;
            trash = false;
          }), count: m.notes().length),
      if (tags.isNotEmpty) const SectionLabel('Метки'),
      for (final e in tags.entries)
        side('#${e.key}', tag == e.key && !trash, () => setState(() {
              tag = e.key;
              trash = false;
            }), count: e.value, color: tagColor(e.key)),
      const SizedBox(height: 8),
      side('Корзина', trash, () => setState(() {
            trash = true;
            tag = null;
          }), count: trashCount == 0 ? null : trashCount),
    ]);

    final listPane = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Field(hint: 'Поиск по заметкам', onChanged: (v) => setState(() => query = v), clearOnSubmit: false),
        ),
        const SizedBox(width: 4),
        if (!trash) IconBtn(Icons.add, 'Новая заметка (Ctrl+N)', () => _create(m), color: C.accent),
      ]),
      if (!wide)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(children: [
            Pill('Все', tag == null && !trash, () => setState(() {
                  tag = null;
                  trash = false;
                })),
            for (final e in tags.entries)
              Pill('#${e.key}', tag == e.key, () => setState(() {
                    tag = tag == e.key ? null : e.key;
                    trash = false;
                  }), color: tagColor(e.key)),
            if (trashCount > 0) Pill('Корзина $trashCount', trash, () => setState(() => trash = !trash), color: C.warn),
          ]),
        ),
      if (trash && list.isNotEmpty)
        Align(
          alignment: Alignment.centerRight,
          child: Btn('Очистить корзину', () async {
            if (await confirmDialog(context, 'Очистить корзину?', 'Заметок: ${list.length}. Вернуть их будет нельзя.', yes: 'Очистить')) {
              m.emptyNoteTrash();
              _open(null);
            }
          }, color: C.danger, size: 11),
        ),
      const SizedBox(height: 4),
      Expanded(
        child: list.isEmpty
            ? Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  trash
                      ? 'Корзина пуста. Удалённые заметки хранятся здесь 30 дней.'
                      : query.isNotEmpty
                          ? 'Ничего не нашлось.'
                          : 'Заметок пока нет. «+» — новая заметка.',
                  style: T.small.copyWith(color: C.faint),
                ),
              )
            : ListView(children: [
                for (final n in list) NoteTile(n: n, selected: n['id'] == current, onTap: () => _open(n['id'] as String)),
              ]),
      ),
    ]);

    // в широком окне сразу открыта первая заметка списка
    if (wide && (current == null || m.findNote(current) == null) && list.isNotEmpty) current = list.first['id'] as String;
    final editor = current == null || m.findNote(current) == null
        ? Center(child: Text('Выберите заметку слева или создайте новую', style: T.small.copyWith(color: C.faint)))
        : NoteEditor(
            key: ValueKey(current),
            id: current!,
            startEditing: fresh,
            onOpenNote: (id) => _open(id),
            onTag: (t) => setState(() {
              tag = t;
              trash = false;
            }),
            onBack: wide ? null : () => _open(null),
          );

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => _create(m)},
      child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: 170, child: SingleChildScrollView(child: filters)),
              const SizedBox(width: 10),
              SizedBox(width: 270, child: listPane),
              const SizedBox(width: 14),
              Expanded(child: editor),
            ])
          : (current != null && m.findNote(current) != null ? editor : listPane),
    );
  }
}

/// Окно заметок для режима виджета.
class NotesWindow extends StatelessWidget {
  const NotesWindow({super.key, this.initial});
  final String? initial;

  @override
  Widget build(BuildContext context) {
    final h = math.min(MediaQuery.sizeOf(context).height - 20, 760.0);
    return Dialog(
      backgroundColor: C.bg,
      insetPadding: const EdgeInsets.all(10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: SizedBox(
        width: 980,
        height: h,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Заметки', style: T.title.copyWith(fontSize: 15))),
              IconBtn(Icons.close, 'Закрыть (Esc)', () => Navigator.pop(context)),
            ]),
            const SizedBox(height: 4),
            Expanded(child: NotesManager(initial: initial)),
          ]),
        ),
      ),
    );
  }
}

// ===================== блок панели =====================

/// Блок «Заметки»: быстрая новая заметка, закреплённые и последние.
class NotesBlock extends StatelessWidget {
  const NotesBlock({super.key});

  @override
  Widget build(BuildContext context) {
    final sc = Scope.of(context);
    final m = sc.m;
    final all = m.notes();
    final pinned = all.where((n) => n['pinned'] == true).toList();
    final recent = all.where((n) => n['pinned'] != true).take(math.max(0, 5 - pinned.length).clamp(2, 5)).toList();
    Widget item(Json n) {
      final (done, total) = checkProgress('${n['text']}');
      return InkWell(
        onTap: () => sc.actions.openNotes(context, n['id'] as String),
        hoverColor: C.hover,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Icon(n['pinned'] == true ? Icons.push_pin : Icons.notes, size: 12, color: n['pinned'] == true ? C.accent : C.faint),
            const SizedBox(width: 6),
            Expanded(child: Text(noteTitle(n), style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (total > 0) Text(' $done/$total', style: T.tiny.copyWith(color: done == total ? C.ok : C.muted)),
          ]),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 6),
      Field(
        hint: 'Новая заметка и Enter',
        style: T.small,
        onSubmit: (v) {
          if (v.trim().isNotEmpty) m.addNote(v.trim());
        },
      ),
      const SizedBox(height: 4),
      // закреплённая заметка показывается целиком (несколько строк) — как раньше один блокнот
      for (final n in pinned.take(1))
        Container(
          padding: const EdgeInsets.all(6),
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(color: C.hover.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(4)),
          child: NoteView(note: n, maxLines: 8, onOpenNote: (id) => sc.actions.openNotes(context, id)),
        ),
      for (final n in pinned.skip(1)) item(n),
      for (final n in recent) item(n),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn(all.isEmpty ? 'Открыть заметки' : 'Все заметки (${all.length})', () => sc.actions.openNotes(context, null), size: 11, pad: 0),
      ),
    ]);
  }
}
