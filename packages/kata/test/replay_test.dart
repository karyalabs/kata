import 'package:kata/agent.dart';
import 'package:kata/kata.dart';
import 'package:test/test.dart';

/// Replay equivalent changes through each entry point. Agent writes are
/// absolute and deliberately leave the person's cursor and anchor alone.
void main() {
  for (final origin in [
    Origin.pointer,
    Origin.keyboard,
    Origin.accessibility,
    Origin.agent,
  ]) {
    test('${origin.name} can select and deselect the same enabled project', () {
      final list = SelectionController(const [
        Choice('atlas', 'Atlas'),
        Choice('archive', 'Archive', enabled: false),
        Choice('orbit', 'Orbit'),
      ]);
      addTearDown(list.dispose);
      final agent = SelectionSession(
        list,
        visible: ['orbit'],
        writable: ['orbit'],
      );
      addTearDown(agent.revoke);
      final events = <SelectionTransition>[];
      final subscription = list.transitions.listen(events.add);
      addTearDown(subscription.cancel);

      if (origin == Origin.keyboard) {
        list.apply(const MoveActive(by: 1), origin: origin);
      }
      for (final selected in [true, false]) {
        final revision = list.state.revision;
        if (origin == Origin.agent) {
          final offer = agent.snapshot().items.single.request!;
          expect(offer.selected, selected);
          expect(agent.apply(offer.toJson()), ResultCode.changed);
        } else {
          final target = origin == Origin.keyboard
              ? list.state.active
              : 'orbit';
          list.apply(Toggle(target!), origin: origin);
        }

        expect(list.state.revision, revision + 1);
        expect(list.state.selected.contains('orbit'), selected);
        expect(agent.snapshot().items.single.selected, selected);
        expect(events.last.origin, origin);
        expect(
          events.last.intent,
          origin == Origin.agent
              ? (selected ? const Select('orbit') : const Deselect('orbit'))
              : const Toggle('orbit'),
        );
        expect(events.last.result, ResultCode.changed);
      }
      expect(list.state.active, origin == Origin.agent ? 'atlas' : 'orbit');
      expect(list.state.anchor, origin == Origin.agent ? null : 'orbit');
    });
  }
}
