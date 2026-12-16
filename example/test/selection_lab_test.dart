import 'package:flutter_test/flutter_test.dart';
import 'package:kata/kata.dart';
import 'package:kata_lab/selection_lab.dart';

void main() {
  late SelectionLab lab;

  setUp(() {
    lab = SelectionLab();
    addTearDown(lab.dispose);
  });

  test('a navigation change invalidates the queued revision', () {
    lab.request();
    lab.controller.apply(const MoveActive(by: 1), origin: Origin.keyboard);
    lab.request();

    expect(lab.history.first.result, ResultCode.stale);
    expect(lab.controller.state.selected, isEmpty);
    expect(lab.status, contains('Rejected'));
    expect(lab.requestLabel, 'Queue Orbit request');
  });

  test('a second successful request removes Orbit and keeps focus', () {
    lab.request();
    lab.request();
    expect(lab.controller.state.selected, {'orbit'});

    lab.request();
    expect(lab.requestLabel, 'Apply · deselect Orbit');
    lab.request();

    expect(lab.controller.state.selected, isEmpty);
    expect(lab.controller.state.active, 'atlas');
  });

  test('both views see the four most recent transitions in reverse order', () {
    for (var step = 0; step < 5; step++) {
      lab.controller.apply(const Toggle('atlas'));
    }

    expect(lab.history.map((event) => event.after.revision), [5, 4, 3, 2]);
  });
}
