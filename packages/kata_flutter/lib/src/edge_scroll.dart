part of '../kata_flutter.dart';

/// Scrolls the nearest scrollable while a drag is close to its edge, and
/// reports every scroll, since the page then moves under a still finger.
///
/// Lives as long as one drag. Call [stop] when the drag ends.
class _EdgeScroll {
  _EdgeScroll(this._scrollable, {required this.onScroll})
    : _position = _scrollable.position,
      _scrolled = _scrollable.deltaToScrollOrigin,
      // The speed of Flutter's own reorderable lists.
      _scroller = EdgeDraggingAutoScroller(_scrollable, velocityScalar: 50) {
    _position.addListener(_reportScroll);
  }

  // How close to an edge the pointer has to be, in logical pixels.
  static const _reach = 40.0;

  final ScrollableState _scrollable;
  final ScrollPosition _position;
  final EdgeDraggingAutoScroller _scroller;
  Offset _scrolled;

  /// Hears how far a still pointer moved over the page, in global
  /// coordinates.
  final ValueChanged<Offset> onScroll;

  RenderBox get _box => _scrollable.context.findRenderObject()! as RenderBox;

  void _reportScroll() {
    final before = _scrolled;
    _scrolled = _scrollable.deltaToScrollOrigin;
    onScroll(_box.localToGlobal(_scrolled) - _box.localToGlobal(before));
  }

  /// Scrolls if [pointer] is near an edge and [bounds], the area the item
  /// can move in, goes on past that edge. Both are in global coordinates.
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
    _scroller.startAutoScrollIfNecessary(
      Rect.fromCircle(center: nearest, radius: reach).intersect(bounds),
    );
  }

  void stop() {
    _position.removeListener(_reportScroll);
    _scroller.stopAutoScroll();
  }
}

/// [rect] of [box] in global coordinates.
Rect _onScreen(RenderBox box, Rect rect) =>
    MatrixUtils.transformRect(box.getTransformTo(null), rect);
