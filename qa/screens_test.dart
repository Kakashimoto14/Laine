// Visual QA renders, not a regression test. Run with:
//   flutter test qa/screens_test.dart --update-goldens
// CI renders these on every feature-branch push and publishes the PNGs to the qa/screens
// branch so the rendered UI can be inspected. They are drawn by Flutter's engine in the
// test environment with the real Roboto and Material Icons fonts, at a Redmi Note 14 Pro
// 5G-class size (393 × 873 dp). This is not on-device testing.
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/database.dart' show openSampleDatabase;
import 'package:laine/data/repository.dart';
import 'package:laine/engine/catalog.dart' show LogCategory;
import 'package:laine/engine/models.dart';
import 'package:laine/engine/partner.dart';
import 'package:laine/state/partner_state.dart';
import 'package:laine/state/session.dart';
import 'package:laine/state/update_state.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_button.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/bot/laine_bot.dart';
import 'package:laine/ui/flo_wizard.dart';
import 'package:laine/ui/library_screen.dart';
import 'package:laine/ui/lock_screen.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/native.dart' show AppVersion;
import 'package:laine/ui/onboarding.dart';
import 'package:laine/ui/partner_screens.dart';
import 'package:laine/ui/pregnancy_tools.dart';
import 'package:laine/ui/report_sheet.dart';
import 'package:laine/ui/shell.dart';
import 'package:laine/ui/symptom_history.dart';
import 'package:laine/ui/update_card.dart';
import 'package:laine/ui/you_tab.dart';
import 'package:laine/update/update_manifest.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support.dart';

const Size phone = Size(393, 873);
const double dpr = 2;

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      final file = File('${dir.path}/$f');
      if (file.existsSync()) l.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await l.load();
  }

  await load('Roboto', [
    'Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Light.ttf', 'Roboto-Black.ttf', 'Roboto-Italic.ttf',
  ]);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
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
  // Renders show Laine awake, whatever the time on the build machine.
  AskButton.hour = () => 10;
}

Future<void> _shot(WidgetTester tester, String name) async {
  // Widget tests do not decode images on their own; decode every visible one first so the
  // render shows what a phone shows.
  await tester.runAsync(() async {
    for (final el in find.byType(Image).evaluate()) {
      await precacheImage((el.widget as Image).image, el);
    }
  });
  await tester.pump();
  await expectLater(find.byKey(const ValueKey('qa-root')), matchesGoldenFile('screens/$name.png'));
  // LAINE_2X=1 also writes double-size copies to build/screens_2x, for the README and portfolio.
  if (Platform.environment['LAINE_2X'] == '1') {
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('qa-root')));
    await tester.runAsync(() async {
      final image = await box.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ImageByteFormat.png);
      File('build/screens_2x/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }
}

Widget _app(VaultSnapshot snap, {required bool dusk, Widget home = const HomeShell(), FakeSession? fake, double textScale = 1}) => ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => fake ?? FakeSession(unlocked(snap, dusk: dusk))),
        todayProvider.overrideWithValue(today),
      ],
      child: RepaintBoundary(
        key: const ValueKey('qa-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: LaineTheme.of(dusk: dusk),
          themeAnimationDuration: Duration.zero,
          builder: textScale == 1
              ? null
              : (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
          home: home,
        ),
      ),
    );

void _size(WidgetTester tester, {double height = 873}) {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(phone.width * dpr, height * dpr);
  addTearDown(tester.view.reset);
}

Future<void> _library(WidgetTester tester) async {
  for (var i = 0; i < 40 && find.byKey(const ValueKey('chat-ready')).evaluate().isEmpty && find.byKey(const ValueKey('library-list')).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
}

/// The lock screen asks for the lockout state on open; the render has no keystore.
class _LockedSession extends FakeSession {
  _LockedSession(super.initial);
  @override
  Future<Duration> pinLockoutRemaining() async => Duration.zero;
}

class _FixedUpdate extends UpdateNotifier {
  _FixedUpdate(this.fixed);
  final UpdateState fixed;
  @override
  UpdateState build() => fixed;
}

class _Viewer extends PartnerViewerNotifier {
  _Viewer(this.initial);
  final PartnerViewerState initial;
  @override
  PartnerViewerState build() => initial;
  @override
  Future<void> refresh() async {}
}

PartnerViewerState _linkedViewer() {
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

Widget _partnerApp({required bool dusk}) => ProviderScope(
      overrides: [
        todayProvider.overrideWithValue(today),
        partnerViewerProvider.overrideWith(() => _Viewer(_linkedViewer())),
      ],
      child: RepaintBoundary(
        key: const ValueKey('qa-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: LaineTheme.of(dusk: dusk),
          themeAnimationDuration: Duration.zero,
          home: const PartnerHome(),
        ),
      ),
    );

void main() {
  setUpAll(_loadFonts);
  setUp(rootBundle.clear);

  for (final dusk in [false, true]) {
    final t = dusk ? 'dusk' : 'dawn';

    testWidgets('today $t', (tester) async {
      _size(tester, height: 2000);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      await _shot(tester, '01_today_full_$t');
    });

    testWidgets('today fold $t', (tester) async {
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(endOffset: 1), dusk: dusk));
      await tester.pumpAndSettle();
      await _shot(tester, '02_today_fold_period_$t');
    });

    testWidgets('calendar $t', (tester) async {
      _size(tester, height: 1300);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      await _shot(tester, '03_calendar_$t');
    });

    testWidgets('ask $t', (tester) async {
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      showAskSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await _library(tester);
      await _shot(tester, '04_ask_start_$t');
      await tester.enterText(find.byKey(const ValueKey('chat-input')), 'masakit ang puson ko');
      await tester.tap(find.byKey(const ValueKey('chat-send')));
      await tester.pumpAndSettle();
      await _shot(tester, '05_ask_answer_$t');
    });

    testWidgets('library $t', (tester) async {
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      showLibrary(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await _library(tester);
      await tester.pumpAndSettle();
      await _shot(tester, '06_library_$t');
      final item = find.byKey(const ValueKey('library-featured'));
      if (item.evaluate().isNotEmpty) {
        await tester.tap(item.first);
        await tester.pumpAndSettle();
        await _shot(tester, '07_article_$t');
      }
    });

    testWidgets('insights and you $t', (tester) async {
      _size(tester, height: 1800);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-insights')));
      await tester.pumpAndSettle();
      await _shot(tester, '08_insights_$t');
      await tester.tap(find.byKey(const ValueKey('nav-you')));
      await tester.pumpAndSettle();
      await _shot(tester, '09_you_$t');
    });

    testWidgets('logger $t', (tester) async {
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-fab')));
      await tester.pumpAndSettle();
      await _shot(tester, '10_logger_$t');
    });

    testWidgets('symptom details and history $t', (tester) async {
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      // Opened on Symptoms so the tile and its details chip are both on screen.
      showLogger(tester.element(find.byType(HomeShell)), day: today, focus: LogCategory.sym);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tile-sym:Headache')).first);
      await tester.pumpAndSettle();
      final chip = find.byKey(const ValueKey('logger-detail-Headache'));
      await tester.pumpAndSettle();
      await _shot(tester, '11_logger_details_$t');
      await tester.tap(chip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('detail-sev-2')));
      await tester.pumpAndSettle();
      await _shot(tester, '12_symptom_detail_sheet_$t');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      showSymptomHistory(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-item-Cramps')));
      await tester.pumpAndSettle();
      await _shot(tester, '13_symptom_history_$t');
    });

    testWidgets('large text $t', (tester) async {
      for (final scale in [1.3, 2.0]) {
        _size(tester, height: 1600);
        await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk, textScale: scale));
        await tester.pumpAndSettle();
        await _shot(tester, '15_today_text${(scale * 100).round()}_$t');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('calendar period day $t', (tester) async {
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('4').first);
      await tester.pumpAndSettle();
      await _shot(tester, '14_calendar_period_day_$t');
    });

    // v0.8.0: the screens that had no render before.
    testWidgets('lock and PIN setup $t', (tester) async {
      _size(tester);
      final locked = _LockedSession(SessionState(phase: SessionPhase.locked, pinLength: 6, dusk: dusk));
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk, fake: locked, home: const LockScreen(setup: false)));
      await tester.pumpAndSettle();
      await _shot(tester, '16_lock_$t');
      await tester.pumpWidget(const SizedBox());
      final setup = _LockedSession(SessionState(phase: SessionPhase.setup, dusk: dusk));
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk, fake: setup, home: const LockScreen(setup: true)));
      await tester.pumpAndSettle();
      await _shot(tester, '17_pin_setup_$t');
    });

    testWidgets('onboarding $t', (tester) async {
      _size(tester);
      final setup = _LockedSession(SessionState(phase: SessionPhase.setup, dusk: dusk));
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk, fake: setup, home: const OnboardingScreen()));
      await tester.pumpAndSettle();
      await _shot(tester, '18_onboarding_$t');
    });

    // v0.13.0: the sample a visitor can open before setting anything up.
    testWidgets('sample $t', (tester) async {
      _size(tester);
      final s = (await tester.runAsync(() async {
        final db = openSampleDatabase();
        final r = LaineRepository(db);
        await r.loadSampleHistory(today);
        final snap = await r.load();
        await db.close();
        return snap;
      }))!;
      final fake = _LockedSession(SessionState(phase: SessionPhase.unlocked, sample: true, snapshot: s, dusk: dusk, selected: today));
      await tester.pumpWidget(_app(s, dusk: dusk, fake: fake));
      await tester.pumpAndSettle();
      await _shot(tester, '27_sample_today_$t');
      await tester.tap(find.byKey(const ValueKey('nav-insights')));
      await tester.pumpAndSettle();
      await _shot(tester, '28_sample_insights_$t');
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      await _shot(tester, '29_sample_calendar_$t');
      await tester.pumpWidget(const SizedBox());
      _size(tester, height: 1100);
      await tester.pumpWidget(_app(s, dusk: dusk, fake: _LockedSession(fake.initial), home: const YouSectionScreen(section: YouSection.privacy)));
      await tester.pumpAndSettle();
      await _shot(tester, '30_sample_privacy_$t');
      // The README pictures (docs/images): the same entries, as they look in her own space.
      await tester.pumpWidget(const SizedBox());
      _size(tester);
      await tester.pumpWidget(_app(s, dusk: dusk));
      await tester.pumpAndSettle();
      await _shot(tester, '31_readme_today_$t');
      await tester.tap(find.byKey(const ValueKey('nav-insights')));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const PageStorageKey('insights-scroll')), const Offset(0, -560));
      await tester.pumpAndSettle();
      await _shot(tester, '32_readme_insights_$t');
      await tester.ensureVisible(find.byKey(const ValueKey('track-record')));
      await tester.pumpAndSettle();
      await _shot(tester, '38_track_record_$t');
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      await _shot(tester, '33_readme_calendar_$t');
    });

    testWidgets('birth control $t', (tester) async {
      _size(tester);
      final r = regularSnapshot();
      final snap = VaultSnapshot(mode: LifeMode.pill, method: HormonalMethod.shot, packStart: today - 44, starts: r.starts, logs: r.logs);
      await tester.pumpWidget(_app(snap, dusk: dusk));
      await tester.pumpAndSettle();
      await _shot(tester, '34_shot_today_$t');
      await tester.pumpWidget(const SizedBox());
      _size(tester, height: 1700);
      await tester.pumpWidget(_app(snap, dusk: dusk, home: const YouSectionScreen(section: YouSection.health)));
      await tester.pumpAndSettle();
      await _shot(tester, '35_methods_$t');
      await tester.tap(find.byKey(const ValueKey('method-day')));
      await tester.pumpAndSettle();
      await _shot(tester, '36_method_date_$t');
    });

    testWidgets('kick counter $t', (tester) async {
      _size(tester, height: 2000);
      final snap = VaultSnapshot(mode: LifeMode.pregnant, lmpDay: today - 210, kicks: {today: 6, today - 1: 11, today - 2: 12, today - 4: 10});
      await tester.pumpWidget(_app(snap, dusk: dusk));
      await tester.pumpAndSettle();
      await _shot(tester, '37_kicks_$t');
    });

    testWidgets('partner view $t', (tester) async {
      _size(tester, height: 1800);
      await tester.pumpWidget(_partnerApp(dusk: dusk));
      await tester.pumpAndSettle();
      await _shot(tester, '19_partner_view_$t');
    });

    testWidgets('pregnancy $t', (tester) async {
      _size(tester);
      final snap = regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 70);
      await tester.pumpWidget(_app(snap, dusk: dusk));
      await tester.pumpAndSettle();
      await _shot(tester, '20_pregnancy_today_$t');
      showWeightSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await _shot(tester, '21_pregnancy_weight_$t');
    });

    // v0.11.0: the update card in each state she can meet.
    testWidgets('update states $t', (tester) async {
      _size(tester, height: 1700);
      final m = UpdateManifest(
        versionName: '0.14.0',
        versionCode: 9000,
        apkUrl: latestApkUrl,
        sha256: 'a' * 64,
        sizeBytes: 38 * 1048576,
        notes: 'A Filipino version of every screen. · Faster start on older phones.',
      );
      const v = AppVersion('0.14.0', 100);
      final states = [
        UpdateState(status: UpdateStatus.available, version: v, manifest: m),
        UpdateState(status: UpdateStatus.downloading, version: v, manifest: m, received: 16 * 1048576),
        UpdateState(status: UpdateStatus.ready, version: v, manifest: m, received: m.sizeBytes, message: 'Follow the steps from Android to finish. Your entries stay as they are.'),
        const UpdateState(status: UpdateStatus.upToDate, version: v, whatsNew: true),
      ];
      await tester.pumpWidget(RepaintBoundary(
        key: const ValueKey('qa-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: LaineTheme.of(dusk: dusk),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                for (final s in states)
                  ProviderScope(overrides: [updateProvider.overrideWith(() => _FixedUpdate(s))], child: const UpdateCard()),
              ]),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await _shot(tester, '25_update_states_$t');
    });

    testWidgets('report $t', (tester) async {
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      showReportSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await _shot(tester, '22_report_$t');
    });

    testWidgets('backup and Flo switch $t', (tester) async {
      _size(tester, height: 1400);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk, home: const YouSectionScreen(section: YouSection.data)));
      await tester.pumpAndSettle();
      await _shot(tester, '23_backup_data_$t');
      await tester.pumpWidget(const SizedBox());
      _size(tester);
      await tester.pumpWidget(_app(regularSnapshot(), dusk: dusk));
      await tester.pumpAndSettle();
      showSwitchFromFlo(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await _shot(tester, '24_flo_switch_$t');
    });

    testWidgets('greeting $t', (tester) async {
      _size(tester, height: 1600);
      final base = regularSnapshot(endOffset: 24);
      final logs = {...base.logs};
      for (final s in base.starts.sublist(0, base.starts.length - 1)) {
        logs[s + 24] = DayLog(day: s + 24, symptoms: const ['Bloating', 'Breast tenderness', 'Irritable', 'Acne']);
      }
      logs[today] = DayLog(day: today, symptoms: const ['Bloating']);
      final snap = VaultSnapshot(mode: base.mode, starts: base.starts, logs: logs);
      await tester.pumpWidget(_app(snap, dusk: dusk));
      // Partway through her first wave.
      for (var i = 0; i < 18; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _shot(tester, '26_today_usual_wave_$t');
      await tester.pumpAndSettle();
    });

    testWidgets('companion $t', (tester) async {
      _size(tester, height: 700);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: LaineTheme.of(dusk: dusk),
        builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
        home: RepaintBoundary(
          key: const ValueKey('qa-root'),
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(spacing: 12, runSpacing: 16, children: [
                for (final s in BotState.values)
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    LaineBot(state: s, size: 104),
                    Text(s.name, style: const TextStyle(fontSize: 12)),
                  ]),
                for (final sz in [32.0, 48.0, 64.0]) LaineBot(state: BotState.happy, size: sz),
              ]),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await _shot(tester, '00_companion_$t');
    });
  }
}
