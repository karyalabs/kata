import 'dart:convert';

import 'package:kata/inspection.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

const west = Choice('west', 'Springfield');
const closed = Choice('closed', 'Portland', enabled: false);
const east = Choice('east', 'Springfield');
const cities = [west, closed, east];
const regions = {'west': 'Oregon', 'closed': 'Maine', 'east': 'Massachusetts'};

bool matchesCity(PickerQuery query, Choice city) =>
    query.matches(city) || query.matchesText(regions[city.id] ?? '');

void main() {
  test('blank queries bypass the matcher even when replacing rows', () {
    var calls = 0;
    final picker = PickerController(
      cities,
      matcher: (query, city) {
        calls++;
        return false;
      },
    );
    addTearDown(picker.dispose);

    picker.open();
    picker.search('  \t');
    expect(picker.state.visible, cities);
    picker.replaceItems([east, west]);
    expect(picker.state.visible, [east, west]);
    expect(calls, 0);

    picker.search('Springfield');
    expect(picker.state.visible, isEmpty);
    calls = 0;
    picker.search('');
    expect(calls, 0);
    expect(picker.state.visible, [east, west]);
  });

  test('aliases distinguish duplicate labels and preserve hidden tags', () {
    final picker = PickerController(
      cities,
      mode: PickerMode.multiple,
      initialSelection: [west.id],
      matcher: matchesCity,
    );
    addTearDown(picker.dispose);

    picker.open();
    picker.search('spring');
    expect(picker.state.visible, [west, east]);

    picker.search('  mA  ');
    expect(picker.state.query.text, '  mA  ');
    expect(picker.state.visible, [closed, east]);
    expect(picker.state.active, east.id);
    expect(picker.commit(target: closed.id), Outcome.disabled);
    expect(picker.commit(), Outcome.changed);
    expect(picker.selectedItems, [west, east]);
  });

  test('replacement applies the current alias filter to incoming rows', () {
    final picker = PickerController([west, closed], matcher: matchesCity);
    addTearDown(picker.dispose);

    picker.open();
    picker.search('ma');
    expect(picker.state.visible, [closed]);
    expect(picker.state.active, isNull);

    picker.replaceItems(cities);
    expect(picker.state.visible, [closed, east]);
    expect(picker.state.active, east.id);
  });

  test('a superseded response never reaches the matcher', () async {
    final picker = PickerController(
      [west, east],
      matcher: (query, city) {
        expect(city.id, isNot(closed.id));
        return matchesCity(query, city);
      },
    );
    addTearDown(picker.dispose);

    picker.open();
    picker.search('maine');
    final pending = picker.refreshItems(Future.value([closed]));
    picker.search('oregon');

    expect(await pending, Outcome.stale);
    expect(picker.state.visible, [west]);
  });

  test('inspection exposes row numbers without aliases or search text', () {
    final picker = PickerController(cities, matcher: matchesCity);
    addTearDown(picker.dispose);
    final inspector = InteractionInspector();
    addTearDown(inspector.dispose);
    final id = inspector.watchPicker(picker);

    picker.open();
    picker.search('OREG');
    final frame = inspector.read(id)!;
    expect(frame.visible, [1]);
    expect(frame.active, 1);
    final encoded = jsonEncode(frame).toLowerCase();
    for (final privateValue in ['oreg', west.id, west.label.toLowerCase()]) {
      expect(encoded, isNot(contains(privateValue)));
    }
  });
}
