import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/core.dart';
import 'theme.dart';

/// Текстовая кнопка панели: цветная надпись, подсветка при наведении.
class Btn extends StatelessWidget {
  const Btn(this.label, this.onTap, {super.key, Color? color, this.size = 12, this.bold = false, this.pad = 6}) : _color = color;
  final String label;
  final VoidCallback? onTap;
  final Color? _color;
  Color get color => _color ?? C.accent;
  final double size;
  final bool bold;
  final double pad;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      hoverColor: C.hover,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: pad, vertical: 2),
        child: Text(label,
            style: TextStyle(color: onTap == null ? C.faint : color, fontSize: size, fontWeight: bold ? FontWeight.w600 : null)),
      ),
    );
  }
}

class IconBtn extends StatelessWidget {
  const IconBtn(this.icon, this.tip, this.onTap, {super.key, Color? color, this.size = 16}) : _color = color;
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final Color? _color;
  Color get color => _color ?? C.muted;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        hoverColor: C.hover,
        child: Padding(padding: const EdgeInsets.all(3), child: Icon(icon, size: size, color: color)),
      ),
    );
  }
}

/// Переключатель-«фишка», как chip() в карточке задачи Python-версии.
class Pill extends StatelessWidget {
  const Pill(this.label, this.selected, this.onTap, {super.key, Color? color}) : _color = color;
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? _color;
  Color get color => _color ?? C.accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4, bottom: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: selected ? mix(C.card, color, 0.45) : C.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? color : C.faint.withValues(alpha: 0.6)),
          ),
          child: Text(label, style: TextStyle(fontSize: 12, color: selected ? C.fg : C.muted)),
        ),
      ),
    );
  }
}

/// Однострочное поле: Enter — отправить, Ctrl+V со списком — каждая строка отдельно.
class Field extends StatefulWidget {
  const Field({
    super.key,
    required this.hint,
    this.onSubmit,
    this.onSubmitOk,
    this.onPasteLines,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.onChanged,
    this.suffix,
    this.style,
    this.clearOnSubmit = true,
    this.onEscape,
    this.suggest,
  });

  final String hint;
  final void Function(String)? onSubmit;

  /// Вместо onSubmit: возвращает true, если строка принята. Иначе текст остаётся в поле для исправления.
  final bool Function(String)? onSubmitOk;
  final void Function(List<String>)? onPasteLines;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final void Function(String)? onChanged;
  final Widget? suffix;
  final TextStyle? style;
  final bool clearOnSubmit;
  final VoidCallback? onEscape;

  /// Подсказки для слова под курсором, начинающегося с # или @ (метки и контексты).
  final List<String> Function(String word)? suggest;

  @override
  State<Field> createState() => _FieldState();
}

class _FieldState extends State<Field> {
  late final TextEditingController ctl = widget.controller ?? TextEditingController();
  late final FocusNode node = widget.focusNode ?? FocusNode();
  List<String> hints = const [];
  int hintAt = 0;
  String? dismissed; // слово, для которого подсказки закрыли по Esc

  @override
  void initState() {
    super.initState();
    ctl.addListener(_updateHints);
    // клавиши подсказок ловим на самом поле — раньше, чем их заберёт обход фокуса (Tab)
    if (widget.focusNode == null) node.onKeyEvent = (_, e) => _hintKey(e) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _hintKey(KeyEvent e) {
    if (hints.isEmpty || e is KeyUpEvent) return false;
    final k = e.logicalKey;
    final mods = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isAltPressed || HardwareKeyboard.instance.isShiftPressed;
    if (mods) return false;
    if (k == LogicalKeyboardKey.tab || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _accept();
    } else if (k == LogicalKeyboardKey.arrowDown) {
      setState(() => hintAt = (hintAt + 1) % hints.length);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      setState(() => hintAt = (hintAt - 1) % hints.length);
    } else if (k == LogicalKeyboardKey.escape) {
      setState(() {
        dismissed = _word()?.$2;
        hints = const [];
      });
    } else {
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    ctl.removeListener(_updateHints);
    if (widget.controller == null) ctl.dispose();
    if (widget.focusNode == null) node.dispose();
    super.dispose();
  }

  static final _wordRe = RegExp(r'(^|\s)([#@][^\s#@]*)$');

  /// Слово с # или @ прямо перед курсором: (начало, слово).
  (int, String)? _word() {
    final v = ctl.value;
    if (!v.selection.isValid || !v.selection.isCollapsed) return null;
    final before = v.text.substring(0, v.selection.baseOffset.clamp(0, v.text.length));
    final mt = _wordRe.firstMatch(before);
    if (mt == null) return null;
    return (before.length - mt[2]!.length, mt[2]!);
  }

  void _updateHints() {
    if (widget.suggest == null) return;
    final w = _word();
    final next = w == null || w.$2 == dismissed ? const <String>[] : widget.suggest!(w.$2);
    if (listEquals(next, hints)) return;
    setState(() {
      hints = next;
      hintAt = 0;
    });
  }

  void _accept([int? i]) {
    final w = _word();
    if (w == null || hints.isEmpty) return;
    final pick = hints[i ?? hintAt];
    final v = ctl.value;
    final end = v.selection.baseOffset;
    final rest = v.text.substring(end);
    final ins = rest.startsWith(' ') ? pick : '$pick ';
    final nt = v.text.replaceRange(w.$1, end, ins);
    ctl.value = TextEditingValue(text: nt, selection: TextSelection.collapsed(offset: w.$1 + ins.length));
    widget.onChanged?.call(nt);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    final lines = pastedLines(text);
    if (widget.onPasteLines != null && lines.length > 1) {
      widget.onPasteLines!(lines);
      return;
    }
    final one = text.replaceAll(RegExp(r'[\r\n]+'), ' ');
    final v = ctl.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    final nt = v.text.replaceRange(sel.start, sel.end, one);
    ctl.value = TextEditingValue(text: nt, selection: TextSelection.collapsed(offset: sel.start + one.length));
    widget.onChanged?.call(nt);
  }

  @override
  Widget build(BuildContext context) {
    final open = hints.isNotEmpty;
    final field = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): _paste,
        const SingleActivator(LogicalKeyboardKey.insert, shift: true): _paste,
        if (!open && widget.onEscape != null)
          const SingleActivator(LogicalKeyboardKey.escape): widget.onEscape!,
      },
      child: TextField(
        controller: ctl,
        focusNode: node,
        autofocus: widget.autofocus,
        style: widget.style ?? T.norm,
        onChanged: widget.onChanged,
        // фокус остаётся в поле: задачи можно вводить подряд, нажимая Enter
        onEditingComplete: () {},
        onSubmitted: (v) {
          var ok = true;
          if (widget.onSubmitOk != null) {
            ok = widget.onSubmitOk!(v);
          } else {
            widget.onSubmit?.call(v);
          }
          if (ok && widget.clearOnSubmit) {
            ctl.clear();
            widget.onChanged?.call('');
          }
        },
        decoration: InputDecoration(hintText: widget.hint, suffixIcon: widget.suffix,
            suffixIconConstraints: const BoxConstraints(minWidth: 24, minHeight: 24)),
      ),
    );
    if (!open) return field;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      field,
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Wrap(spacing: 4, runSpacing: 3, children: [
          for (var i = 0; i < hints.length; i++)
            InkWell(
              onTap: () => _accept(i),
              borderRadius: BorderRadius.circular(4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: i == hintAt ? C.selected : null,
                  border: Border.all(color: i == hintAt ? C.accent : C.faint),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(hints[i], style: T.tiny.copyWith(color: i == hintAt ? C.fg : C.muted)),
              ),
            ),
          Text('Tab — вставить', style: T.tiny.copyWith(color: C.faint)),
        ]),
      ),
    ]);
  }
}

/// Окно с полями ввода. ok возвращает текст ошибки или null — тогда окно закрывается.
Future<void> inputDialog(BuildContext context, String title, String hint, List<(String, String)> fields,
    String? Function(List<String>) ok, {String okText = 'Применить'}) {
  final ctls = [for (final f in fields) TextEditingController(text: f.$2)];
  String? error;
  return showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
      void submit() {
        final e = ok([for (final c in ctls) c.text.trim()]);
        if (e == null) {
          Navigator.pop(ctx);
        } else {
          setSt(() => error = e);
        }
      }

      return AlertDialog(
        backgroundColor: C.bg,
        title: Text(title, style: T.title.copyWith(fontSize: 15)),
        content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(hint, style: T.small.copyWith(color: C.muted)),
            const SizedBox(height: 10),
            for (var i = 0; i < fields.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  if (fields.length > 1) SizedBox(width: 150, child: Text(fields[i].$1, style: T.small)),
                  Expanded(
                    child: TextField(
                      controller: ctls[i],
                      autofocus: i == 0,
                      style: T.norm,
                      onSubmitted: (_) => submit(),
                      decoration: InputDecoration(hintText: fields.length == 1 ? fields[i].$1 : null),
                    ),
                  ),
                ]),
              ),
            if (error != null) Text(error!, style: T.small.copyWith(color: C.danger)),
          ]),
        ),
        actions: [
          Btn('Отмена', () => Navigator.pop(ctx), color: C.muted, size: 13),
          Btn(okText, submit, size: 13, bold: true),
        ],
      );
    }),
  );
}

/// Во всех диалогах одинаково: Enter — главное действие (кнопка справа), Esc — закрыть.
class EnterToSubmit extends StatelessWidget {
  const EnterToSubmit({super.key, required this.onEnter, required this.child});
  final VoidCallback onEnter;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter): onEnter,
          const SingleActivator(LogicalKeyboardKey.numpadEnter): onEnter,
        },
        child: Focus(autofocus: true, child: child),
      );
}

/// Подтверждение действия; возвращает true, если согласились.
Future<bool> confirmDialog(BuildContext context, String title, String text, {String yes = 'Да'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => EnterToSubmit(onEnter: () => Navigator.pop(ctx, true), child: AlertDialog(
      backgroundColor: C.bg,
      title: Text(title, style: T.title.copyWith(fontSize: 15)),
      content: Text(text, style: T.small),
      actions: [
        Btn('Отмена', () => Navigator.pop(ctx, false), color: C.muted, size: 13),
        Btn(yes, () => Navigator.pop(ctx, true), size: 13, bold: true),
      ],
    )),
  );
  return r == true;
}

/// Заголовок раздела в окнах.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(text, style: T.tiny));
}
