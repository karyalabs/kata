import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:kata/kata.dart';

import 'project_labels.dart';
import 'single_picker.dart';

/// A second test host for updates that the comparison screen cannot produce.
class ControlledTrial extends StatefulComponent {
  const ControlledTrial({super.key});

  @override
  State<ControlledTrial> createState() => _ControlledTrialState();
}

class _ControlledTrialState extends State<ControlledTrial> {
  // Exercise hydration after an earlier choice, before attaching the view.
  static PickerController _withPreviousChoice() {
    final picker = PickerController(const [
      Choice('atlas', 'Atlas'),
      Choice('orbit', 'Orbit'),
    ]);
    picker.apply(const OpenPicker());
    picker.apply(const Commit('orbit'));
    return picker;
  }

  final _first = _withPreviousChoice();
  final _second = PickerController(const [
    Choice('mesa north', 'Mesa'),
    Choice('旧 / mesa', 'Old site', enabled: false),
    Choice('mesa#north?', 'Mesa'),
  ]);
  final _city = PickerController(const [
    Choice('paris', 'Paris'),
    Choice('lyon', 'Lyon', enabled: false),
    Choice('lille', 'Lille'),
  ]);
  bool _french = true;
  bool _useFirst = true;
  bool _visible = true;

  @override
  void dispose() {
    _city.dispose();
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    return div([
      p(classes: 'brand', [.text('Kata    /    Jaspr')]),
      h1([.text('One picker, two uses')]),
      div(classes: 'fields', [_projectField(), _cityField()]),
    ]);
  }

  Component _projectField() {
    final current = _useFirst ? _first : _second;
    return div([
      if (_visible)
        SinglePicker(
          id: 'source',
          labels: projectLabels('Source'),
          controller: current,
        )
      else
        div(classes: 'picker', [.text('Project picker unmounted')]),
      div(classes: 'controls', [
        button(
          id: 'search',
          onClick: () {
            current.apply(const OpenPicker());
            current.apply(const Search('or'));
          },
          [.text('Find Orbit')],
        ),
        button(
          id: 'refresh',
          onClick: () => current.refreshItems(
            Future.value(const [
              Choice('orbit', 'Orbit East'),
              Choice('orbit west', 'Orbit West'),
              Choice('atlas', 'Atlas'),
            ]),
          ),
          [.text('Refresh projects')],
        ),
        button(
          id: 'recycle',
          onClick: () {
            current.replaceItems(const []);
            current.replaceItems(const [Choice('orbit', 'New Orbit')]);
          },
          [.text('Replace Orbit')],
        ),
        button(
          id: 'swap',
          onClick: () => setState(() => _useFirst = !_useFirst),
          [.text('Swap controller')],
        ),
        button(
          id: 'mount',
          onClick: () => setState(() => _visible = !_visible),
          [.text(_visible ? 'Unmount' : 'Remount')],
        ),
        button(
          id: 'previous',
          onClick: () => _first.apply(const DismissPicker()),
          [.text('Dismiss first')],
        ),
      ]),
    ]);
  }

  Component _cityField() {
    return div([
      div(
        attributes: {'lang': _french ? 'fr' : 'en'},
        [
          SinglePicker(
            id: 'city',
            labels: _french ? _frenchLabels : _englishLabels,
            controller: _city,
          ),
        ],
      ),
      div(classes: 'controls', [
        button(
          id: 'language',
          attributes: {'lang': _french ? 'en' : 'fr'},
          onClick: () => setState(() => _french = !_french),
          [.text(_french ? 'Switch to English' : 'Passer en français')],
        ),
      ]),
    ]);
  }
}

final PickerLabels _frenchLabels = (
  field: 'Ville',
  prompt: 'Choisir une ville',
  trigger: (value) => 'Ville de livraison, $value',
  editor: 'Ville de livraison',
  placeholder: 'Rechercher une ville',
  listbox: 'Villes proposées',
  disabled: (value) => '$value · Indisponible',
  empty: 'Aucune ville trouvée',
  unavailable: 'Toutes les villes proposées sont indisponibles',
  available: (count) =>
      count == 1 ? '1 ville disponible' : '$count villes disponibles',
);

final PickerLabels _englishLabels = (
  field: 'City',
  prompt: 'Choose a city',
  trigger: (value) => 'Delivery city, $value',
  editor: 'Delivery city',
  placeholder: 'Search cities',
  listbox: 'Suggested cities',
  disabled: (value) => '$value · Unavailable',
  empty: 'No cities found',
  unavailable: 'All matching cities are unavailable',
  available: (count) =>
      count == 1 ? '1 city available' : '$count cities available',
);
