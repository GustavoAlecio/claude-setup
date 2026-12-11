import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The theme rules of `.claude/rules/flutter-app.md` that a grep can hold: each hit is `path:line`.
List<String> _hits(RegExp pattern, {bool Function(String path)? skip}) => [
  for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
    if (file.path.endsWith('.dart') && !(skip?.call(file.path) ?? false))
      for (final (i, line) in file.readAsLinesSync().indexed)
        if (pattern.hasMatch(line)) '${file.path}:${i + 1}',
];

void main() {
  test('every font size comes from TextSize', () {
    expect(_hits(RegExp(r'fontSize: \d')), isEmpty);
    expect(_hits(RegExp(r'\b(Muted|Mono)\(.*\bsize: \d')), isEmpty);
  });

  test('colors only from AppColors', () {
    expect(_hits(RegExp(r'Color\(0x'), skip: (p) => p.endsWith('app_colors.dart')), isEmpty);
  });

  test('the accent fills only the primary action: no accent text on secondary buttons', () {
    expect(_hits(RegExp(r'(TextButton|OutlinedButton)\.styleFrom\(foregroundColor: c\.accent')), isEmpty);
  });
}
