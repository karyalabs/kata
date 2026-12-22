import 'dart:convert';

import 'package:kata/kata.dart';
import 'package:test/test.dart';

FreeItem item(
  String label,
  double x,
  double y, {
  double width = 100,
  double height = 50,
  bool enabled = true,
}) => FreeItem(
  id: label.toLowerCase(),
  label: label,
  placement: FreePlacement(x: x, y: y, width: width, height: height),
  enabled: enabled,
);

void main() {
  FreeArrangement canvas([List<FreeItem>? items]) => FreeArrangement(
    width: 400,
    height: 800,
    items: items ?? [item('Moon', 0, 0), item('Timer', 200, 400)],
  );

  test('an item moves freely, stays on the canvas and lands on drop', () {
    final controller = canvas()..apply(const Grab('moon'));
    expect(
      controller.apply(const MoveBy(dx: -5)),
      ResultCode.unchanged,
      reason: 'it is already at the left edge',
    );
    expect(controller.state.announcement, 'Moon is at the left edge.');

    controller.apply(const MoveBy(dx: 150, dy: 9000));
    expect(controller.state.placementOf('moon')!.x, 150);
    expect(controller.state.placementOf('moon')!.bottom, 800);
    expect(controller.state['moon']!.placement.x, 0);

    controller
      ..apply(const MoveBy(dy: -360))
      ..apply(const Drop());
    expect(
      controller.state.announcement,
      'Moon moved to the center. Overlaps Timer.',
    );
    expect(controller.state['moon']!.placement.y, 390);
  });

  test('a drag that sends positions needs no count of what an edge kept', () {
    final controller = canvas()..apply(const Grab('timer'));
    void finger(double x) => controller.apply(MoveTo(x, 425));

    // The finger goes 200 past the right edge, and all of it back.
    finger(550);
    expect(controller.state.proposal!.right, 400);
    finger(400);
    expect(controller.state.proposal!.right, 400);
    finger(250);
    expect(controller.state.proposal, controller.state['timer']!.placement);

    controller.apply(const MoveTo(100, 100, width: 1));
    expect(controller.state.proposal!.width, closeTo(44, 1e-6));
    expect(controller.state.proposal!.height, closeTo(22, 1e-6));
    expect(controller.apply(const MoveTo(0, double.nan)), ResultCode.invalid);
  });

  test('a change that names its item is one step', () {
    final controller = canvas();
    final seen = <ResultCode>[];
    controller.transitions.listen((event) => seen.add(event.result));

    controller.apply(const MoveBy(dy: 100, id: 'moon'));
    expect(controller.state['moon']!.placement.y, 100);
    expect(controller.state.grabbed, isNull);
    expect(controller.revision, 1);
    expect(controller.state.announcement, 'Moon moved within the upper left.');

    controller.apply(const MoveBy(dx: -100, id: 'moon'));
    expect(controller.revision, 1);
    expect(controller.state.grabbed, isNull);
    expect(controller.state.announcement, 'Moon is at the left edge.');
    expect(seen, [ResultCode.changed, ResultCode.unchanged]);

    // On the held item it is one more step of the drag.
    controller
      ..apply(const Grab('moon'))
      ..apply(const ScaleBy(2, id: 'moon'));
    expect(controller.state.proposal!.width, 200);
    expect(
      controller.apply(const MoveBy(dx: 1, id: 'timer')),
      ResultCode.denied,
    );
    expect(controller.state.grabbed, 'moon');
  });

  test('scaling keeps the center and the proportions, within limits', () {
    final controller = canvas([item('Moon', 150, 375)])
      ..apply(const Grab('moon'))
      ..apply(const ScaleBy(2));
    final doubled = controller.state.proposal!;
    expect((doubled.width, doubled.height), (200, 100));
    expect((doubled.centerX, doubled.centerY), (200, 400));

    controller.apply(const ScaleBy(100));
    expect(controller.state.proposal!.width, closeTo(400, 1e-6));
    expect(controller.apply(const ScaleBy(2)), ResultCode.unchanged);
    expect(controller.state.announcement, 'Moon is as large as it can be.');

    controller.apply(const ScaleBy(0.001));
    expect(controller.state.proposal!.width, closeTo(44, 1e-6));
    expect(controller.apply(const ScaleBy(0)), ResultCode.invalid);

    controller.apply(const Drop());
    expect(controller.state.announcement, 'Moon scaled to 44%.');
    controller.apply(const ScaleBy(1.004, id: 'moon'));
    expect(controller.state.announcement, 'Moon scaled to 100%.');
  });

  test('there and back is no change', () {
    final controller = canvas([item('Dot', 10, 10, width: 8, height: 8)])
      ..apply(const Grab('dot'))
      ..apply(const ScaleBy(1.5))
      ..apply(const ScaleBy(1 / 1.5))
      ..apply(const MoveBy(dx: 84.7, dy: 0.1))
      ..apply(const MoveBy(dx: -84.7, dy: -0.1))
      ..apply(const Drop());
    expect(controller.state.announcement, 'Dot dropped. No change.');
  });

  test('an item already smaller than the limit only grows', () {
    final controller = canvas([item('Dot', 10, 10, width: 8, height: 8)])
      ..apply(const Grab('dot'));
    expect(controller.apply(const ScaleBy(0.5)), ResultCode.unchanged);
    expect(controller.apply(const ScaleBy(1.5)), ResultCode.changed);
    expect(controller.state.proposal!.width, closeTo(12, 1e-9));
  });

  test('a person takes over an agent grab, never the other way', () {
    final controller = canvas();
    final grant = controller.grant(visible: ['moon'], writable: ['moon']);
    ResultCode agent(FreeArrangementIntent intent) =>
        grant.apply(intent, revision: controller.revision);

    expect(agent(const Grab('moon')), ResultCode.changed);
    agent(const MoveBy(dx: 50));
    controller.apply(const Grab('moon'), origin: Origin.pointer);
    expect(controller.state.proposal!.x, 50, reason: 'it must not jump');
    controller.apply(const MoveBy(dx: 100, dy: 400), origin: Origin.pointer);
    expect(agent(const Cancel()), ResultCode.unavailable);
    expect(agent(const MoveBy(dx: 1)), ResultCode.unavailable);

    controller.apply(const Drop(), origin: Origin.pointer);
    // The agent hears where Moon landed, and nothing about what it cannot
    // see.
    expect(controller.state.announcement, endsWith(' Overlaps Timer.'));
    expect(grant.view()['announcement'], 'Moon moved to the center.');

    controller.apply(const Grab('timer'));
    expect(grant.view()['grabbed'], isNull);
    expect(agent(const Drop()), ResultCode.unavailable);
  });

  test('a new canvas size fits items and keeps the grab', () {
    final controller = canvas()
      ..apply(const Grab('timer'))
      ..apply(const MoveBy(dx: 100));
    controller.replaceItems(controller.state.items, width: 200, height: 40);
    final placement = controller.state.placementOf('timer')!;
    expect(controller.state.grabbed, 'timer');
    expect(placement.right, lessThanOrEqualTo(200));
    expect(placement.height, 40);
    expect(placement.width, closeTo(80, 1e-9));
  });

  test('a layout saves and restores', () {
    final layout =
        (canvas()
              ..apply(const Grab('moon'))
              ..apply(const MoveBy(dx: 30, dy: 12.5))
              ..apply(const Drop()))
            .state
            .layout;
    final json = jsonDecode(
      jsonEncode(kataFreeArrangementFormat.encode(layout)),
    );
    final restored = FreeArrangement.restore(
      kataFreeArrangementFormat.decode(json).body,
    );
    expect(restored.state.items, layout.items);
    expect(
      () => FreeLayout.fromJson({
        'width': 10,
        'height': 10,
        'items': [layout.items.first.toJson(), layout.items.first.toJson()],
      }),
      throwsA(isA<DecodeException>()),
    );
  });
}
