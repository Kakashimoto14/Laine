/// First-run onboarding: welcome and privacy promise, "Track my cycle" or "I'm a partner",
/// life stage, past history (Switch from Flo or start fresh), then the PIN. Nothing is stored
/// until the vault is created at the PIN step; then the choices are applied to it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/flo_importer.dart';
import '../engine/models.dart';
import 'session.dart';

enum OnboardingStep { welcome, lifeStage, history, pin }

class OnboardingState {
  const OnboardingState({
    this.step = OnboardingStep.welcome,
    this.partnerOnly = false,
    this.mode = LifeMode.cycling,
    this.history,
    this.biometric = false,
  });

  final OnboardingStep step;

  /// Chose "I'm a partner": the phone shows the partner view instead of a vault.
  final bool partnerOnly;
  final LifeMode mode;
  final HistoryImport? history;
  final bool biometric;

  OnboardingState copyWith({OnboardingStep? step, bool? partnerOnly, LifeMode? mode, Object? history = _keep, bool? biometric}) =>
      OnboardingState(
        step: step ?? this.step,
        partnerOnly: partnerOnly ?? this.partnerOnly,
        mode: mode ?? this.mode,
        history: identical(history, _keep) ? this.history : history as HistoryImport?,
        biometric: biometric ?? this.biometric,
      );
}

const Object _keep = Object();

final onboardingProvider = NotifierProvider<OnboardingNotifier, OnboardingState>(OnboardingNotifier.new);

class OnboardingNotifier extends Notifier<OnboardingState> {
  @override
  OnboardingState build() {
    Future.microtask(() async {
      final only = await ref.read(appPrefsProvider).partnerOnly();
      if (only && ref.mounted) state = state.copyWith(partnerOnly: true);
    });
    return const OnboardingState();
  }

  void go(OnboardingStep step) => state = state.copyWith(step: step);

  void back() => state = state.copyWith(
        step: switch (state.step) {
          OnboardingStep.pin => OnboardingStep.history,
          OnboardingStep.history => OnboardingStep.lifeStage,
          _ => OnboardingStep.welcome,
        },
      );

  void setMode(LifeMode mode) => state = state.copyWith(mode: mode);
  void setHistory(HistoryImport? h) => state = state.copyWith(history: h);
  void setBiometric(bool on) => state = state.copyWith(biometric: on);

  Future<void> choosePartner(bool on) async {
    state = state.copyWith(partnerOnly: on, step: on ? OnboardingStep.pin : OnboardingStep.welcome);
    await ref.read(appPrefsProvider).setPartnerOnly(on);
  }

  /// Clears in-memory onboarding choices (including any imported Flo history) on "Delete everything".
  void reset() => state = const OnboardingState();
}
