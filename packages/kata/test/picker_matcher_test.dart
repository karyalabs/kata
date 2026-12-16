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
    expect(picker.commit(target: closed.id), ResultCode.disabled);
    expect(picker.commit(), ResultCode.changed);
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

    expect(await pending, ResultCode.stale);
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

  test('a failed match leaves the snapshot and index intact', () async {
    final picker = PickerController(
      [west, east],
      matcher: (query, city) {
        if (city == closed || (city == east && query.text == 'fail')) {
          throw FormatException('Invalid alias');
        }
        return query.matches(city);
      },
    );
    addTearDown(picker.dispose);
    picker.open();
    picker.search('spring');
    final before = picker.state;
    final events = <PickerTransition>[];
    final subscription = picker.events.listen(events.add);
    addTearDown(subscription.cancel);

    expect(() => picker.search('fail'), throwsFormatException);
    expect(() => picker.replaceItems(cities), throwsFormatException);
    await expectLater(
      picker.refreshItems(Future.value(cities)),
      throwsFormatException,
    );

    expect(picker.state, same(before));
    expect(events, isEmpty);
    expect(picker.commit(target: closed.id), ResultCode.unknown);
    expect(picker.search('field'), ResultCode.changed);
    expect(picker.commit(), ResultCode.changed);
    expect(picker.selectedItems, [west]);
  });

  test('matching cannot mutate or dispose the controller', () async {
    late final PickerController picker;
    late final Future<ResultCode> nested;
    picker = PickerController(
      [west],
      matcher: (query, city) {
        expect(picker.dismiss, throwsStateError);
        expect(picker.dispose, throwsStateError);
        expect(() => picker.search('nested'), throwsStateError);
        expect(() => picker.replaceItems([]), throwsStateError);
        nested = picker.refreshItems(Future.value([]));
        return true;
      },
    );
    addTearDown(picker.dispose);
    picker.open();

    expect(picker.search('spring'), ResultCode.changed);
    await expectLater(nested, throwsStateError);
    expect(picker.state.visible, [west]);
    expect(picker.dismiss(), ResultCode.changed);
  });

  test('rejected origins never reach application matching code', () {
    final picker = PickerController(
      cities,
      matcher: (query, city) => fail('Unexpected match'),
    );
    addTearDown(picker.dispose);
    picker.open();

    expect(
      () => picker.search('private', origin: Origin.agent),
      throwsArgumentError,
    );
  });
}
