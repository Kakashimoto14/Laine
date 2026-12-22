// v0.7.1 accessibility checks, run on every build. These use Flutter's own guideline
// matchers (Android 48 dp tap targets, labelled tap targets, WCAG text contrast) and large
// system text. They test the rendered widget tree in the test engine, not a phone with
// TalkBack: real screen-reader testing still has to be done on a device.
import 'package:flutter/rendering.dart' show RenderParagraph;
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
        // The seven days of the week strip share one row on Today, so each is about 40 × 84 dp:
        // over WCAG 2.2 AA (24), under Android's 48. Up to v0.8.0 this check skipped them,
        // because they exposed no tap action. v090_a11y_test holds everything else on Today to 48.
        final target = tab == 'nav-today'
            ? const MinimumTapTargetGuideline(size: Size(39, 48), link: 'https://www.w3.org/TR/WCAG22/#target-size-minimum')
            : androidTapTargetGuideline;
        await expectLater(tester, meetsGuideline(target));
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

  testWidgets('200% text: week-strip and calendar dates stay whole inside their circles', (tester) async {
    await pumpShell(tester, regularSnapshot(), textScale: 2.0, size: const Size(393, 873));
    final digits = RegExp(r'^\d{1,2}$');
    bool isDate(Widget w) => w is Text && w.data != null && digits.hasMatch(w.data!);
    for (var i = 0; i < 7; i++) {
      final t = find.descendant(of: find.byKey(ValueKey('week-day-$i')), matching: find.byWidgetPredicate(isDate));
      expect(t, findsOneWidget);
      final r = tester.getRect(t);
      final rp = tester.renderObject<RenderParagraph>(t);
      expect(rp.textSize.height, lessThanOrEqualTo(rp.size.height + 0.5), reason: 'week day $i text not cut off');
      // On a Redmi at 200% text, "15" wrapped inside the 32 px circle and showed as "1".
      expect(r.height, lessThanOrEqualTo(32.5), reason: 'week day $i is one line inside its circle');
      expect(r.width, lessThanOrEqualTo(32.5), reason: 'week day $i fits its circle');
    }
    await tester.tap(find.byKey(const ValueKey('nav-calendar')));
    await tester.pumpAndSettle();
    final cells = find.byWidgetPredicate((w) => w.key is ValueKey<String> && RegExp(r'^cal-\d+$').hasMatch((w.key! as ValueKey<String>).value));
    expect(cells, findsWidgets);
    for (final e in cells.evaluate().take(42)) {
      final t = find.descendant(of: find.byWidget(e.widget), matching: find.byWidgetPredicate(isDate));
      if (t.evaluate().isEmpty) continue;
      final r = tester.getRect(t.first);
      final rp = tester.renderObject<RenderParagraph>(t.first);
      expect(rp.textSize.height, lessThanOrEqualTo(rp.size.height + 0.5), reason: '${e.widget.key} text not cut off');
      expect(r.height, lessThanOrEqualTo(36.5), reason: '${e.widget.key} date is one line inside its circle');
    }
  });
}
