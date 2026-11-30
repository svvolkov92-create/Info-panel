// Фон окна «акрил / слюда» есть только в Windows; в браузере — заглушка.
export 'backdrop_stub.dart' if (dart.library.io) 'backdrop_io.dart';
