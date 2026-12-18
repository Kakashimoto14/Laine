// v0.7.1 accessibility checks, run on every build. These use Flutter's own guideline
// matchers (Android 48 dp tap targets, labelled tap targets, WCAG text contrast) and large
// system text. They test the rendered widget tree in the test engine, not a phone with
// TalkBack: real screen-reader testing still has to be done on a device.
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/ui/shell.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

const _tabs = ['nav-today', 'nav-calendar', 'nav-insights', 'nav-you'];

void main() {
  for (final dusk in [false, true]) {
    final theme = dusk ? 'Dusk' : 'Dawn';
    for (final tab in _tabs) {
      testWidgets('$theme · $tab: tap targets are 48 dp, labelled, and text has enough contrast', (tester) async {
        final sem = tester.ensureSemantics();
        await pumpShell(tester, regularSnapshot(), dusk: dusk);
        if (tab != 'nav-today') {
          await tester.tap(find.byKey(ValueKey(tab)));
          await tester.pumpAndSettle();
        }
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        sem.dispose();
      });
    }
  }

  for (final scale in [1.3, 2.0]) {
    testWidgets('Large system text (${(scale * 100).round()}%): every tab lays out with no overflow', (tester) async {
      await pumpShell(tester, regularSnapshot(), textScale: scale, size: const Size(393, 873));
      for (final tab in _tabs) {
        await tester.tap(find.byKey(ValueKey(tab)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$tab at $scale×');
      }
      expect(find.byType(HomeShell), findsOneWidget);
    });
  }
}
