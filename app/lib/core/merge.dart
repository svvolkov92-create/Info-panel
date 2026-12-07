/// Слияние данных, изменённых в двух местах: в этой копии программы и в файле на диске
/// (его записало окно блока или другой компьютер через облачную папку).
///
/// Трёхстороннее: base — что было при последнем чтении/записи, ours — сейчас в памяти,
/// theirs — сейчас на диске. Списки записей с полем id (задачи, заметки, проекты…) сливаются
/// по записям, словари — по ключам. Где обе стороны поменяли одно и то же по-разному, побеждает ours.
/// Без base (конфликтная копия облака) — объединение: ничего не теряется, удалённое может вернуться.
library;

const _absent = _Absent();

class _Absent {
  const _Absent();
}

bool deepEq(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !deepEq(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEq(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

bool _isIdList(Object? x) => x is List && x.isNotEmpty && x.every((e) => e is Map && e['id'] is String);

Object? _merge(Object? b, Object? o, Object? t) {
  if (deepEq(o, t)) return o;
  if (!identical(b, _absent) && deepEq(b, o)) return t; // поменяли только там
  if (!identical(b, _absent) && deepEq(b, t)) return o; // поменяли только здесь
  final base = identical(b, _absent) ? null : b;
  if (o is Map && t is Map && (base == null || base is Map)) {
    return _mergeMap(base as Map?, o, t, twoWay: identical(b, _absent));
  }
  if ((o is List && t is List) && (_isIdList(o) || _isIdList(t)) && (base == null || base is List)) {
    return _mergeById(base as List?, o, t, twoWay: identical(b, _absent));
  }
  return o; // настоящий конфликт — остаётся то, что сделано здесь
}

Map<String, dynamic> _mergeMap(Map? b, Map o, Map t, {required bool twoWay}) {
  final out = <String, dynamic>{};
  for (final k in {...o.keys, ...t.keys}) {
    final inO = o.containsKey(k), inT = t.containsKey(k);
    final inB = b != null && b.containsKey(k);
    if (inO && inT) {
      out['$k'] = _merge(twoWay ? _absent : (inB ? b[k] : null), o[k], t[k]);
    } else if (inO) {
      // там ключа нет: удалили там (было и у нас не менялось) — убираем, иначе оставляем наше
      if (!twoWay && inB && deepEq(b[k], o[k])) continue;
      out['$k'] = o[k];
    } else {
      if (!twoWay && inB && deepEq(b[k], t[k])) continue; // удалили здесь
      out['$k'] = t[k];
    }
  }
  return out;
}

List<dynamic> _mergeById(List? b, List o, List t, {required bool twoWay}) {
  Map<String, Map> byId(List? l) => {
        for (final e in l ?? const [])
          if (e is Map && e['id'] is String) e['id'] as String: e,
      };
  final bm = byId(b), om = byId(o), tm = byId(t);
  final out = <dynamic>[];
  final seen = <String>{};
  void put(String id) {
    if (!seen.add(id)) return;
    final inO = om.containsKey(id), inT = tm.containsKey(id), inB = bm.containsKey(id);
    if (inO && inT) {
      out.add(_merge(twoWay ? _absent : (inB ? bm[id] : null), om[id], tm[id]));
    } else if (inO) {
      if (!twoWay && inB && deepEq(bm[id], om[id])) return; // удалили там
      out.add(om[id]);
    } else if (inT) {
      if (!twoWay && inB && deepEq(bm[id], tm[id])) return; // удалили здесь
      out.add(tm[id]);
    }
  }

  for (final e in o) {
    if (e is Map && e['id'] is String) {
      put(e['id'] as String);
    } else {
      out.add(e);
    }
  }
  for (final e in t) {
    if (e is Map && e['id'] is String) put(e['id'] as String);
  }
  return out;
}

/// Слить данные. base == null — слияние двух копий без общего предка (конфликтная копия облака).
Map<String, dynamic> mergeData(Map<String, dynamic>? base, Map<String, dynamic> ours, Map<String, dynamic> theirs) =>
    _mergeMap(base, ours, theirs, twoWay: base == null);
