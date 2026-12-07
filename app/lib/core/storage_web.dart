/// В браузере (демо-страница) данные живут только в памяти.
class Storage {
  Storage({String? dirPath});

  static const bool persistent = false;

  String? corrupt;
  String? restored;
  bool blocked = false;

  Map<String, dynamic>? read() => null;

  bool write(Map<String, dynamic> d) => true;

  final _archive = <dynamic>[];
  List<dynamic> readArchive() => _archive;
  bool appendArchive(List<dynamic> items) {
    _archive.addAll(items);
    return true;
  }

  void logError(String text) {}

  String get logPath => '';
  String get dataDir => '';

  Future<String?> fetchText(String url, {bool utf8Text = false}) async => null;

  void openExternal(String target) {}

  Future<void> relaunch() async {}

  static String windowTitle = 'Информационная панель'; // у окна откреплённого блока — своё
  bool acquireSingleInstance({bool wait = false}) => true;
  bool activateExisting() => false;

  List<String> systemSounds() => [];
  void playSound(String file) {}
  bool ctrlPressed() => false;
  bool autostartEnabled() => false;
  void setAutostart(bool on) {}

  bool embedInDesktop() => false;
  void setCaptionButtons(bool show) {}
  String? lastWritten;
  String? lastSynced;
  bool get customDir => false;
  String? setDataDir(String? path) => 'В браузере недоступно';
  Map<String, dynamic> readLocal() => {};
  void writeLocal(Map<String, dynamic> v) {}
  List<dynamic> conflictCopies() => const [];
  String? readText() => null;
  Stream<void> dataChanges() => const Stream.empty();
  bool windowExists(String title) => false;
  bool processAlive(int processId) => true;
  Never terminate() => throw UnsupportedError('terminate');
  void releaseFromDesktop() {}

  Object pack(String s) => s;
  String unpack(Object o) => o as String;
}
