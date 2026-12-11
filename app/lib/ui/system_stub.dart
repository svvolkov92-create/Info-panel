import '../core/model.dart';
import 'desktop.dart';

class SystemIntegration {
  SystemIntegration(this.m, this.desk);
  final PanelModel m;
  final DesktopWindow? desk;
  void Function(String id)? onOpenTask;
  void Function()? onSettings;
  void Function()? onNewTask;
  Future<String> updateTray({int? force}) async => 'нет трея';

  Future<void> init() async {}
  Future<void> notify(Notice n) async {}
  void dispose() {}
}
