import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'ask_sheet.dart';
import 'companion.dart';
import 'widgets.dart';

/// Laine herself, always in the bottom right corner: tap to ask her anything.
///
/// She greets once, then every so often looks up and waves for a moment. Between those she is
/// completely still, so being on every page costs next to no battery.
class AskButton extends ConsumerStatefulWidget {
  const AskButton({super.key});

  /// Room to leave under scrolling content, so she never covers the last row.
  static const double clearance = 120;

  /// The hour of day, so a test or a render can choose day or night.
  @visibleForTesting
  static int Function() hour = () => DateTime.now().hour;

  @override
  ConsumerState<AskButton> createState() => _AskButtonState();
}

class _AskButtonState extends ConsumerState<AskButton> {
  final _bot = BotController();
  Timer? _timer;

  static bool get _night {
    final h = AskButton.hour();
    return h >= 23 || h < 5;
  }

  @override
  void initState() {
    super.initState();
    _bot.state = _mood();
    _timer = Timer.periodic(const Duration(seconds: 16), (_) => _lookUp());
  }

  /// Gentle after a loss, asleep late at night, otherwise awake.
  BotState _mood() {
    final snap = ref.read(sessionProvider).snapshot;
    if (snap != null && snap.lossSupportOn(ref.read(todayProvider))) return BotState.caring;
    return _night ? BotState.sleeping : BotState.idle;
  }

  void _lookUp() {
    if (!mounted) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final mood = _mood();
    _bot.state = mood;
    if (mood != BotState.sleeping) _bot.react(mood == BotState.caring ? BotReaction.nod : BotReaction.greet);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _bot.dispose();
    super.dispose();
  }

  void _open() => showAskSheet(context);

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      label: 'Ask Laine',
      excludeSemantics: true,
      onTap: _open,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(36),
        onActivate: _open,
        child: PressScale(
          scale: 0.94,
          child: GestureDetector(
            key: const ValueKey('ask-fab'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              _open();
            },
            // She stands in front of her circle, so her needles and her waving arm stay visible.
            child: SizedBox(
              width: 76,
              height: 94,
              child: Stack(alignment: Alignment.topCenter, children: [
                Positioned(
                  bottom: 9,
                  child: Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                      color: c.roseTint,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.bg, width: 3),
                      boxShadow: [BoxShadow(color: c.shadow, blurRadius: 14, offset: const Offset(0, 5))],
                    ),
                  ),
                ),
                LaineCompanion(controller: _bot, size: 76, greet: !_night, idleFor: const Duration(milliseconds: 2600), interactive: false),
                Positioned(
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                    decoration: BoxDecoration(color: c.roseSolid, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.bg, width: 2)),
                    // A short name tag; the full name is spoken. Capped so it stays on the button.
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Text('Ask', style: TextStyle(fontSize: 13, height: 1.1, fontWeight: FontWeight.w700, color: c.onRose)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
