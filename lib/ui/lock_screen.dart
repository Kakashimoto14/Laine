import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/vault_service.dart';
import '../state/onboarding_state.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'native.dart' as native;
import 'painters.dart';
import 'widgets.dart';
import 'yarn_face.dart';

enum _Step { enterPin, createPin, confirmPin, askDecoy, createDecoy, confirmDecoy }

/// PIN screen for both first-time setup and unlocking.
///
/// Setup: create 6-digit (or 4-digit) PIN → confirm → optional decoy PIN → confirm.
/// Unlock: one PIN field; the real PIN opens your vault, the decoy PIN opens the separate
/// decoy vault. Nothing on this screen says which one opened.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, required this.setup});
  final bool setup;

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  late _Step _step = widget.setup ? _Step.createPin : _Step.enterPin;
  int _setupLen = 6;
  String _pin = '';
  String? _first;
  String? _realPin;
  String? _error;
  int _shakes = 0;
  bool _busy = false;
  bool _bioHardware = false;
  Duration _lockLeft = Duration.zero;
  Timer? _lockTimer;
  bool _restoreSecure = false;

  @override
  void initState() {
    super.initState();
    _restoreSecure = ref.read(sessionProvider).blockScreenshots;
    // Always protect PIN entry from screenshots and screen recording.
    native.setScreenSecure(true);
    if (widget.setup) {
      native.biometricAvailable().then((ok) {
        if (mounted) setState(() => _bioHardware = ok);
      });
    } else {
      Future.microtask(_refreshLockout);
    }
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    // Restore user's app-wide screenshot preference when leaving LockScreen.
    native.setScreenSecure(_restoreSecure);
    super.dispose();
  }

  Future<void> _refreshLockout() async {
    final left = await ref.read(sessionProvider.notifier).pinLockoutRemaining();
    if (!mounted) return;
    _startCountdown(left);
  }

  void _startCountdown(Duration left) {
    _lockTimer?.cancel();
    if (left <= Duration.zero) {
      setState(() => _lockLeft = Duration.zero);
      return;
    }
    setState(() {
      _lockLeft = left;
      _error = _waitText(left);
    });
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final next = _lockLeft - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        t.cancel();
        setState(() {
          _lockLeft = Duration.zero;
          _error = null;
        });
      } else {
        setState(() {
          _lockLeft = next;
          _error = _waitText(next);
        });
      }
    });
  }

  String get _prompt => switch (_step) {
        _Step.enterPin => 'Enter your PIN',
        _Step.createPin => 'Create a $_setupLen-digit PIN',
        _Step.confirmPin => 'Enter it once more',
        _Step.askDecoy => 'Add a decoy PIN?',
        _Step.createDecoy => 'Create a $_setupLen-digit decoy PIN',
        _Step.confirmDecoy => 'Enter the decoy PIN again',
      };

  void _fail(String message) {
    HapticFeedback.mediumImpact();
    setState(() {
      _error = message;
      _shakes++;
      _pin = '';
    });
  }

  Future<void> _press(String d) async {
    final targetLen = widget.setup ? _setupLen : ref.read(sessionProvider).pinLength;
    if (_busy || _lockLeft > Duration.zero || _pin.length >= targetLen) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length == targetLen) await _complete(_pin);
  }

  void _backspace() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  /// Calm wording for wrong-PIN throttling: no blame, just when she can try again.
  static String _waitText(Duration d) {
    final s = d.inSeconds;
    final when = s >= 60 ? '${(s / 60).ceil()} min' : '$s s';
    return 'Too many tries. For your safety, try again in $when.';
  }

  Future<void> _complete(String pin) async {
    final session = ref.read(sessionProvider.notifier);
    switch (_step) {
      case _Step.enterPin:
        setState(() => _busy = true);
        try {
          final ok = await session.unlock(pin);
          if (!mounted) return;
          setState(() => _busy = false);
          if (!ok) {
            final wait = await session.pinLockoutRemaining();
            if (!mounted) return;
            if (wait > Duration.zero) {
              _startCountdown(wait);
              _fail(_waitText(wait));
            } else {
              _fail("That PIN didn't match. Try again.");
            }
          }
        } on PinLockedOut catch (e) {
          if (!mounted) return;
          setState(() => _busy = false);
          _startCountdown(e.remaining);
          _fail(_waitText(e.remaining));
        } on VaultKeyStoreError catch (e) {
          if (!mounted) return;
          setState(() => _busy = false);
          _fail(e.message);
        } on Object {
          if (!mounted) return;
          setState(() => _busy = false);
          _fail('Could not open your vault right now. Please try again.');
        }
      case _Step.createPin:
        setState(() {
          _first = pin;
          _pin = '';
          _step = _Step.confirmPin;
        });
      case _Step.confirmPin:
        if (pin != _first) {
          setState(() => _step = _Step.createPin);
          _fail("Those PINs didn't match. Start again.");
          return;
        }
        final partnerOnly = ref.read(onboardingProvider).partnerOnly;
        setState(() {
          _realPin = pin;
          _pin = '';
          if (!partnerOnly) _step = _Step.askDecoy;
        });
        if (partnerOnly) await _finishSetup(null);
      case _Step.askDecoy:
        break;
      case _Step.createDecoy:
        if (pin == _realPin) {
          _fail('Your decoy PIN must be different from your PIN.');
          return;
        }
        setState(() {
          _first = pin;
          _pin = '';
          _step = _Step.confirmDecoy;
        });
      case _Step.confirmDecoy:
        if (pin != _first) {
          setState(() => _step = _Step.createDecoy);
          _fail("Those PINs didn't match. Start again.");
          return;
        }
        await _finishSetup(pin);
    }
  }

  Future<void> _finishSetup(String? decoy) async {
    setState(() => _busy = true);
    try {
      final o = ref.read(onboardingProvider);
      await ref.read(sessionProvider.notifier).setUp(
            _realPin!,
            decoy,
            mode: o.mode,
            history: o.history,
            biometric: _bioHardware && o.biometric,
            partnerOnly: o.partnerOnly,
          );
    } on PinSetupError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _step = _Step.createPin;
      });
      _fail(e.message);
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _step = _Step.createPin;
      });
      _fail('Could not create your vault right now. Please try again.');
    }
  }

  Future<void> _biometric() async {
    if (_busy || _lockLeft > Duration.zero) return;
    setState(() => _busy = true);
    final msg = await ref.read(sessionProvider.notifier).unlockWithBiometric();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = msg;
    });
  }

  void _handleSetupBack() {
    if (_busy) return;
    switch (_step) {
      case _Step.confirmDecoy:
        setState(() {
          _step = _Step.createDecoy;
          _pin = '';
          _error = null;
        });
      case _Step.createDecoy:
        setState(() {
          _step = _Step.askDecoy;
          _pin = '';
          _error = null;
        });
      case _Step.askDecoy:
      case _Step.confirmPin:
        setState(() {
          _step = _Step.createPin;
          _pin = '';
          _first = null;
          _realPin = null;
          _error = null;
        });
      case _Step.createPin:
        final o = ref.read(onboardingProvider);
        if (o.partnerOnly) {
          ref.read(onboardingProvider.notifier).choosePartner(false);
        } else {
          ref.read(onboardingProvider.notifier).back();
        }
      case _Step.enterPin:
        break;
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _step == _Step.askDecoy) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    final ch = event.character;
    if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) {
      _press(ch);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final asking = _step == _Step.askDecoy;
    final disguised = ref.watch(sessionProvider.select((s) => s.disguised));
    final bootError = ref.watch(sessionProvider.select((s) => s.bootError));
    final partnerOnly = widget.setup && ref.watch(onboardingProvider.select((o) => o.partnerOnly));
    final displayLen = widget.setup ? _setupLen : ref.watch(sessionProvider.select((s) => s.pinLength));
    final errText = _error ?? bootError;
    return PopScope(
      canPop: !widget.setup,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.setup) _handleSetupBack();
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: c.bg,
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.75),
                radius: 0.9,
                colors: [c.glow, c.bg],
              ),
            ),
            child: SafeArea(
              // A little below the middle, so the keypad sits where a thumb reaches.
              child: Align(
                alignment: const Alignment(0, 0.4),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.setup && !partnerOnly) ...[
                        Text('Step 4 of 4', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.mute)),
                        const SizedBox(height: 8),
                      ],
                      if (disguised)
                        Icon(Icons.sticky_note_2_outlined, size: 46, color: c.mute)
                      else
                        const YarnFace(YarnLook.calm, key: ValueKey('lock-yarn'), size: 84),
                      const SizedBox(height: 12),
                      Semantics(
                        header: true,
                        child: Text(disguised ? 'Notes' : 'Laine',
                            style: TextStyle(fontFamily: LaineType.display, fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: c.ink)),
                      ),
                      Semantics(
                        liveRegion: true,
                        child: Text(_busy ? 'Opening your vault…' : _prompt, style: TextStyle(fontSize: 15, color: c.mute)),
                      ),
                      if (asking) ..._decoyChoice(c) else ..._keypadArea(c, displayLen, errText),
                      if (widget.setup && !_busy)
                        TextButton(
                          key: const ValueKey('setup-back'),
                          onPressed: _handleSetupBack,
                          child: Text('Back', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.roseInk)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _decoyChoice(LaineColors c) => [
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Text(
            'A decoy PIN opens a separate, empty space. Your real entries stay locked and are never opened, so you can show the app without showing your data.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
          ),
        ),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: SizedBox(
            width: double.infinity,
            child: PillButton(label: 'Set a decoy PIN', big: true, onPressed: () => setState(() => _step = _Step.createDecoy)),
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: SizedBox(
            width: double.infinity,
            child: PillButton(
              label: 'Not now',
              kind: PillKind.line,
              big: true,
              onPressed: _busy ? null : () => _finishSetup(null),
            ),
          ),
        ),
        if (_bioHardware) ...[
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: LaineSwitchRow(
              key: const ValueKey('setup-biometric'),
              label: 'Unlock with fingerprint or face',
              hint: 'Opens your real vault only. Turn this off if you may be asked to unlock under pressure.',
              value: ref.watch(onboardingProvider).biometric,
              onChanged: (v) => ref.read(onboardingProvider.notifier).setBiometric(v),
            ),
          ),
        ],
      ];

  List<Widget> _keypadArea(LaineColors c, int displayLen, String? errText) => [
        PinDots(key: ValueKey('$_shakes-$displayLen'), filled: _pin.length, total: displayLen, shake: _shakes > 0),
        if (widget.setup && _step == _Step.createPin && !_busy) ...[
          Wrap(spacing: 8, children: [
            LaineChip(
              key: const ValueKey('pin-len-6'),
              label: '6 digits (recommended)',
              on: _setupLen == 6,
              onTap: () => setState(() {
                _setupLen = 6;
                _pin = '';
              }),
            ),
            LaineChip(
              key: const ValueKey('pin-len-4'),
              label: '4 digits',
              on: _setupLen == 4,
              onTap: () => setState(() {
                _setupLen = 4;
                _pin = '';
              }),
            ),
          ]),
          const SizedBox(height: 12),
        ],
        Container(
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_outline, size: 15, color: c.sageInk),
            const SizedBox(width: 6),
            Flexible(
              child: Text('Private. Only on this phone.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.sageInk)),
            ),
          ]),
        ),
        Opacity(
          opacity: _busy || _lockLeft > Duration.zero ? 0.5 : 1,
          child: PinKeypad(
            onDigit: _press,
            onBackspace: _backspace,
            onBiometric: !widget.setup && _lockLeft == Duration.zero && ref.watch(sessionProvider.select((s) => s.biometric))
                ? _biometric
                : null,
          ),
        ),
        const SizedBox(height: 14),
        Semantics(
          liveRegion: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Text(errText ?? '',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.roseInk)),
          ),
        ),
      ];
}

/// PIN dots. A wrong PIN rebuilds this with a new key, which plays one 240 ms shake.
class PinDots extends StatelessWidget {
  const PinDots({super.key, required this.filled, required this.total, required this.shake});
  final int filled;
  final int total;
  final bool shake;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final d = context.motion(180);
    final dots = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Stack(alignment: Alignment.center, children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.rose, width: 2)),
              ),
              AnimatedScale(
                scale: i < filled ? 1 : 0,
                duration: d,
                curve: Curves.easeOutBack,
                child: Container(width: 14, height: 14, decoration: BoxDecoration(shape: BoxShape.circle, color: c.rose)),
              ),
            ]),
          ),
      ],
    );
    // Spoken as each digit goes in: the count only, never the digits.
    final body = Semantics(
      liveRegion: filled > 0,
      label: '$filled of $total digits entered',
      // A thread runs through the dots as digits go in.
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Stack(alignment: Alignment.centerLeft, children: [
          if (filled > 1)
            Positioned(
              left: 15,
              child: AnimatedContainer(duration: d, width: 30.0 * (filled - 1), height: 4, color: c.thread),
            ),
          dots,
        ]),
      ),
    );
    if (!shake || MediaQuery.disableAnimationsOf(context)) return body;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      builder: (context, t, child) =>
          Transform.translate(offset: Offset(math.sin(t * math.pi * 4) * 8 * (1 - t), 0), child: child),
      child: body,
    );
  }
}

class PinKeypad extends StatelessWidget {
  const PinKeypad({super.key, required this.onDigit, required this.onBackspace, this.onBiometric});
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  /// When set, the empty bottom-left slot becomes a fingerprint / face key.
  final VoidCallback? onBiometric;

  @override
  Widget build(BuildContext context) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'del'];
    return SizedBox(
      width: 3 * 72 + 2 * 18,
      child: Wrap(
        spacing: 18,
        runSpacing: 16,
        children: [
          for (final k in keys)
            if (k.isEmpty && onBiometric == null)
              const SizedBox(width: 72, height: 72)
            else if (k.isEmpty)
              _Key(
                key: const ValueKey('key-biometric'),
                label: 'Unlock with fingerprint or face',
                onTap: onBiometric!,
                child: Icon(Icons.fingerprint, size: 30, color: context.laine.roseInk),
              )
            else
              _Key(
                label: k == 'del' ? 'Delete digit' : k,
                onTap: k == 'del' ? onBackspace : () => onDigit(k),
                child: k == 'del'
                    ? CustomPaint(
                        size: const Size.square(26),
                        painter: BackspacePainter(context.laine.ink, context.laine.roseTint),
                      )
                    : Text(k,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          color: context.laine.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        )),
              ),
        ],
      ),
    );
  }
}

class _Key extends StatefulWidget {
  const _Key({super.key, required this.label, required this.onTap, required this.child});
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: LaineFocusable(
        onActivate: widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? 0.94 : 1,
            duration: context.motion(180),
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _down ? c.roseTint : c.card,
                shape: BoxShape.circle,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
