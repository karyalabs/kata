import 'package:flutter_test/flutter_test.dart';

import '../browser/snippets/commands.dart' as commands;
import '../browser/snippets/list.dart' as list;
import '../browser/snippets/picker.dart' as picker;
import '../browser/snippets/tags.dart' as tags;

void main() {
  group('Dart examples embedded in the showcase', () {
    test('multi-select', list.main);
    test('searchable picker', picker.main);
    test('command palette', commands.main);
    test('project tags', tags.main);
  });
}
