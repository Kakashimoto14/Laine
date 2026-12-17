import 'package:material_ui/material_ui.dart';

import 'bot/laine_bot.dart';

export 'bot/laine_bot.dart' show BotController, BotState, LaineBot;

/// How the companion meets the person when no live controller drives it.
enum CompanionMood { calm, happy, caring, curious }

BotState botStateFor(CompanionMood m) => switch (m) {
      CompanionMood.calm => BotState.idle,
      CompanionMood.happy => BotState.happy,
      CompanionMood.caring => BotState.concerned,
      CompanionMood.curious => BotState.idle,
    };

/// Laine's companion (the animated robot). Pass a [controller] for live states such as
/// listening, thinking and speaking; otherwise [mood] sets a fixed expression.
class LaineCompanion extends StatelessWidget {
  const LaineCompanion({super.key, this.mood = CompanionMood.calm, this.size = 96, this.controller, this.onTap});
  final CompanionMood mood;
  final double size;
  final BotController? controller;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
        key: ValueKey('companion-${mood.name}'),
        child: LaineBot(controller: controller, state: botStateFor(mood), size: size, onTap: onTap),
      );
}
