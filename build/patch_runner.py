"""Регистрирует плагины в окнах откреплённых блоков (desktop_multi_window).

flutter create генерирует windows/runner/flutter_window.cpp; добавляем include и колбэк,
который вызывает RegisterPlugins для каждого нового окна.
"""
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8").read()
inc = '#include "flutter/generated_plugin_registrant.h"'
reg = "  RegisterPlugins(flutter_controller_->engine());"
if "DesktopMultiWindowSetWindowCreatedCallback" not in src:
    assert inc in src and reg in src, "flutter_window.cpp: unexpected template"
    src = src.replace(inc, inc + '\n#include "desktop_multi_window/desktop_multi_window_plugin.h"', 1)
    src = src.replace(reg, reg + """
  DesktopMultiWindowSetWindowCreatedCallback([](void *controller) {
    auto *flutter_view_controller =
        reinterpret_cast<flutter::FlutterViewController *>(controller);
    RegisterPlugins(flutter_view_controller->engine());
  });""", 1)
    open(path, "w", encoding="utf-8").write(src)

# Impeller + несколько движков (окна блоков) роняли flutter_windows.dll — рисуем через Skia.
def no_impeller(path, anchor):
    try:
        src = open(path, encoding="utf-8").read()
    except FileNotFoundError:
        print("skip", path)
        return
    line = "set_impeller_switch(flutter::ImpellerSwitch::Disabled)"
    if line in src:
        return
    assert anchor in src, path + ": anchor not found"
    src = src.replace(anchor, anchor + "\n  project." + line + ";", 1)
    open(path, "w", encoding="utf-8").write(src)
    print("impeller off:", path)

import os
if len(sys.argv) > 2:
    no_impeller(sys.argv[2], 'flutter::DartProject project(L"data");')
if len(sys.argv) > 3:
    plugin = os.path.realpath(sys.argv[3])
    no_impeller(plugin, 'flutter::DartProject project(L"data");')

print("runner patched")
