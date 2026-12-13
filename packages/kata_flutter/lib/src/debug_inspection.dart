part of '../kata_flutter.dart';

/// Registers [KataList], [KataGroupedList] and [KataPicker] in debug builds.
///
/// The closest scope wins. The caller owns the inspector and decides whether
/// to expose it through a VM service. This widget adds no keyboard stops.
class KataInspectionScope extends InheritedWidget {
  const KataInspectionScope({
    super.key,
    required this.inspector,
    required super.child,
  });

  final InteractionInspector inspector;

  @override
  bool updateShouldNotify(KataInspectionScope oldWidget) =>
      inspector != oldWidget.inspector;
}

/// Keep one history per mounted view, even if two views share a controller.
mixin _Inspected<T extends StatefulWidget> on State<T> {
  InteractionInspector? _inspector;
  int? _target;

  Object controllerOf(T widget);
  int watch(InteractionInspector inspector);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!kDebugMode) {
      return;
    }
    final scope = context
        .dependOnInheritedWidgetOfExactType<KataInspectionScope>();
    if (scope?.inspector != _inspector) {
      _bind(scope?.inspector);
    }
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (kDebugMode &&
        _inspector != null &&
        controllerOf(oldWidget) != controllerOf(widget)) {
      // A parent can replace the controller and the scope in one rebuild.
      final scope = context
          .getInheritedWidgetOfExactType<KataInspectionScope>();
      _bind(scope?.inspector);
    }
  }

  void _bind(InteractionInspector? inspector) {
    if (_target case final id?) {
      _inspector!.detach(id);
    }
    _inspector = inspector;
    _target = inspector == null ? null : watch(inspector);
  }

  @override
  void dispose() {
    if (kDebugMode) {
      _bind(null);
    }
    super.dispose();
  }
}
