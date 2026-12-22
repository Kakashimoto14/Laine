// v0.9.0 design system rules: contrast of every colour pair Laine uses, and one type scale.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  for (final (name, c) in [('Dawn', LaineColors.dawn), ('Dusk', LaineColors.dusk)]) {
    final surfaces = {
      'bg': c.bg, 'card': c.card, 'surface': c.surface, 'track': c.track, 'glow': c.glow, //
      'roseTint': c.roseTint, 'sageTint': c.sageTint, 'peachTint': c.peachTint, 'mauveTint': c.mauveTint,
    };

    test('$name: every text colour is at least 4.5:1 on every surface', () {
      final inks = {'ink': c.ink, 'mute': c.mute, 'roseInk': c.roseInk, 'sageInk': c.sageInk, 'peachInk': c.peachInk, 'mauveInk': c.mauveInk};
      for (final i in inks.entries) {
        for (final s in surfaces.entries) {
          expect(_contrast(i.value, s.value), greaterThanOrEqualTo(4.5), reason: '${i.key} on ${s.key}');
        }
      }
      expect(_contrast(c.onRose, c.roseSolid), greaterThanOrEqualTo(4.5));
      expect(_contrast(c.onSage, c.sageSolid), greaterThanOrEqualTo(4.5));
    });

    test('$name: marks, rings and field outlines are at least 3:1', () {
      final marks = {'rose': c.rose, 'roseSolid': c.roseSolid, 'sage': c.sage, 'peach': c.peach, 'mauve': c.mauve, 'inputBorder': c.inputBorder};
      for (final m in marks.entries) {
        for (final s in ['bg', 'card', 'track', 'roseTint']) {
          expect(_contrast(m.value, surfaces[s]!), greaterThanOrEqualTo(3), reason: '${m.key} on $s');
        }
      }
    });
  }

  test('every font size in lib/ui is a step of the type scale', () {
    final size = RegExp(r'fontSize: (\d+(?:\.\d+)?)');
    for (final f in Directory('lib/ui').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in size.allMatches(f.readAsStringSync())) {
        expect(LaineType.steps, contains(double.parse(m.group(1)!)), reason: '${f.path}: ${m.group(0)}');
      }
    }
  });
}
