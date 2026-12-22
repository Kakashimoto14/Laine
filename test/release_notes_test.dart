// The in-app updater shows at most 400 characters of notes (tool/release_notes.py joins a
// version's items with " · " and cuts at 400). This keeps every new section within that limit
// and makes sure the version being built has notes at all.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Sections from v0.7.4 on must fit. Older sections are left as they were published.
const _firstChecked = [0, 7, 4];

List<int> _parse(String v) => v.split('.').map(int.parse).toList();

bool _atLeast(List<int> v, List<int> min) {
  for (var i = 0; i < 3; i++) {
    if (v[i] != min[i]) return v[i] > min[i];
  }
  return true;
}

void main() {
  final text = File('RELEASE_NOTES.md').readAsStringSync();
  final sections = <String, String>{};
  final heading = RegExp(r'^##\s*v?(\d+\.\d+\.\d+)[^\n]*\n', multiLine: true);
  final matches = heading.allMatches(text).toList();
  for (var i = 0; i < matches.length; i++) {
    final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
    final items = text
        .substring(matches[i].end, end)
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map((l) => l.replaceFirst(RegExp(r'^[-*]\s*'), ''));
    sections[matches[i].group(1)!] = items.join(' · ');
  }

  test('the version in pubspec.yaml has release notes', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*(\d+\.\d+\.\d+)', multiLine: true).firstMatch(pubspec)!.group(1)!;
    expect(sections[version], isNotNull, reason: 'Add a "## v$version" section to RELEASE_NOTES.md');
    expect(sections[version], isNotEmpty);
  });

  test('new release notes fit the 400-character updater limit', () {
    for (final e in sections.entries) {
      if (!_atLeast(_parse(e.key), _firstChecked)) continue;
      expect(e.value.runes.length, lessThanOrEqualTo(400), reason: 'v${e.key} notes are ${e.value.runes.length} characters');
    }
  });
}
