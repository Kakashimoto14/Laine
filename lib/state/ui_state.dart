import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppTab { today, calendar, insights, you }

/// The selected bottom-bar tab. Tabs live in an IndexedStack, so switching never rebuilds
/// the vault snapshot or loses scroll positions.
final tabProvider = NotifierProvider<TabNotifier, AppTab>(TabNotifier.new);

class TabNotifier extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.today;

  void go(AppTab tab) => state = tab;
}
