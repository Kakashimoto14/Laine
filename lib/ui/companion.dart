import 'package:material_ui/material_ui.dart';

import 'bot/laine_bot.dart';

export 'bot/laine_bot.dart' show BotController, BotReaction, BotState, LaineBot;

/// How the companion meets the person when no live controller drives it.
enum CompanionMood { calm, happy, caring, curious, concerned, sleeping }

BotState botStateFor(CompanionMood m) => switch (m) {
      CompanionMood.calm => BotState.idle,
      CompanionMood.happy => BotState.happy,
      CompanionMood.caring => BotState.caring,
      CompanionMood.curious => BotState.curious,
      CompanionMood.concerned => BotState.concerned,
      CompanionMood.sleeping => BotState.sleeping,
    };

/// Laine's companion (the animated robot). Pass a [controller] for live states such as
/// listening, thinking and speaking; otherwise [mood] sets a fixed expression.
class LaineCompanion extends StatelessWidget {
  const LaineCompanion({
    super.key,
    this.mood = CompanionMood.calm,
    this.size = 96,
    this.controller,
    this.onTap,
    this.greet = false,
    this.idleFor = const Duration(seconds: 8),
    this.interactive = true,
  });

  final CompanionMood mood;
  final double size;
  final BotController? controller;
  final VoidCallback? onTap;
  final bool greet;
  final Duration idleFor;
  final bool interactive;

  @override
  Widget build(BuildContext context) => Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.shrink(key: ValueKey('companion-${mood.name}')),
          LaineBot(
            controller: controller,
            state: botStateFor(mood),
            size: size,
            onTap: onTap,
            greet: greet,
            idleFor: idleFor,
            interactive: interactive,
          ),
        ],
      );
}
