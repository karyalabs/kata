import 'dart:convert';
import 'dart:math' as math;

import 'package:kata/kata.dart';
import 'package:test/test.dart';

void main() {
  Level level({String Function(LevelItem, double)? describe}) => Level([
    LevelItem(
      id: 'sleep',
      label: 'Sleep',
      value: 7.5,
      max: 9,
      step: 0.5,
      unit: ' hours',
    ),
    LevelItem(id: 'mood', label: 'Mood', value: 0.2),
    LevelItem(id: 'locked', label: 'Locked', value: 0, enabled: false),
  ], describe: describe);

  test('a value sets and steps, and stops at its ends with a reason', () {
    final controller = level();
    expect(controller.apply(const SetLevel('sleep', 6.2)), ResultCode.changed);
    expect(controller.state.valueOf('sleep'), 6);
    expect(controller.apply(const SetLevel('sleep', 40)), ResultCode.changed);
    expect(controller.state.valueOf('sleep'), 9);

    final revision = controller.revision;
    expect(controller.apply(const StepLevel('sleep', 1)), ResultCode.unchanged);
    expect(controller.revision, revision);
    expect(controller.state.announcement, 'Sleep is at its maximum, 9 hours.');
    expect(
      controller.apply(const SetLevel('sleep', double.nan)),
      ResultCode.invalid,
    );
    expect(controller.apply(const SetLevel('locked', 1)), ResultCode.disabled);
    expect(controller.apply(const StepLevel('gone', 0)), ResultCode.unknown);
  });

  test('a drag previews until it is dropped or cancelled', () {
    final controller = level()..apply(const Grab('sleep'));
    controller.apply(const SetLevel('sleep', 3));
    expect(controller.state.valueOf('sleep'), 3);
    expect(controller.state['sleep']!.value, 7.5);

    controller.apply(const Cancel());
    expect(controller.state.valueOf('sleep'), 7.5);
    expect(controller.state.announcement, 'Sleep returned to 7.5 hours.');

    controller
      ..apply(const Grab('sleep'))
      ..apply(const SetLevel('sleep', 3))
      ..apply(const Drop());
    expect(controller.state['sleep']!.value, 3);
    expect(controller.state.grabbed, isNull);
  });

  test('announcements use the words of the host', () {
    final controller = level(
      describe: (item, value) => '${value.round()} of ${item.max.round()}',
    )..apply(const SetLevel('sleep', 8));
    expect(controller.state.announcement, 'Sleep set to 8 of 9.');
  });

  test('an agent cannot change a value a person holds', () {
    final controller = level();
    final grant = controller.grant(visible: ['sleep'], writable: ['sleep']);
    controller.apply(const Grab('sleep'), origin: Origin.pointer);
    expect(
      grant.apply(const SetLevel('sleep', 1), revision: controller.revision),
      ResultCode.unavailable,
    );
    expect(controller.state.valueOf('sleep'), 7.5);
    expect(jsonEncode(grant.view()), isNot(contains('Mood')));
  });

  test('new host data keeps the grab and its proposal in range', () {
    final controller = level()
      ..apply(const Grab('sleep'))
      ..apply(const SetLevel('sleep', 8))
      ..replaceItems([
        LevelItem(id: 'sleep', label: 'Sleep', value: 1, max: 5),
      ]);
    expect(controller.state.grabbed, 'sleep');
    expect(controller.state.valueOf('sleep'), 5);

    controller.replaceItems(const []);
    expect(controller.state.grabbed, isNull);
  });

  test('steps stay exact where doubles do not', () {
    final controller =
        Level([
            // Three steps of 0.1 add up to 0.30000000000000004.
            LevelItem(id: 'tenths', label: 'Tenths', value: 0.2, step: 0.1),
            // The ends of a dial in radians have no last decimal.
            LevelItem(
              id: 'angle',
              label: 'Angle',
              value: 0,
              min: -math.pi,
              max: math.pi,
              step: math.pi / 12,
            ),
            // 49 of these fall just short of 1.
            LevelItem(id: 'part', label: 'Part', value: 0, step: 1 / 49),
            LevelItem(
              id: 'price',
              label: 'Price',
              value: 284479.67,
              max: 1000000,
              step: 0.01,
            ),
          ])
          ..apply(const StepLevel('tenths', 1))
          ..apply(const SetLevel('angle', -3.1))
          ..apply(const StepLevel('price', 1))
          ..apply(const StepLevel('part', 49));
    expect(controller.state.valueOf('tenths'), 0.3);
    expect(controller.state.valueOf('angle'), -math.pi);
    expect(controller.state.valueOf('price'), 284479.68);
    expect(controller.state.valueOf('part'), 1);

    controller
      ..apply(const StepLevel('angle', 1))
      ..apply(const StepLevel('angle', -1));
    expect(controller.state.valueOf('angle'), -math.pi);
    expect(controller.state.announcement, 'Angle set to -3.14.');
  });

  test('a person overrides an agent grab, which ends with its grant', () {
    final controller = level();
    final grant = controller.grant(
      visible: ['sleep'],
      writable: ['sleep'],
      intents: {Grab, SetLevel, Drop, Cancel},
    );
    ResultCode agent(LevelIntent intent) =>
        grant.apply(intent, revision: controller.revision);

    agent(const Grab('sleep'));
    agent(const SetLevel('sleep', 2));
    controller.apply(const StepLevel('sleep', 1), origin: Origin.keyboard);
    expect(controller.state['sleep']!.value, 2.5);
    expect(agent(const Cancel()), ResultCode.unavailable);

    agent(const Grab('sleep'));
    agent(const SetLevel('sleep', 9));
    grant.revoke();
    expect(controller.state.grabbed, isNull);
    expect(controller.state.valueOf('sleep'), 2.5);
  });

  test('levels save and restore, and bad JSON names the item', () {
    final items = level().state.items;
    final saved = jsonEncode(kataLevelFormat.encode(items));
    expect(kataLevelFormat.decode(jsonDecode(saved)).body, items);

    final json = jsonDecode(saved);
    // A range that ends before it starts.
    // ignore: avoid_dynamic_calls, the JSON is untyped here
    json['body']['items'][1]['max'] = -1;
    expect(
      () => kataLevelFormat.decode(json),
      throwsA(
        isA<DecodeException>().having(
          (error) => error.path,
          'path',
          contains('/items/1'),
        ),
      ),
    );
  });
}
