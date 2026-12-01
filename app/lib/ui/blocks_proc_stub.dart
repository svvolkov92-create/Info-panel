import 'package:flutter/widgets.dart';

import '../core/model.dart';
import 'desktop.dart';

class BlockWindows {
  BlockWindows(this.m);
  final PanelModel m;
  bool trace = false;
  bool smokeChild = false;
  bool get ready => false;
  void start() {}
  void killAll() {}
  final Map<String, Future<int>> exits = {};
}

Future<bool> runBlockProcessIfAny(List<String> args, Widget Function(PanelModel m, DesktopWindow desk) app) async => false;
