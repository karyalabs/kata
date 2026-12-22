part of '../kata_flutter.dart';

/// Scrolls the page while a drag is close to its edge, and reports every
/// scroll, since the page then moves under a still finger.
///
/// Scrollables can be nested, such as a page of sections that each scroll,
/// or a list that never scrolls inside a page that does. All of them are
/// followed. Each direction is scrolled by the nearest one that has further
/// to go and an edge under the pointer.
///
/// Lives as long as one drag. Call [stop] when the drag ends.
class _EdgeScroll {
  /// [onScroll] hears how far a still pointer moved over the page, in
  /// global coordinates.
  _EdgeScroll(BuildContext context, {required ValueChanged<Offset> onScroll})
    : _views = [
        for (
          var scrollable = Scrollable.maybeOf(context);
          scrollable != null;
          scrollable = Scrollable.maybeOf(scrollable.context)
        )
          _ScrollView(scrollable, onScroll),
      ];

  final List<_ScrollView> _views;

  /// Scrolls if [pointer] is near an edge and [bounds], the area the item
  /// can move in, goes on past that edge. Both are in global coordinates.
  void update(Offset pointer, Rect bounds) {
    final served = <Axis>{};
    for (final view in _views) {
      if (view.canScroll && !served.contains(view.axis)) {
        view.update(pointer, bounds);
        if (view.scroller.scrolling) {
          served.add(view.axis);
        }
      } else {
        view.scroller.stopAutoScroll();
      }
    }
  }

  void stop() {
    for (final view in _views) {
      view.stop();
    }
  }
}

class _ScrollView {
  _ScrollView(this._scrollable, this._onScroll)
    : _position = _scrollable.position,
      _scrolled = _scrollable.deltaToScrollOrigin,
      // The speed of Flutter's own reorderable lists.
      scroller = EdgeDraggingAutoScroller(_scrollable, velocityScalar: 50) {
    _position.addListener(_reportScroll);
  }

  // How close to an edge the pointer has to be, in logical pixels.
  static const _reach = 40.0;

  final ScrollableState _scrollable;
  ScrollPosition _position;
  final ValueChanged<Offset> _onScroll;
  final EdgeDraggingAutoScroller scroller;
  Offset _scrolled;

  Axis get axis => _position.axis;

  bool get canScroll {
    // New physics or a new controller bring a new position.
    if (_scrollable.position != _position) {
      _position.removeListener(_reportScroll);
      _position = _scrollable.position..addListener(_reportScroll);
    }
    return _position.minScrollExtent < _position.maxScrollExtent &&
        _position.physics.shouldAcceptUserOffset(_position);
  }

  RenderBox get _box => _scrollable.context.findRenderObject()! as RenderBox;

  void _reportScroll() {
    final before = _scrolled;
    _scrolled = _scrollable.deltaToScrollOrigin;
    _onScroll(_box.localToGlobal(_scrolled) - _box.localToGlobal(before));
  }

  void update(Offset pointer, Rect bounds) {
    final box = _box;
    final view = _onScreen(box, Offset.zero & box.size);
    // The scroller requires a target smaller than the view, so it gets the
    // area around the pointer and not the item.
    final reach = math.min(
      _reach,
      math.min(box.size.shortestSide, view.shortestSide) / 4,
    );
    final nearest = Offset(
      pointer.dx.clamp(bounds.left, bounds.right),
      pointer.dy.clamp(bounds.top, bounds.bottom),
    );
    scroller.startAutoScrollIfNecessary(
      Rect.fromCircle(center: nearest, radius: reach).intersect(bounds),
    );
  }

  void stop() {
    _position.removeListener(_reportScroll);
    scroller.stopAutoScroll();
  }
}

/// [rect] of [box] in global coordinates.
Rect _onScreen(RenderBox box, Rect rect) =>
    MatrixUtils.transformRect(box.getTransformTo(null), rect);
