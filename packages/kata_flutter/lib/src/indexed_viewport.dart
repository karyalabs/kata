part of '../kata_flutter.dart';

// Read the laid-out size at key time so a resize changes the next page
// even when the widget itself did not rebuild.
int _pageSize(BuildContext context, Axis axis, double extent) {
  final size = context.size!;
  final available = axis == Axis.horizontal ? size.width : size.height;
  return _wholeSlots(available, extent);
}

int _wholeSlots(double available, double extent) =>
    available < extent ? 1 : available ~/ extent;

/// Mounted views own scroll offsets. The logical index survives eviction.
class _IndexedViewport extends StatefulWidget {
  const _IndexedViewport({
    required this.axis,
    required this.extent,
    required this.index,
    required this.revision,
    required this.count,
    required this.indexOf,
    required this.builder,
  });

  final Axis axis;
  final double extent;
  final int? index;
  final int revision;
  final int count;
  final int? Function(String) indexOf;
  final IndexedWidgetBuilder builder;

  @override
  State<_IndexedViewport> createState() => _IndexedViewportState();
}

class _IndexedViewportState extends State<_IndexedViewport> {
  final _scroll = ScrollController(keepScrollOffset: false);
  double? _viewport;
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_IndexedViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.axis != widget.axis ||
        oldWidget.revision != widget.revision ||
        oldWidget.index != widget.index ||
        oldWidget.extent != widget.extent) {
      _reveal();
    }
  }

  void _reveal() {
    if (_pending || widget.index == null) {
      return;
    }
    _pending = true;
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (mounted && widget.index != null && _scroll.hasClients) {
        _revealIndex(widget.index!, widget.extent);
      }
    });
  }

  // Scroll offsets follow logical item order even for a horizontal RTL rail.
  void _revealIndex(int index, double extent) {
    final position = _scroll.position;
    final start = index * extent;
    final end = start + extent;
    final viewport = position.viewportDimension;
    if (start < position.pixels || extent > viewport) {
      _scroll.jumpTo(start);
    } else if (end > position.pixels + viewport) {
      _scroll.jumpTo(end - viewport);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        final viewport = notification.metrics.viewportDimension;
        if (notification.depth == 0 && _viewport != viewport) {
          _viewport = viewport;
          _reveal();
        }
        return false;
      },
      child: ListView.builder(
        scrollDirection: widget.axis,
        controller: _scroll,
        padding: EdgeInsets.zero,
        itemExtent: widget.extent,
        itemCount: widget.count,
        findChildIndexCallback: (key) =>
            key is ValueKey<String> ? widget.indexOf(key.value) : null,
        itemBuilder: widget.builder,
      ),
    );
  }
}
