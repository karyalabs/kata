import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kata/kata.dart';
import 'package:kata_flutter/kata_flutter.dart';
import 'package:kata_lab/identity.dart';
import 'package:kata_lab/poster.dart';

const _paper = Color(0xff101119);
const _ink = Color(0xfffafafa);
const _lime = Color(0xffd2ff70);

/// Each shelf owns one focus stop and remembers its cursor independently.
class _Shelf {
  _Shelf(this.name, List<String> titles, {String? unavailable})
    : controller = SelectionController([
        for (final title in titles)
          Choice(title, title, enabled: title != unavailable),
      ]);

  final String name;
  final SelectionController controller;
  final focus = FocusNode();

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

/// A D-pad demo with a remembered cursor on each shelf.
class TvCatalog extends StatefulWidget {
  const TvCatalog();

  @override
  State<TvCatalog> createState() => _TvCatalogState();
}

class _TvCatalogState extends State<TvCatalog> {
  final watchlist = _Shelf('My list', []);
  late final shelves = [
    _Shelf('Continue watching', [
      'Sunward',
      'Northern Line',
      'Night Swim',
      'Frost',
      'Arcadia',
      'Halcyon',
    ], unavailable: 'Northern Line'),
    watchlist,
    _Shelf('Short films', ['After Rain', 'Monsoon', 'Small Hours', 'Sundial']),
    _Shelf('Wild places', [
      'Tidewater',
      'Alpine',
      'Lost Coast',
      'Evergreen',
      'Open Sky',
    ]),
    _Shelf('Late night', ['Blue Hour', 'Transit', 'Last Light']),
  ];

  @override
  void dispose() {
    for (final shelf in shelves) {
      shelf.dispose();
    }
    super.dispose();
  }

  _Shelf? _neighbor(int from, int step) {
    for (var i = from + step; i >= 0 && i < shelves.length; i += step) {
      final shelf = shelves[i];
      if (shelf.controller.state.active != null) {
        return shelf;
      }
    }
    return null;
  }

  bool _saved(String title) {
    return watchlist.controller.state.items.any((item) => item.id == title);
  }

  void _toggleSaved(_Shelf source, String title) {
    final saved = _saved(title);
    final updated = [
      for (final item in watchlist.controller.state.items)
        if (item.id != title) item,
      if (!saved) Choice(title, '$title, saved in My list'),
    ];

    // Choose a destination before the focused shelf leaves the widget tree.
    if (source == watchlist && updated.isEmpty) {
      final index = shelves.indexOf(source);
      final destination = _neighbor(index, 1) ?? _neighbor(index, -1);
      destination?.focus.requestFocus();
    }
    setState(() {
      watchlist.controller.replaceItems(updated);
      // KataList exposes the choice label to accessibility services. Keep
      // the badge on the original card and its spoken label in sync.
      for (final shelf in shelves) {
        if (shelf == watchlist) {
          continue;
        }
        final items = shelf.controller.state.items;
        if (items.any((item) => item.id == title)) {
          shelf.controller.replaceItems([
            for (final item in items)
              if (item.id == title)
                Choice(title, saved ? title : '$title, saved')
              else
                item,
          ]);
        }
      }
    });
  }

  Future<void> _open(_Shelf shelf, String title) async {
    final toggle = await Navigator.of(context).push<bool>(
      PageRouteBuilder<bool>(
        pageBuilder: (_, _, _) => _Details(title, saved: _saved(title)),
      ),
    );
    if (!mounted) {
      return;
    }

    if (toggle == true) {
      _toggleSaved(shelf, title);
    }
    if (shelf.controller.state.active != null) {
      shelf.focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Screen(
      catalog: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final rows = (box.maxHeight / 180).floor().clamp(1, 4);
          final height = box.maxHeight / rows;
          final columns = (box.maxWidth / 195).round().clamp(1, 7);
          final width = box.maxWidth / columns;
          return SingleChildScrollView(
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, shelf) in shelves.indexed)
                  if (shelf.controller.state.active != null)
                    _buildShelf(index, shelf, Size(width, height)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildShelf(int index, _Shelf shelf, Size slot) {
    // Reserve the heading inside each card's reveal bounds. Scrolling to
    // the first visible card then brings its entire shelf into view.
    final headingHeight = math.min(42.0, slot.height * .22);
    return CallbackShortcuts(
      key: ValueKey(shelf),
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _neighbor(index, -1)?.focus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _neighbor(index, 1)?.focus.requestFocus(),
        if (shelf == watchlist)
          const SingleActivator(
            LogicalKeyboardKey.delete,
            includeRepeats: false,
          ): () {
            final title = shelf.controller.state.active;
            if (title != null) {
              _toggleSaved(shelf, title);
            }
          },
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          SingleChildScrollView(
            primary: false,
            scrollDirection: Axis.horizontal,
            child: KataList(
              axis: Axis.horizontal,
              controller: shelf.controller,
              autofocus: index == 0,
              focusNode: shelf.focus,
              onActivate: (title) => _open(shelf, title),
              itemBuilder: (_, item, {required active, required selected}) =>
                  SizedBox.fromSize(
                    size: slot,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(5, headingHeight, 5, 6),
                      child: _Tile(
                        item,
                        active: active,
                        saved: _saved(item.id),
                      ),
                    ),
                  ),
            ),
          ),
          Positioned(
            top: 0,
            left: 10,
            right: 10,
            height: headingHeight,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Semantics(
                  header: true,
                  child: Text(shelf.name, style: heading(23)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.item, {required this.active, required this.saved});

  final bool saved;

  final Choice item;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: item.enabled ? 1 : .52,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: active ? _lime : const Color(0), width: 3),
        ),
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: CustomPaint(painter: Poster(item.id)),
                  ),
                  if (saved)
                    const Positioned(
                      top: 8,
                      left: 8,
                      child: ColoredBox(
                        color: _paper,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          child: Text(
                            'Saved',
                            style: TextStyle(color: _lime, fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                item.enabled ? item.id : 'Unavailable',
                style: TextStyle(
                  color: active ? _lime : _ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Details extends StatefulWidget {
  const _Details(this.title, {required this.saved});
  final String title;
  final bool saved;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  late final actions = SelectionController([
    Choice('save', widget.saved ? 'Remove from my list' : 'Add to my list'),
    const Choice('back', 'Back to titles'),
  ]);

  @override
  void dispose() {
    actions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _Screen(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 620,
                  maxHeight: MediaQuery.sizeOf(context).height * .4,
                ),
                child: AspectRatio(
                  aspectRatio: 2,
                  child: ClipRect(
                    child: CustomPaint(painter: Poster(widget.title)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(widget.title, style: heading(36)),
              ),
              const SizedBox(height: 18),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: KataList(
                  controller: actions,
                  axis: Axis.horizontal,
                  autofocus: true,
                  onActivate: (id) => Navigator.of(context).pop(id == 'save'),
                  itemBuilder:
                      (_, item, {required active, required selected}) =>
                          Container(
                            decoration: BoxDecoration(
                              color: active ? _lime : _paper,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Text(
                              item.label,
                              style: TextStyle(
                                color: active ? _paper : _ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Screen extends StatelessWidget {
  const _Screen({required this.child, this.catalog = false});
  final Widget child;
  final bool catalog;

  @override
  Widget build(BuildContext context) {
    void back() => Navigator.of(context).maybePop();

    return CallbackShortcuts(
      bindings: {
        for (final key in [
          LogicalKeyboardKey.escape,
          // Fire OS also sends a platform pop for the remote Back key.
          // Handling both events would close two routes with one press.
          if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) ...[
            LogicalKeyboardKey.goBack,
            LogicalKeyboardKey.browserBack,
          ],
        ])
          SingleActivator(key, includeRepeats: false): back,
      },
      child: ColoredBox(
        color: _paper,
        child: SafeArea(
          minimum: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width * .05,
            vertical: MediaQuery.sizeOf(context).height * .05,
          ),
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'Geist',
              color: _ink,
              fontSize: 15,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Text('Kata TV', style: heading(27)),
                      if (catalog && MediaQuery.sizeOf(context).width > 760)
                        const Expanded(
                          flex: 3,
                          child: Text(
                            'D-pad to browse   ·   Select to open   ·   Back to exit',
                            textAlign: TextAlign.center,
                          ),
                        )
                      else
                        const Spacer(),
                      if (catalog)
                        Semantics(
                          button: true,
                          child: GestureDetector(
                            onTap: back,
                            behavior: HitTestBehavior.opaque,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 14),
                              child: Text(
                                'Exit TV lab',
                                style: TextStyle(color: _lime),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
