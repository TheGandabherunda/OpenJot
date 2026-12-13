import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// OpenReflect takes every colour from ReflectPalette, so pitch black and the
/// purple tint apply to it exactly as they do to the Settings sheet.
void main() {
  final dir = Directory('lib/app/modules/open_reflect');
  final files = dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('reflect_palette.dart'))
      .toList();

  test('the OpenReflect folder is found', () {
    expect(files, isNotEmpty);
  });

  final banned = <String, RegExp>{
    'hardcoded Colors.*': RegExp(r'\bColors\.'),
    'hardcoded Color(0x…)': RegExp(r'\bColor\(0x'),
    'AppTheme.colorsOf (ignores pitch black / tint)': RegExp(r'AppTheme\.colorsOf'),
  };

  for (final f in files) {
    test('${f.path} takes its colours from ReflectPalette', () {
      final lines = f.readAsLinesSync();
      final hits = <String>[];
      for (var i = 0; i < lines.length; i++) {
        for (final e in banned.entries) {
          if (e.value.hasMatch(lines[i])) hits.add('${i + 1}: ${e.key}: ${lines[i].trim()}');
        }
      }
      expect(hits, isEmpty, reason: hits.join('\n'));
    });
  }
}
