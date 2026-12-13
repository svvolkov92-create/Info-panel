import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';

bool _ready = false;

/// Подключение к DWM; вызывать до показа окна.
Future<void> initBackdrop() async {
  if (!Platform.isWindows) return;
  try {
    await Window.initialize();
    _ready = true;
  } catch (_) {
    _ready = false;
  }
}

/// Номер сборки Windows: 22000 и выше — Windows 11 (слюда), 17134 и выше — акрил.
int windowsBuild() {
  if (!Platform.isWindows) return 0;
  final m = RegExp(r'Build (\d+)').firstMatch(Platform.operatingSystemVersion);
  return int.tryParse(m?[1] ?? '') ?? 0;
}

/// kind: 'acrylic' | 'mica' | другое — выключить. false — эффект не включился.
Future<bool> setBackdrop(String kind, {required Color tint, required bool dark}) async {
  if (!_ready) return false;
  final effect = switch (kind) {
    'acrylic' => WindowEffect.acrylic,
    'mica' => WindowEffect.mica,
    'transparent' => WindowEffect.transparent,
    _ => WindowEffect.disabled,
  };
  await Window.setEffect(effect: effect, color: tint, dark: dark);
  return effect != WindowEffect.disabled;
}
