import 'single_picker.dart';

PickerLabels projectLabels(String field) => (
  field: field,
  prompt: 'Choose a project',
  trigger: (value) => '$field project, $value',
  editor: '$field project',
  placeholder: 'Search projects',
  listbox: '$field projects',
  disabled: (value) => '$value · Archived',
  empty: 'No projects found',
  unavailable: 'All matching projects are archived',
  available: (count) =>
      count == 1 ? '1 project available' : '$count projects available',
);
