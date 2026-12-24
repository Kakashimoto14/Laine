// v0.9.0 accessibility gate. Opens every main screen and sheet in Dawn and Dusk and checks
// what assistive technology and low-vision users depend on:
//   1. every enabled button exposes a tap action (TalkBack, Switch Access, Voice Access);
//   2. every tappable node has a label;
//   3. targets are 48 dp, or at least 40 × 48 dp inside date grids (WCAG 2.2 AA asks for 24);
//   4. every text colour on screen is one of the inks v090_design_test proves at 4.5:1
//      (Flutter's pixel sampler misreads short text in wide rows, so it is not used here);
//   5. nothing overflows at 200% system text.
// It runs in the test engine with real fonts. It does not replace TalkBack on a phone.
import 'dart:io';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/engine/catalog.dart' show LogCategory;
import 'package:laine/engine/models.dart';
import 'package:laine/engine/partner.dart';
import 'package:laine/state/partner_state.dart';
import 'package:laine/state/session.dart';
import 'package:laine/state/ui_state.dart';
import 'package:laine/state/update_state.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/flo_wizard.dart';
import 'package:laine/ui/library_screen.dart';
import 'package:laine/ui/lock_screen.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/onboarding.dart';
import 'package:laine/ui/partner_screens.dart';
import 'package:laine/ui/pattern_check_sheet.dart';
import 'package:laine/ui/pregnancy_tools.dart';
import 'package:laine/ui/report_sheet.dart';
import 'package:laine/ui/sheets.dart';
import 'package:laine/ui/shell.dart';
import 'package:laine/ui/symptom_history.dart';
import 'package:laine/ui/native.dart' show AppVersion;
import 'package:laine/ui/update_card.dart';
import 'package:laine/ui/visualizers.dart';
import 'package:laine/ui/widgets.dart';
import 'package:laine/ui/you_tab.dart';
import 'package:laine/update/update_manifest.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

class _LockedSession extends FakeSession {
  _LockedSession(super.initial);
  @override
  Future<Duration> pinLockoutRemaining() async => Duration.zero;
}

class _Viewer extends PartnerViewerNotifier {
  @override
  PartnerViewerState build() {
    final s = regularSnapshot(endOffset: 25);
    final m = TodayModel.from(s, today);
    final payload = buildPartnerPayload(
      PartnerSource(
        mode: LifeMode.cycling,
        today: today,
        prediction: m.prediction,
        starts: s.starts,
        isBleeding: s.isBleeding,
        todayLog: DayLog(day: today, symptoms: const ['Cramps', 'Irritable']),
        careSignal: CareSignal.comfortFood,
      ),
      const PartnerScopes(),
    );
    return PartnerViewerState(loaded: true, linked: true, view: PartnerView.fromPayload(payload), syncedAt: DateTime(2026, 12, 16, 9));
  }

  @override
  Future<void> refresh() async {}
}

/// One screen to check: a full page, or a sheet opened over the shell.
class _Screen {
  const _Screen(this.name, {this.home = const HomeShell(), this.open, this.pregnant = false, this.phase, this.loadsAssets = false, this.update, this.sample = false});
  final String name;

  /// Shows Today with the updater in this state.
  final UpdateState? update;
  final Widget home;
  final void Function(BuildContext context)? open;
  final bool pregnant;

  /// Looking around before setup (v0.13.0).
  final bool sample;
  final SessionPhase? phase;
  final bool loadsAssets;
}

void Function(BuildContext) _tab(AppTab t) => (c) => ProviderScope.containerOf(c).read(tabProvider.notifier).go(t);

final _update = UpdateManifest(
  versionName: '9.9.9',
  versionCode: 9000,
  apkUrl: latestApkUrl,
  sha256: 'a' * 64,
  sizeBytes: 38 * 1048576,
  notes: 'One clear change that is long enough to wrap on a small phone. · Another change.',
);
const _installed = AppVersion('0.12.0', 100);

class _FixedUpdate extends UpdateNotifier {
  _FixedUpdate(this.fixed);
  final UpdateState fixed;
  @override
  UpdateState build() => fixed;
  @override
  Future<void> autoCheck() async {}
}

final _screens = <_Screen>[
  _Screen('Calendar', open: _tab(AppTab.calendar)),
  _Screen('Insights', open: _tab(AppTab.insights)),
  _Screen('You', open: _tab(AppTab.you)),
  _Screen("What's new", open: showWhatsNew, loadsAssets: true),
  _Screen('Update available', update: UpdateState(status: UpdateStatus.available, version: _installed, manifest: _update)),
  _Screen('Update downloading', update: UpdateState(status: UpdateStatus.downloading, version: _installed, manifest: _update, received: 9000000, retrying: true)),
  _Screen('Update ready',
      update: UpdateState(status: UpdateStatus.ready, version: _installed, manifest: _update, message: 'Follow the steps from Android to finish.')),
  const _Screen('Just updated', update: UpdateState(status: UpdateStatus.upToDate, version: _installed, whatsNew: true)),
  const _Screen('Today'),
  const _Screen('Today, pregnant', pregnant: true),
  const _Screen('Lock', home: LockScreen(setup: false), phase: SessionPhase.locked),
  const _Screen('PIN setup', home: LockScreen(setup: true), phase: SessionPhase.setup),
  const _Screen('Welcome', home: OnboardingScreen(), phase: SessionPhase.setup),
  const _Screen('Sample, Today', sample: true),
  const _Screen('Sample, privacy', home: YouSectionScreen(section: YouSection.privacy), sample: true),
  const _Screen('Partner view', home: PartnerHome()),
  for (final s in YouSection.values) _Screen('You: ${s.name}', home: YouSectionScreen(section: s)),
  _Screen('Logger', open: (c) => showLogger(c, day: today)),
  _Screen('Logger, symptoms', open: (c) => showLogger(c, day: today, focus: LogCategory.sym)),
  _Screen('Symptom detail', open: (c) => showSymptomDetail(c, 'Headache', const SymptomDetail())),
  _Screen('Why sheet', open: showWhySheet),
  _Screen('Ask Laine', open: showAskSheet, loadsAssets: true),
  _Screen('Library', open: showLibrary, loadsAssets: true),
  _Screen('Report', open: showReportSheet),
  _Screen('Flo switch', open: showSwitchFromFlo),
  _Screen('Symptom history', open: showSymptomHistory),
  _Screen('Pattern check', open: showPatternCheck),
  _Screen('Privacy notice', open: showPrivacyNotice),
  _Screen('Decoy PIN', open: showDecoyPinSheet),
  _Screen('Change PIN', open: showChangePinSheet),
  _Screen('Time picker', open: (c) => showTimeSheet(c, 9 * 60)),
  _Screen('Cycle visual', open: (c) => showCycleVisualizer(c, day: 13, length: 28)),
  _Screen('Baby visual', open: (c) => showBabyVisualizer(c, week: 10), pregnant: true),
  _Screen('Weight', open: showWeightSheet, pregnant: true),
  _Screen('Contractions', open: showContractionTimer, pregnant: true),
  _Screen('Prenatal checklist', open: (c) => showPrenatalSheet(c, 10), pregnant: true),
];

Future<void> _pump(WidgetTester tester, _Screen s, {required bool dusk, double textScale = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 873);
  addTearDown(tester.view.reset);
  final snap = s.pregnant ? regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 70) : regularSnapshot();
  final state = s.sample
      ? SessionState(phase: SessionPhase.unlocked, sample: true, snapshot: snap, dusk: dusk, selected: today)
      : s.phase == null ? unlocked(snap, dusk: dusk) : SessionState(phase: s.phase!, dusk: dusk);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionProvider.overrideWith(() => _LockedSession(state)),
      todayProvider.overrideWithValue(today),
      if (s.update != null) updateProvider.overrideWith(() => _FixedUpdate(s.update!)),
      if (s.home is PartnerHome) partnerViewerProvider.overrideWith(_Viewer.new),
    ],
    child: MaterialApp(
      theme: LaineTheme.of(dusk: dusk),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => MediaQuery(
        // Reduced motion, so every frame checked is a settled one.
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: true),
        child: child!,
      ),
      home: s.home,
    ),
  ));
  await _settle(tester);
  if (s.update != null) {
    final card = find.byKey(ValueKey(s.update!.whatsNew ? 'whats-new-card' : 'update-card'));
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.descendant(of: find.byKey(const PageStorageKey('today-scroll')), matching: find.byType(Scrollable)).first);
    await _settle(tester);
  }
  if (s.open != null) {
    s.open!(tester.element(find.byType(HomeShell)));
    await _settle(tester);
    if (s.loadsAssets) {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }
}

/// Bounded pumping: a screen with a running timer must not hang the gate.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Date cells share one row of seven, so they may be narrower than 48 dp.
final _dateCell = RegExp(r'^((Mon|Tue|Wed|Thu|Fri|Sat|Sun) )?(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) \d|^(Previous|Next) week$');

List<String> _problems(WidgetTester tester) {
  final out = <String>[];
  void walk(SemanticsNode n) {
    n.visitChildren((k) {
      walk(k);
      return true;
    });
    if (n.isMergedIntoParent || n.isInvisible) return;
    final d = n.getSemanticsData();
    final f = d.flagsCollection;
    if (f.isHidden) return;
    final name = '"${d.label.isNotEmpty ? d.label : d.tooltip}"'.replaceAll('\n', ' ');
    final tappable = d.hasAction(SemanticsAction.tap);
    final off = f.isEnabled == Tristate.isFalse;
    if (f.isButton && !off && !tappable) out.add('$name is a button that cannot be pressed');
    if (!tappable || off || f.isTextField) return;
    if (d.label.trim().isEmpty && d.tooltip.trim().isEmpty && d.value.trim().isEmpty) out.add('tappable node ${n.rect.size} has no label');
    // A node cut by the edge of a scroll view reports only its visible part: skip it.
    final clip = n.parentPaintClipRect ?? n.parentSemanticsClipRect;
    if (clip != null) {
      final r = MatrixUtils.transformRect(n.transform ?? Matrix4.identity(), n.rect);
      if (r.left <= clip.left + .5 || r.right >= clip.right - .5 || r.top <= clip.top + .5 || r.bottom >= clip.bottom - .5) return;
    }
    final minWidth = _dateCell.hasMatch(d.label) ? 39.0 : 47.5;
    if (n.rect.width < minWidth || n.rect.height < 47.5) {
      out.add('$name target is ${n.rect.width.toStringAsFixed(0)} × ${n.rect.height.toStringAsFixed(0)}');
    }
  }

  walk(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

/// Text drawn in a colour outside the audited palette, for example one faded with an alpha.
List<String> _unapprovedInks(WidgetTester tester, LaineColors c) {
  final ok = {
    c.ink, c.mute, c.roseInk, c.sageInk, c.peachInk, c.mauveInk, c.onRose, c.onSage, c.predictedInk, c.bg, //
  }.map((x) => x.toARGB32()).toSet();
  final out = <String>{};
  for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
    p.text.visitChildren((span) {
      if (span is! TextSpan || (span.text ?? '').trim().isEmpty) return true;
      final color = (span.style ?? p.text.style)?.color;
      if (span.style?.fontFamily == 'MaterialIcons' || p.text.style?.fontFamily == 'MaterialIcons' || color == null) return true;
      if (!ok.contains(color.toARGB32())) out.add('"${span.text}" uses an unaudited colour #${color.toARGB32().toRadixString(16)}');
      return true;
    });
  }
  return out.toList();
}

void main() {
  setUpAll(() async {
    final root = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    for (final (family, files) in const [
      ('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']),
      ('MaterialIcons', ['MaterialIcons-Regular.otf']),
    ]) {
      final loader = FontLoader(family);
      for (final name in files) {
        final file = File('$root/bin/cache/artifacts/material_fonts/$name');
        if (file.existsSync()) loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      }
      await loader.load();
    }
    final figtree = FontLoader('Figtree');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      figtree.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Figtree-$w.ttf').readAsBytesSync())));
    }
    await figtree.load();
    final gabarito = FontLoader('Gabarito');
    for (final w in ['SemiBold', 'Bold', 'ExtraBold']) {
      gabarito.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Gabarito-$w.ttf').readAsBytesSync())));
    }
    await gabarito.load();
  });

  for (final s in _screens) {
    for (final dusk in [false, true]) {
      testWidgets('${s.name} (${dusk ? 'Dusk' : 'Dawn'}): buttons work with assistive tech, are labelled and big enough, text has contrast',
          (tester) async {
        final sem = tester.ensureSemantics();
        await _pump(tester, s, dusk: dusk);
        final problems = _problems(tester);
        problems.addAll(_unapprovedInks(tester, dusk ? LaineColors.dusk : LaineColors.dawn));
        expect(tester.takeException(), isNull);
        expect(problems, isEmpty, reason: '${s.name}\n${problems.join('\n')}');
        await tester.pumpWidget(const SizedBox());
        sem.dispose();
      });
    }

    testWidgets('${s.name}: no overflow at 200% text', (tester) async {
      await _pump(tester, s, dusk: false, textScale: 2);
      expect(tester.takeException(), isNull, reason: s.name);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the gate itself catches a button that hides its tap action, a small target and a faded text', (tester) async {
    final sem = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      theme: LaineTheme.of(dusk: false),
      home: Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Semantics(button: true, label: 'Broken', excludeSemantics: true, child: GestureDetector(onTap: () {}, child: const SizedBox(width: 60, height: 60))),
            Semantics(button: true, label: 'Tiny', onTap: () {}, child: const SizedBox(width: 20, height: 20)),
            Text('Faded', style: TextStyle(color: LaineColors.dawn.mute.withValues(alpha: 0.4))),
          ]),
        ),
      ),
    ));
    expect(_problems(tester), [contains('"Broken" is a button that cannot be pressed'), contains('"Tiny" target is 20 × 20')]);
    expect(_unapprovedInks(tester, LaineColors.dawn), [contains('"Faded"')]);
    sem.dispose();
  });

  testWidgets('a PIN can be typed with assistive tech alone, and progress is spoken without the digits', (tester) async {
    final sem = tester.ensureSemantics();
    await _pump(tester, _screens.firstWhere((s) => s.name == 'PIN setup'), dusk: false);
    for (final d in ['2', '4', '6']) {
      tester.semantics.tap(find.semantics.byLabel(d));
      await _settle(tester);
    }
    expect(find.bySemanticsLabel('3 of 6 digits entered'), findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel('Delete digit'));
    await _settle(tester);
    expect(find.bySemanticsLabel('2 of 6 digits entered'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    sem.dispose();
  });

  testWidgets('a tappable card is one keyboard stop with a visible ring, and Enter opens it', (tester) async {
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      theme: LaineTheme.of(dusk: false),
      home: Scaffold(body: Column(children: [LaineCard(onTap: () => opened++, child: const Text('One')), PillButton(label: 'Two', onPressed: () => opened += 10)])),
    ));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 11, reason: 'the next Tab reaches the next control');
  });
}
