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
  final shelves = [
    _Shelf('Continue watching', [
      'Sunward',
      'Northern Line',
      'Night Swim',
      'Frost',
      'Arcadia',
      'Halcyon',
    ], unavailable: 'Northern Line'),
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

  void _move(int index) {
    if (index >= 0 && index < shelves.length) {
      shelves[index].focus.requestFocus();
    }
  }

  Future<void> _open(_Shelf shelf, String title) async {
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(pageBuilder: (_, _, _) => _Details(title)),
    );
    if (mounted) {
      shelf.focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Screen(
      backLabel: 'Exit TV lab',
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, shelf) in shelves.indexed)
              _buildShelf(index, shelf),
          ],
        ),
      ),
    );
  }

  Widget _buildShelf(int index, _Shelf shelf) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _move(index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _move(index + 1),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 6),
            child: Semantics(
              header: true,
              child: Text(shelf.name, style: heading(24)),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: KataList(
              axis: Axis.horizontal,
              controller: shelf.controller,
              autofocus: index == 0,
              focusNode: shelf.focus,
              onActivate: (title) => _open(shelf, title),
              itemBuilder: (_, item, {required active, required selected}) =>
                  _Tile(item, active: active),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.item, {required this.active});

  final Choice item;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: item.enabled ? 1 : .52,
      child: Container(
        width: 218,
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: active ? _lime : const Color(0), width: 3),
        ),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: CustomPaint(
                painter: Poster(item.id),
                size: const Size(204, 112),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.enabled ? item.label : 'Unavailable',
              style: TextStyle(
                color: active ? _lime : _ink,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return _Screen(
      backLabel: 'Back to titles',
      details: true,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: AspectRatio(
                  aspectRatio: 2,
                  child: CustomPaint(painter: Poster(title)),
                ),
              ),
              const SizedBox(height: 20),
              Semantics(header: true, child: Text(title, style: heading(44))),
            ],
          ),
        ),
      ),
    );
  }
}

class _Screen extends StatelessWidget {
  const _Screen({
    required this.backLabel,
    required this.child,
    this.details = false,
  });
  final String backLabel;
  final Widget child;
  final bool details;

  @override
  Widget build(BuildContext context) {
    void back() => Navigator.of(context).maybePop();

    return CallbackShortcuts(
      bindings: {
        for (final key in [
          LogicalKeyboardKey.escape,
          LogicalKeyboardKey.goBack,
          LogicalKeyboardKey.browserBack,
          if (details) ...[LogicalKeyboardKey.enter, LogicalKeyboardKey.select],
        ])
          SingleActivator(key, includeRepeats: false): back,
      },
      child: ColoredBox(
        color: _paper,
        child: SafeArea(
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'Geist',
              color: _ink,
              fontSize: 15,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Flexible(child: Text('Kata TV', style: heading(27))),
                      if (!details && MediaQuery.sizeOf(context).width > 620)
                        const Expanded(
                          flex: 3,
                          child: Text(
                            'Arrows to browse   ·   Select to open   ·   Esc to exit',
                            textAlign: TextAlign.center,
                          ),
                        )
                      else
                        const Spacer(),
                      Focus(
                        autofocus: details,
                        canRequestFocus: details,
                        child: Semantics(
                          button: true,
                          child: GestureDetector(
                            onTap: back,
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Text(
                                backLabel,
                                style: const TextStyle(color: _lime),
                              ),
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
